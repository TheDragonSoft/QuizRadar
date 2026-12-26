import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/ai/ocr_document.dart';
import 'offline_ocr.dart';

/// Invokes Windows 10/11 built-in `Windows.Media.Ocr.OcrEngine` in a single
/// PowerShell 5.1 WinRT session across two complementary preprocessing passes
/// and returns both row lines and normalized 2D word boxes.
Future<OcrExtractionResponse> runWindowsOfflineOcrDocument(
  Uint8List imageBytes, {
  String extension = 'png',
}) async {
  final tempDir = Directory.systemTemp;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final safeExt = extension.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
  final inputFile = File(
    '${tempDir.path}${Platform.pathSeparator}qr_ocr_in_$stamp.${safeExt.isEmpty ? 'png' : safeExt}',
  );
  final scriptFile = File(
    '${tempDir.path}${Platform.pathSeparator}qr_ocr_run_$stamp.ps1',
  );

  try {
    await inputFile.writeAsBytes(imageBytes, flush: true);
    await scriptFile.writeAsString(_windowsOcrScript, flush: true);

    final result = await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptFile.path,
        inputFile.path,
      ],
    ).timeout(const Duration(seconds: 35));

    if (result.exitCode != 0) {
      return const OcrExtractionResponse(ok: false, errorCode: 'ocr_failed');
    }
    final stdoutText = result.stdout.toString().trim();
    if (stdoutText.isEmpty) {
      return const OcrExtractionResponse(ok: true);
    }
    return OfflineOcrService.parseOcrResponse(jsonDecode(stdoutText));
  } on TimeoutException {
    return const OcrExtractionResponse(ok: false, errorCode: 'timeout');
  } catch (_) {
    return const OcrExtractionResponse(ok: false, errorCode: 'ocr_failed');
  } finally {
    try {
      if (inputFile.existsSync()) inputFile.deleteSync();
    } catch (_) {}
    try {
      if (scriptFile.existsSync()) scriptFile.deleteSync();
    } catch (_) {}
  }
}

/// Legacy row-only wrapper around [runWindowsOfflineOcrDocument].
Future<List<List<String>>> runWindowsOfflineOcr(
  Uint8List imageBytes, {
  String extension = 'png',
}) async => (await runWindowsOfflineOcrDocument(imageBytes, extension: extension)).rowPasses;

