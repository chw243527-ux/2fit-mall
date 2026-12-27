import 'dart:typed_data';
import 'dart:ui' as ui;

import '../widgets/pattern_design_canvas.dart';

/// 구매자 디자인 스튜디오의 여러 레이어를 하나의 PNG 이미지로 합성합니다.
///
/// 레이어 순서:
/// 1. 배경과 의류 기본 이미지
/// 2. 첨부 디자인 이미지
/// 3. 패턴 드로잉(마스크 적용)
/// 4. 로고(위치·크기 적용)
/// 5. 팀명·문구
class DesignLayerComposer {
  const DesignLayerComposer._();

  static Future<ui.Image> compose({
    required ui.Image garmentImage,
    required ui.Size outputSize,
    required ui.Color garmentColor,
    ui.Image? uploadedDesign,
    ui.Image? patternImage,
    ui.Image? patternMask,
    List<PatternStroke> strokes = const [],
    ui.Image? logoImage,
    ui.Offset logoPosition = ui.Offset.zero,
    double logoScale = 1,
    String teamText = '',
    double devicePixelRatio = 1,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final bounds = ui.Offset.zero & outputSize;

    canvas.drawRect(
      bounds,
      ui.Paint()..color = const ui.Color(0xFFFFFFFF),
    );

    final garmentRect = _containRect(
      _imageSize(garmentImage),
      bounds,
    );
    canvas.drawImageRect(
      garmentImage,
      _imageRect(garmentImage),
      garmentRect,
      ui.Paint()
        ..colorFilter = ui.ColorFilter.mode(
          garmentColor.withAlpha(56),
          ui.BlendMode.color,
        )
        ..filterQuality = ui.FilterQuality.high,
    );

    final design = uploadedDesign;
    if (design != null) {
      final designBounds = bounds.deflate(outputSize.width * 0.035);
      canvas.drawImageRect(
        design,
        _imageRect(design),
        _containRect(_imageSize(design), designBounds),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
    }

    final pattern = patternImage;
    if (pattern != null) {
      final patternRect = _containRect(_imageSize(pattern), bounds);
      canvas.drawImageRect(
        pattern,
        _imageRect(pattern),
        patternRect,
        ui.Paint()
          ..color = const ui.Color(0xFFFFFFFF).withAlpha(125)
          ..blendMode = ui.BlendMode.srcOver
          ..filterQuality = ui.FilterQuality.high,
      );
    }

    if (strokes.isNotEmpty) {
      final strokeBounds = pattern == null
          ? bounds
          : _containRect(_imageSize(pattern), bounds);
      canvas.saveLayer(strokeBounds, ui.Paint());
      for (final stroke in strokes) {
        _drawStroke(canvas, stroke, strokeBounds);
      }
      final mask = patternMask;
      if (mask != null) {
        canvas.drawImageRect(
          mask,
          _imageRect(mask),
          strokeBounds,
          ui.Paint()
            ..blendMode = ui.BlendMode.dstIn
            ..filterQuality = ui.FilterQuality.high,
        );
      }
      canvas.restore();
    }

    final logo = logoImage;
    if (logo != null) {
      final logoSize = outputSize.width * 0.145 * logoScale;
      final center = ui.Offset(
        outputSize.width / 2 + logoPosition.dx * outputSize.width / 2,
        outputSize.height / 2 + logoPosition.dy * outputSize.height / 2,
      );
      final logoBounds = ui.Rect.fromCenter(
        center: center,
        width: logoSize,
        height: logoSize,
      );
      canvas.drawImageRect(
        logo,
        _imageRect(logo),
        _containRect(_imageSize(logo), logoBounds),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
    }

    final trimmedText = teamText.trim();
    if (trimmedText.isNotEmpty) {
      _drawTeamText(canvas, trimmedText, outputSize);
    }

    final picture = recorder.endRecording();
    return picture.toImage(
      (outputSize.width * devicePixelRatio).round(),
      (outputSize.height * devicePixelRatio).round(),
    );
  }

  static Future<Uint8List> composePng({
    required ui.Image garmentImage,
    required ui.Size outputSize,
    required ui.Color garmentColor,
    ui.Image? uploadedDesign,
    ui.Image? patternImage,
    ui.Image? patternMask,
    List<PatternStroke> strokes = const [],
    ui.Image? logoImage,
    ui.Offset logoPosition = ui.Offset.zero,
    double logoScale = 1,
    String teamText = '',
    double devicePixelRatio = 1,
  }) async {
    final image = await compose(
      garmentImage: garmentImage,
      outputSize: outputSize,
      garmentColor: garmentColor,
      uploadedDesign: uploadedDesign,
      patternImage: patternImage,
      patternMask: patternMask,
      strokes: strokes,
      logoImage: logoImage,
      logoPosition: logoPosition,
      logoScale: logoScale,
      teamText: teamText,
      devicePixelRatio: devicePixelRatio,
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('최종 디자인 PNG를 생성하지 못했습니다.');
    }
    return byteData.buffer.asUint8List();
  }

  static ui.Rect _imageRect(ui.Image image) => ui.Rect.fromLTWH(
        0,
        0,
        image.width.toDouble(),
        image.height.toDouble(),
      );

  static ui.Size _imageSize(ui.Image image) => ui.Size(
        image.width.toDouble(),
        image.height.toDouble(),
      );

  static ui.Rect _containRect(ui.Size source, ui.Rect bounds) {
    if (source.width <= 0 || source.height <= 0) return bounds;
    final scale = (bounds.width / source.width)
        .clamp(0.0, bounds.height / source.height)
        .toDouble();
    final width = source.width * scale;
    final height = source.height * scale;
    return ui.Rect.fromLTWH(
      bounds.left + (bounds.width - width) / 2,
      bounds.top + (bounds.height - height) / 2,
      width,
      height,
    );
  }

  static void _drawStroke(
    ui.Canvas canvas,
    PatternStroke stroke,
    ui.Rect destination,
  ) {
    if (stroke.points.isEmpty) return;
    final paint = ui.Paint()
      ..color = stroke.color
      ..strokeWidth = stroke.width * destination.shortestSide / 360
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..style = ui.PaintingStyle.stroke
      ..isAntiAlias = true;
    ui.Offset map(ui.Offset point) => ui.Offset(
          destination.left + point.dx * destination.width,
          destination.top + point.dy * destination.height,
        );
    if (stroke.points.length == 1) {
      canvas.drawCircle(
        map(stroke.points.first),
        paint.strokeWidth / 2,
        paint..style = ui.PaintingStyle.fill,
      );
      return;
    }
    final path = ui.Path()..moveTo(map(stroke.points.first).dx, map(stroke.points.first).dy);
    for (final point in stroke.points.skip(1)) {
      final mapped = map(point);
      path.lineTo(mapped.dx, mapped.dy);
    }
    canvas.drawPath(path, paint);
  }

  static void _drawTeamText(ui.Canvas canvas, String text, ui.Size size) {
    final paragraphBuilder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textAlign: ui.TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
      ),
    )
      ..pushStyle(
        ui.TextStyle(
          color: const ui.Color(0xFFFFFFFF),
          fontSize: size.width * 0.035,
          fontWeight: ui.FontWeight.w700,
        ),
      )
      ..addText(text);
    final paragraph = paragraphBuilder.build()
      ..layout(ui.ParagraphConstraints(width: size.width * 0.72));
    final x = (size.width - paragraph.maxIntrinsicWidth) / 2;
    final y = size.height - paragraph.height - size.height * 0.06;
    canvas.drawRRect(
      ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(
          x - size.width * 0.025,
          y - size.height * 0.015,
          paragraph.maxIntrinsicWidth + size.width * 0.05,
          paragraph.height + size.height * 0.03,
        ),
        const ui.Radius.circular(6),
      ),
      ui.Paint()..color = const ui.Color(0xA0000000),
    );
    canvas.drawParagraph(paragraph, ui.Offset(x, y));
  }
}
