import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/ai/ocr_document.dart';
import '../../theme/tokens.dart';
import 'timetable_crop_painter.dart';

enum _DragHandle { none, topLeft, topRight, bottomLeft, bottomRight, move }

/// Pure-Flutter pre-OCR interactive crop & 90° rotate viewport (`UC-07.1`).
/// Uses a memoized `ResizeImage(MemoryImage, width: 1280)` preview, `>= 48dp`
/// corner hit targets, dual-contrast Observatory brackets, and a non-scrolling
/// gesture surface that never fights `DraggableScrollableSheet`.
class TimetableCropEditor extends StatefulWidget {
  const TimetableCropEditor({
    super.key,
    required this.bytes,
    required this.transform,
    required this.onChanged,
    required this.onChangeImage,
    this.isDesktop = false,
    this.disabled = false,
  });

  final Uint8List bytes;
  final OcrImageTransform transform;
  final ValueChanged<OcrImageTransform> onChanged;
  final VoidCallback onChangeImage;
  final bool isDesktop;
  final bool disabled;

  @override
  State<TimetableCropEditor> createState() => _TimetableCropEditorState();
}

class _TimetableCropEditorState extends State<TimetableCropEditor> {
  static const double _minNormSpan = 0.15;
  static const double _minHandlePx = 96.0;
  static const double _hitRadius = 28.0; // >= 56dp diameter hit zone per corner

  late ImageProvider _previewProvider = _buildProvider(widget.bytes);
  ImageStream? _imageStream;
  ImageStreamListener? _streamListener;
  Size? _intrinsicSize;
  _DragHandle _activeHandle = _DragHandle.none;
  Offset _lastLocal = Offset.zero;

  static ImageProvider _buildProvider(Uint8List bytes) =>
      ResizeImage(MemoryImage(bytes), width: 1280, allowUpscaling: false);

  @override
  void initState() {
    super.initState();
    _resolveIntrinsicSize();
  }

