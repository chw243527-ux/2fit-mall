import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

/// 섹션 이미지의 표시 영역을 직접 조정하는 편집기입니다.
///
/// 이미지 원본은 변경하지 않고, 화면에 보이는 정사각형 영역만 PNG로
/// 캡처해 업로드합니다. 따라서 모바일·웹에서 동일하게 확대/축소 및
/// 드래그 위치를 저장할 수 있습니다.
class SectionImageCropEditor extends StatefulWidget {
  const SectionImageCropEditor({
    super.key,
    required this.imageBytes,
    required this.title,
  });

  final Uint8List imageBytes;
  final String title;

  static Future<Uint8List?> open(
    BuildContext context, {
    required Uint8List imageBytes,
    required String title,
  }) {
    return showDialog<Uint8List>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          SectionImageCropEditor(imageBytes: imageBytes, title: title),
    );
  }

  @override
  State<SectionImageCropEditor> createState() => _SectionImageCropEditorState();
}

class _SectionImageCropEditorState extends State<SectionImageCropEditor> {
  final _transformController = TransformationController();
  final _previewKey = GlobalKey();
  bool _isSaving = false;
  double _imageAspectRatio = 1.0;

  @override
  void initState() {
    super.initState();
    _readImageRatio();
  }

  Future<void> _readImageRatio() async {
    try {
      final codec = await ui.instantiateImageCodec(widget.imageBytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final ratio = image.width / image.height;
      image.dispose();
      codec.dispose();
      if (mounted && ratio.isFinite && ratio > 0) {
        setState(() => _imageAspectRatio = ratio);
      }
    } catch (_) {
      // 비율을 읽지 못하면 정사각형 미리보기로 안전하게 폴백합니다.
    }
  }

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _reset() {
    _transformController.value = Matrix4.identity();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final renderObject = _previewKey.currentContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('이미지 미리보기를 준비하지 못했습니다.');
      }
      final boundary = renderObject;
      final image = await boundary.toImage(
        pixelRatio: MediaQuery.devicePixelRatioOf(context)
            .clamp(1.0, 3.0)
            .toDouble(),
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('이미지 변환에 실패했습니다.');
      if (mounted) Navigator.of(context).pop(data.buffer.asUint8List());
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('이미지 저장에 실패했습니다: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxPreviewWidth = (screenWidth - 64).clamp(220.0, 460.0).toDouble();
    const maxPreviewHeight = 460.0;
    var previewWidth = maxPreviewWidth;
    var previewHeight = previewWidth / _imageAspectRatio;
    if (previewHeight > maxPreviewHeight) {
      previewHeight = maxPreviewHeight;
      previewWidth = previewHeight * _imageAspectRatio;
    }

    return AlertDialog(
      scrollable: true,
      title: Text(
        '${widget.title} 표시 영역',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '이미지를 확대하거나 축소한 뒤 드래그하여\n섹션에 보일 부분을 맞춰주세요.',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Color(0xFF687386),
              ),
            ),
            const SizedBox(height: 12),
            RepaintBoundary(
              key: _previewKey,
              child: SizedBox(
                width: previewWidth,
                height: previewHeight,
                child: ClipRect(
                  child: ColoredBox(
                    color: Colors.white,
                    child: InteractiveViewer(
                      transformationController: _transformController,
                      minScale: 0.5,
                      maxScale: 5.0,
                      boundaryMargin: const EdgeInsets.all(180),
                      child: SizedBox(
                        width: previewWidth,
                        height: previewHeight,
                        child: Image.memory(
                          widget.imageBytes,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.high,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Row(
              children: [
                Icon(Icons.zoom_in_rounded, size: 16, color: Color(0xFF687386)),
                SizedBox(width: 4),
                Text(
                  '핀치 또는 마우스 휠로 확대·축소 · 이미지를 끌어 위치 조정',
                  style: TextStyle(fontSize: 11, color: Color(0xFF687386)),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _isSaving ? null : _reset,
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('처음 위치로'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('취소'),
        ),
        FilledButton.icon(
          onPressed: _isSaving ? null : _save,
          icon: _isSaving
              ? const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 17),
          label: const Text('이 영역으로 저장'),
        ),
      ],
    );
  }
}
