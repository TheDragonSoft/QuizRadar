import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Zero-dependency native offline OCR bridge.
///
/// On Windows 10/11, invokes the OS-bundled `Windows.Media.Ocr.OcrEngine` via
/// Windows PowerShell 5.1 WinRT projection with 3× HighQualityBicubic upscaling
/// and automatic dark-mode inversion (so dark-theme university portal
/// screenshots with 7–8px rows remain crisp and readable in ~0.6s).
class OfflineOcrService {
  const OfflineOcrService();

  bool get isSupported =>
      Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Extracts row-grouped text lines (sorted top-to-bottom, left-to-right)
  /// from an encoded PNG/JPG/WebP image. Returns an empty list if unsupported.
  Future<List<String>> extractRowLines(
    Uint8List imageBytes, {
    String extension = 'png',
  }) async {
    if (!isSupported || imageBytes.isEmpty) return const [];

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
      ).timeout(const Duration(seconds: 20));

      if (result.exitCode != 0) {
        return const [];
      }

      final stdoutText = result.stdout.toString().trim();
      if (stdoutText.isEmpty) return const [];

      final decoded = jsonDecode(stdoutText);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((s) => s.isNotEmpty)
            .toList();
      }
      return const [];
    } catch (_) {
      return const [];
    } finally {
      try {
        if (inputFile.existsSync()) inputFile.deleteSync();
      } catch (_) {}
      try {
        if (scriptFile.existsSync()) scriptFile.deleteSync();
      } catch (_) {}
    }
  }

  static const String _windowsOcrScript = r'''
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

$src = [System.Drawing.Bitmap]::FromFile($ImagePath)
$tempPng = Join-Path $env:TEMP ("qr_ocr_3x_" + [guid]::NewGuid().ToString("N") + ".png")
try {
  # Sample bottom half luminance to auto-detect dark-theme portal screenshots.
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

  $scale = if ($src.Width -lt 1200) { 3 } elseif ($src.Width -lt 1800) { 2 } else { 1 }
  $w = $src.Width * $scale
  $h = $src.Height * $scale

  $dst = New-Object System.Drawing.Bitmap($w, $h)
  try {
    $g = [System.Drawing.Graphics]::FromImage($dst)
    try {
      $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
      $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
      $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
      if ($isDark) {
        $cm = New-Object System.Drawing.Imaging.ColorMatrix
        $cm.Matrix00 = -1; $cm.Matrix11 = -1; $cm.Matrix22 = -1
        $cm.Matrix40 = 1;  $cm.Matrix41 = 1;  $cm.Matrix42 = 1
        $ia = New-Object System.Drawing.Imaging.ImageAttributes
        $ia.SetColorMatrix($cm)
        $rect = New-Object System.Drawing.Rectangle(0, 0, $w, $h)
        $g.DrawImage($src, $rect, 0, 0, $src.Width, $src.Height, [System.Drawing.GraphicsUnit]::Pixel, $ia)
        $ia.Dispose()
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
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if ($null -eq $engine) {
      $lang = New-Object Windows.Globalization.Language("en-US")
      $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($lang)
    }
    $ocr = Await-WinRt ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])

    $words = New-Object System.Collections.ArrayList
    foreach ($line in $ocr.Lines) {
      foreach ($wObj in $line.Words) {
        [void]$words.Add([PSCustomObject]@{
          X = [double]$wObj.BoundingRect.X
          Y = [double]$wObj.BoundingRect.Y
          Text = [string]$wObj.Text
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

    if ($rows.Count -eq 0) {
      Write-Output "[]"
    } elseif ($rows.Count -eq 1) {
      Write-Output (ConvertTo-Json @($rows[0]) -Compress)
    } else {
      Write-Output (ConvertTo-Json $rows -Compress)
    }
  } finally {
    $stream.Dispose()
  }
} finally {
  $src.Dispose()
  if (Test-Path $tempPng) { Remove-Item -Force $tempPng -ErrorAction SilentlyContinue }
}
''';
}