const String _windowsOcrScript = r'''
param([Parameter(Mandatory=$true)][string]$ImagePath)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Runtime.WindowsRuntime

$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() |
  Where-Object {
    $_.Name -eq 'AsTask' -and
    $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
  })[0]

function Await-WinRt($op, $resultType) {
  $task = $asTaskGeneric.MakeGenericMethod($resultType).Invoke($null, @($op))
  $task.Wait() | Out-Null
  return $task.Result
}

[void][Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
[void][Windows.Storage.FileAccessMode, Windows.Storage, ContentType=WindowsRuntime]
[void][Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
[void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
[void][Windows.Media.Ocr.OcrEngine, Windows.Media.Ocr, ContentType=WindowsRuntime]
[void][Windows.Media.Ocr.OcrResult, Windows.Media.Ocr, ContentType=WindowsRuntime]

$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
if ($null -eq $engine) {
  $lang = New-Object Windows.Globalization.Language("en-US")
  $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
}
if ($null -eq $engine) {
  Write-Output '{"ok":false,"errorCode":"ocr_failed","passes":[],"boxPasses":[]}'
  exit 0
}

function Invoke-OcrPass([System.Drawing.Bitmap]$src, [int]$scale, [bool]$invert, [bool]$contrastGray) {
  $w = $src.Width * $scale
  $h = $src.Height * $scale
  $maxDim = [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension
  if ($w -gt $maxDim -or $h -gt $maxDim) {
    $ratio = [Math]::Min($maxDim / [double]$w, $maxDim / [double]$h)
    $w = [Math]::Max(1, [int]($w * $ratio))
    $h = [Math]::Max(1, [int]($h * $ratio))
    $scale = [Math]::Max(1, [int][Math]::Round($w / [double]$src.Width))
  }

  $tempPng = Join-Path $env:TEMP ("qr_ocr_p_" + [guid]::NewGuid().ToString("N") + ".png")
  try {
    $dst = New-Object System.Drawing.Bitmap($w, $h)
    try {
      $g = [System.Drawing.Graphics]::FromImage($dst)
      try {
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality

        if ($contrastGray) {
          $gain = 1.6
          $bias = -0.3
          $cm = New-Object System.Drawing.Imaging.ColorMatrix
          if ($invert) {
            $r = -0.299 * $gain; $gr = -0.587 * $gain; $b = -0.114 * $gain
            $off = $gain + $bias
            $cm.Matrix00 = $r;  $cm.Matrix01 = $r;  $cm.Matrix02 = $r
            $cm.Matrix10 = $gr; $cm.Matrix11 = $gr; $cm.Matrix12 = $gr
            $cm.Matrix20 = $b;  $cm.Matrix21 = $b;  $cm.Matrix22 = $b
            $cm.Matrix40 = $off; $cm.Matrix41 = $off; $cm.Matrix42 = $off
          } else {
            $r = 0.299 * $gain; $gr = 0.587 * $gain; $b = 0.114 * $gain
            $cm.Matrix00 = $r;  $cm.Matrix01 = $r;  $cm.Matrix02 = $r
            $cm.Matrix10 = $gr; $cm.Matrix11 = $gr; $cm.Matrix12 = $gr
            $cm.Matrix20 = $b;  $cm.Matrix21 = $b;  $cm.Matrix22 = $b
            $cm.Matrix40 = $bias; $cm.Matrix41 = $bias; $cm.Matrix42 = $bias
          }
          $ia = New-Object System.Drawing.Imaging.ImageAttributes
          try {
            $ia.SetColorMatrix($cm)
            $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
            $g.DrawImage($src, $rect, 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
          } finally { $ia.Dispose() }
        } elseif ($invert) {
          $cm = New-Object System.Drawing.Imaging.ColorMatrix
          $cm.Matrix00 = -1; $cm.Matrix11 = -1; $cm.Matrix22 = -1
          $cm.Matrix40 = 1;  $cm.Matrix41 = 1;  $cm.Matrix42 = 1
          $ia = New-Object System.Drawing.Imaging.ImageAttributes
          try {
            $ia.SetColorMatrix($cm)
            $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
            $g.DrawImage($src, $rect, 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
          } finally { $ia.Dispose() }
        } else {
          $g.DrawImage($src, 0, 0, $w, $h)
        }
      } finally { $g.Dispose() }
      $dst.Save($tempPng, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $dst.Dispose() }

    $file = Await-WinRt ([Windows.Storage.StorageFile]::GetFileFromPathAsync($tempPng)) ([Windows.Storage.StorageFile])
    $stream = Await-WinRt ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    try {
      $decoder = Await-WinRt ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
      $bitmap = Await-WinRt ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
      $ocr = Await-WinRt ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])

      $words = New-Object System.Collections.ArrayList
      $boxes = New-Object System.Collections.ArrayList
      foreach ($line in $ocr.Lines) {
        foreach ($wObj in $line.Words) {
          $r = $wObj.BoundingRect
          [void]$words.Add([PSCustomObject]@{ X = [double]$r.X; Y = [double]$r.Y; Text = [string]$wObj.Text })
          [void]$boxes.Add(@{
            x = [Math]::Round([double]$r.X / [double]$w, 4)
            y = [Math]::Round([double]$r.Y / [double]$h, 4)
            w = [Math]::Round([double]$r.Width / [double]$w, 4)
            h = [Math]::Round([double]$r.Height / [double]$h, 4)
            t = [string]$wObj.Text
          })
        }
      }

      $sorted = $words | Sort-Object Y, X
      $yTol = 6.0 * $scale
      $rows = New-Object System.Collections.ArrayList
      $curWords = New-Object System.Collections.ArrayList
      $anchorY = -9999.0

      foreach ($item in $sorted) {
        if ($curWords.Count -eq 0) {
          $anchorY = $item.Y
          [void]$curWords.Add($item)
        } elseif ([Math]::Abs($item.Y - $anchorY) -le $yTol) {
          [void]$curWords.Add($item)
        } else {
          $rowText = (($curWords | Sort-Object X) | ForEach-Object { $_.Text }) -join ' '
          [void]$rows.Add($rowText)
          $curWords = New-Object System.Collections.ArrayList
          $anchorY = $item.Y
          [void]$curWords.Add($item)
        }
      }
      if ($curWords.Count -gt 0) {
        $rowText = (($curWords | Sort-Object X) | ForEach-Object { $_.Text }) -join ' '
        [void]$rows.Add($rowText)
      }
      return @{ rows = @($rows.ToArray()); boxes = @($boxes.ToArray()) }
    } finally {
      $stream.Dispose()
    }
  } finally {
    if (Test-Path $tempPng) { Remove-Item -Force $tempPng -ErrorAction SilentlyContinue }
  }
}

$src = [System.Drawing.Bitmap]::FromFile($ImagePath)
try {
  $lumSum = 0.0
  $samples = 0
  $yStart = [int]($src.Height * 0.45)
  $yStep = [Math]::Max(1, [int]($src.Height / 40))
  $xStep = [Math]::Max(1, [int]($src.Width / 40))
  for ($y = $yStart; $y -lt $src.Height; $y += $yStep) {
    for ($x = 0; $x -lt $src.Width; $x += $xStep) {
      $px = $src.GetPixel($x, $y)
      $lumSum += (0.299 * $px.R + 0.587 * $px.G + 0.114 * $px.B)
      $samples++
    }
  }
  $isDark = ($samples -gt 0) -and (($lumSum / $samples) -lt 115.0)
  $baseScale = if ($src.Width -lt 1200) { 3 } elseif ($src.Width -lt 1800) { 2 } else { 1 }

  $passes = New-Object System.Collections.ArrayList
  $boxPasses = New-Object System.Collections.ArrayList
  $p1 = Invoke-OcrPass -src $src -scale $baseScale -invert $isDark -contrastGray $false
  [void]$passes.Add($p1.rows)
  [void]$boxPasses.Add($p1.boxes)

  if ($isDark -or $src.Width -lt 1800) {
    $hiScale = if ($src.Width -lt 1200) { 4 } elseif ($src.Width -lt 1800) { 3 } else { 2 }
    $p2 = Invoke-OcrPass -src $src -scale $hiScale -invert $isDark -contrastGray $true
    [void]$passes.Add($p2.rows)
    [void]$boxPasses.Add($p2.boxes)
  }

  $payload = @{ ok = $true; passes = @($passes.ToArray()); boxPasses = @($boxPasses.ToArray()) }
  Write-Output (ConvertTo-Json $payload -Depth 5 -Compress)
} finally {
  $src.Dispose()
}
''';