  @override
  void didUpdateWidget(covariant TimetableCropEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      _detachStream();
      _intrinsicSize = null;
      _previewProvider = _buildProvider(widget.bytes);
      _resolveIntrinsicSize();
    }
  }

  @override
  void dispose() {
    _detachStream();
    super.dispose();
  }

  void _detachStream() {
    if (_imageStream != null && _streamListener != null) {
      _imageStream!.removeListener(_streamListener!);
    }
    _imageStream = null;
    _streamListener = null;
  }

  void _resolveIntrinsicSize() {
    final stream = _previewProvider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, sync) {
      if (!mounted) return;
      final sz = Size(info.image.width.toDouble(), info.image.height.toDouble());
      if (_intrinsicSize == sz) return;
      if (sync) { _intrinsicSize = sz; } else { setState(() => _intrinsicSize = sz); }
    }, onError: (_, __) {});
    _imageStream = stream;
    _streamListener = listener;
    stream.addListener(listener);
  }

  Rect _fittedImageRect(Size viewport) {
    final raw = _intrinsicSize ?? const Size(4, 3);
    final rotated = widget.transform.normalizedTurns % 2 == 1 ? Size(raw.height, raw.width) : raw;
    final fitted = applyBoxFit(BoxFit.contain, rotated, viewport).destination;
    return Rect.fromLTWH((viewport.width - fitted.width) / 2, (viewport.height - fitted.height) / 2, fitted.width, fitted.height);
  }

  Rect _cropPixelRect(Rect imgRect) {
    final c = widget.transform.crop;
    return Rect.fromLTRB(imgRect.left + c.left * imgRect.width, imgRect.top + c.top * imgRect.height, imgRect.left + c.right * imgRect.width, imgRect.top + c.bottom * imgRect.height);
  }

  _DragHandle _hitTest(Offset pos, Rect cropPx) {
    final corners = [
      (_DragHandle.topLeft, cropPx.topLeft),
      (_DragHandle.topRight, cropPx.topRight),
      (_DragHandle.bottomLeft, cropPx.bottomLeft),
      (_DragHandle.bottomRight, cropPx.bottomRight),
    ];
    _DragHandle best = _DragHandle.none;
    var bestDist = _hitRadius;
    for (final (h, pt) in corners) {
      final d = (pos - pt).distance;
      if (d <= bestDist) {
        bestDist = d;
        best = h;
      }
    }
    if (best != _DragHandle.none) return best;
    return cropPx.contains(pos) ? _DragHandle.move : _DragHandle.none;
  }

  void _onPanStart(DragStartDetails d, Rect imgRect) {
    if (widget.disabled) return;
    final cropPx = _cropPixelRect(imgRect);
    final h = _hitTest(d.localPosition, cropPx);
    if (h == _DragHandle.none) return;
    setState(() {
      _activeHandle = h;
      _lastLocal = d.localPosition;
    });
  }

  void _onPanUpdate(DragUpdateDetails d, Rect imgRect) {
    if (_activeHandle == _DragHandle.none || imgRect.width <= 0 || imgRect.height <= 0) return;
    final delta = d.localPosition - _lastLocal;
    _lastLocal = d.localPosition;
    final dx = delta.dx / imgRect.width;
    final dy = delta.dy / imgRect.height;
    final minW = math.max(_minNormSpan, math.min(0.85, _minHandlePx / imgRect.width));
    final minH = math.max(_minNormSpan, math.min(0.85, _minHandlePx / imgRect.height));
    final c = widget.transform.crop;

    final maxL = math.max(0.0, c.right - minW), minR = math.min(1.0, c.left + minW);
    final maxT = math.max(0.0, c.bottom - minH), minB = math.min(1.0, c.top + minH);

    OcrCropRect next;
    switch (_activeHandle) {
      case _DragHandle.topLeft:
        next = OcrCropRect(left: (c.left + dx).clamp(0.0, maxL), top: (c.top + dy).clamp(0.0, maxT), right: c.right, bottom: c.bottom);
      case _DragHandle.topRight:
        next = OcrCropRect(left: c.left, top: (c.top + dy).clamp(0.0, maxT), right: (c.right + dx).clamp(minR, 1.0), bottom: c.bottom);
      case _DragHandle.bottomLeft:
        next = OcrCropRect(left: (c.left + dx).clamp(0.0, maxL), top: c.top, right: c.right, bottom: (c.bottom + dy).clamp(minB, 1.0));
      case _DragHandle.bottomRight:
        next = OcrCropRect(left: c.left, top: c.top, right: (c.right + dx).clamp(minR, 1.0), bottom: (c.bottom + dy).clamp(minB, 1.0));
      case _DragHandle.move:
        final w = c.width, h = c.height;
        final nl = (c.left + dx).clamp(0.0, math.max(0.0, 1.0 - w)).toDouble();
        final nt = (c.top + dy).clamp(0.0, math.max(0.0, 1.0 - h)).toDouble();
        next = OcrCropRect(left: nl, top: nt, right: nl + w, bottom: nt + h);
      case _DragHandle.none:
        return;
    }
    widget.onChanged(widget.transform.withCrop(next));
  }

  void _onPanEnd() {
    if (_activeHandle != _DragHandle.none) {
      setState(() => _activeHandle = _DragHandle.none);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.obs;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Semantics(
            label: 'Timetable crop preview',
            hint: 'Drag corners to frame the weekly grid, or use Rotate and Scan timetable below.',
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.surfaceElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.hairline),
              ),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final viewport = Size(constraints.maxWidth, constraints.maxHeight);
                  final imgRect = _fittedImageRect(viewport);
                  final cropPx = _cropPixelRect(imgRect);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) => _onPanStart(d, imgRect),
                    onPanUpdate: (d) => _onPanUpdate(d, imgRect),
                    onPanEnd: (_) => _onPanEnd(),
                    onPanCancel: _onPanEnd,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Positioned.fromRect(
                          rect: imgRect,
                          child: RotatedBox(
                            quarterTurns: widget.transform.normalizedTurns,
                            child: Image(
                              image: _previewProvider,
                              fit: BoxFit.fill,
                              excludeFromSemantics: true,
                              errorBuilder: (_, __, ___) => Center(
                                child: Text(
                                  widget.isDesktop
                                      ? 'Preview unavailable — choose Scan timetable to read this file.'
                                      : 'Preview unavailable — tap Scan timetable to read this file.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12.5, color: c.inkMuted),
                                ),
                              ),
                            ),
                          ),
                        ),
                        CustomPaint(
                          painter: TimetableCropOverlayPainter(
                            imgRect: imgRect,
                            cropRect: cropPx,
                            accent: c.accent,
                            isDark: isDark,
                            showGrid: _activeHandle != _DragHandle.none,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Tooltip(
                  message: widget.isDesktop ? 'Rotate 90° clockwise (R)' : 'Rotate 90° clockwise',
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: widget.disabled
                        ? null
                        : () => widget.onChanged(widget.transform.rotateClockwise()),
                    icon: const Icon(Icons.rotate_right_rounded, size: 18),
                    label: const Text('Rotate 90°'),
                  ),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: (widget.disabled || widget.transform.isIdentity)
                      ? null
                      : () => widget.onChanged(OcrImageTransform.identity),
                  child: const Text('Reset'),
                ),
              ],
            ),
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: widget.disabled ? null : widget.onChangeImage,
              icon: const Icon(Icons.upload_file_rounded, size: 17),
              label: const Text('Change image'),
            ),
          ],
        ),
      ],
    );
  }
}
