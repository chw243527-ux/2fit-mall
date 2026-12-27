import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../utils/theme.dart';

/// 캔버스 내부 좌표를 0~1로 저장하는 자유선 스트로크입니다.
/// 해상도와 화면 크기가 달라져도 동일한 위치에 복원할 수 있습니다.
class PatternStroke {
  final List<Offset> points;
  final Color color;
  final double width;

  const PatternStroke({
    required this.points,
    required this.color,
    required this.width,
  });

  PatternStroke copyWith({
    List<Offset>? points,
    Color? color,
    double? width,
  }) {
    return PatternStroke(
      points: points ?? this.points,
      color: color ?? this.color,
      width: width ?? this.width,
    );
  }
}

/// 앞면·뒷면별 패턴 이미지와 디자인 가능 영역 마스크입니다.
///
/// pattern은 사용자에게 보이는 의류 패턴이며, mask는 알파 채널 기준으로
/// 디자인을 허용할 영역이 흰색(불투명)으로 표시된 PNG여야 합니다.
class PatternCanvasSide {
  final ImageProvider<Object> pattern;
  final ImageProvider<Object>? mask;

  const PatternCanvasSide({
    required this.pattern,
    this.mask,
  });
}

class PatternCanvasValue {
  final bool front;
  final List<PatternStroke> frontStrokes;
  final List<PatternStroke> backStrokes;

  const PatternCanvasValue({
    required this.front,
    required this.frontStrokes,
    required this.backStrokes,
  });

  List<PatternStroke> get activeStrokes => front ? frontStrokes : backStrokes;
}

/// 앞면·뒷면 패턴 위에 직접 그리되, mask 영역 밖으로는 표시하지 않는 캔버스입니다.
///
/// 마스크 적용은 [BlendMode.dstIn]을 사용합니다.
/// - mask의 알파가 1인 픽셀: 디자인 표시
/// - mask의 알파가 0인 픽셀: 디자인 제거
/// 따라서 목, 소매, 밑단, 봉제선 바깥을 투명하게 만든 마스크 PNG를
/// 상품별로 준비하면 의류 영역 밖 드로잉을 막을 수 있습니다.
class PatternDesignCanvas extends StatefulWidget {
  final PatternCanvasSide front;
  final PatternCanvasSide back;
  final List<PatternStroke> frontStrokes;
  final List<PatternStroke> backStrokes;
  final Color drawingColor;
  final double brushWidth;
  final ValueChanged<PatternCanvasValue>? onChanged;
  final ValueChanged<bool>? onSideChanged;
  final bool showControls;
  final bool initialFront;

  const PatternDesignCanvas({
    super.key,
    required this.front,
    required this.back,
    this.frontStrokes = const [],
    this.backStrokes = const [],
    this.drawingColor = const Color(0xFF17242B),
    this.brushWidth = 6,
    this.onChanged,
    this.onSideChanged,
    this.showControls = true,
    this.initialFront = true,
  });

  @override
  State<PatternDesignCanvas> createState() => _PatternDesignCanvasState();
}

class _PatternDesignCanvasState extends State<PatternDesignCanvas> {
  ui.Image? _frontPattern;
  ui.Image? _backPattern;
  ui.Image? _frontMask;
  ui.Image? _backMask;
  late List<PatternStroke> _frontStrokes;
  late List<PatternStroke> _backStrokes;
  bool _frontSide = true;
  PatternStroke? _activeStroke;
  bool _canvasFrameScheduled = false;

  @override
  void initState() {
    super.initState();
    _frontStrokes = List<PatternStroke>.from(widget.frontStrokes);
    _backStrokes = List<PatternStroke>.from(widget.backStrokes);
    _frontSide = widget.initialFront;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveImages();
  }

  @override
  void didUpdateWidget(covariant PatternDesignCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.frontStrokes != widget.frontStrokes) {
      _frontStrokes = List<PatternStroke>.from(widget.frontStrokes);
    }
    if (oldWidget.backStrokes != widget.backStrokes) {
      _backStrokes = List<PatternStroke>.from(widget.backStrokes);
    }
    if (oldWidget.front.pattern != widget.front.pattern ||
        oldWidget.front.mask != widget.front.mask ||
        oldWidget.back.pattern != widget.back.pattern ||
        oldWidget.back.mask != widget.back.mask) {
      _resolveImages();
    }
  }

  Future<void> _resolveImages() async {
    final frontPattern = await _resolve(widget.front.pattern);
    final backPattern = await _resolve(widget.back.pattern);
    final frontMask = widget.front.mask == null
        ? null
        : await _resolve(widget.front.mask!);
    final backMask = widget.back.mask == null
        ? null
        : await _resolve(widget.back.mask!);
    if (!mounted) return;
    setState(() {
      _frontPattern = frontPattern;
      _backPattern = backPattern;
      _frontMask = frontMask;
      _backMask = backMask;
    });
  }

  Future<ui.Image?> _resolve(ImageProvider<Object> provider) async {
    final configuration = createLocalImageConfiguration(context);
    final stream = provider.resolve(configuration);
    final completer = Completer<ui.Image?>();
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(info.image);
      },
      onError: (_, __) {
        stream.removeListener(listener);
        if (!completer.isCompleted) completer.complete(null);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  List<PatternStroke> get _activeStrokes =>
      _frontSide ? _frontStrokes : _backStrokes;

  ui.Image? get _activePattern => _frontSide ? _frontPattern : _backPattern;

  ui.Image? get _activeMask => _frontSide ? _frontMask : _backMask;

  void _emitChanged() {
    widget.onChanged?.call(
      PatternCanvasValue(
        front: _frontSide,
        frontStrokes: List.unmodifiable(_frontStrokes),
        backStrokes: List.unmodifiable(_backStrokes),
      ),
    );
  }

  Offset _toNormalized(Offset local, Size size) {
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0).toDouble(),
      (local.dy / size.height).clamp(0.0, 1.0).toDouble(),
    );
  }

  void _scheduleCanvasRebuild() {
    if (_canvasFrameScheduled || !mounted) return;
    _canvasFrameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _canvasFrameScheduled = false;
      if (mounted) setState(() {});
    });
  }

  bool _isFarEnough(Offset next, List<Offset> points) {
    if (points.isEmpty) return true;
    // 정규화 좌표 기준 약 0.35% 미만의 이동은 버려 포인트 수를 제한합니다.
    return (next - points.last).distance >= 0.0035;
  }

  void _startStroke(DragStartDetails details, Size size) {
    final point = _toNormalized(details.localPosition, size);
    _activeStroke = PatternStroke(
      points: [point],
      color: widget.drawingColor,
      width: widget.brushWidth,
    );
    _scheduleCanvasRebuild();
  }

  void _updateStroke(DragUpdateDetails details, Size size) {
    final current = _activeStroke;
    if (current == null) return;
    final point = _toNormalized(details.localPosition, size);
    if (!_isFarEnough(point, current.points)) return;
    final next = current.copyWith(
      points: [...current.points, point],
    );
    _activeStroke = next;
    _scheduleCanvasRebuild();
  }

  void _finishStroke() {
    final stroke = _activeStroke;
    if (stroke == null) return;
    setState(() {
      if (_frontSide) {
        _frontStrokes = [..._frontStrokes, stroke];
      } else {
        _backStrokes = [..._backStrokes, stroke];
      }
      _activeStroke = null;
    });
    _emitChanged();
  }

  void _undo() {
    if (_activeStrokes.isEmpty) return;
    setState(() {
      if (_frontSide) {
        _frontStrokes = [..._frontStrokes]..removeLast();
      } else {
        _backStrokes = [..._backStrokes]..removeLast();
      }
    });
    _emitChanged();
  }

  void _clear() {
    if (_activeStrokes.isEmpty) return;
    setState(() {
      if (_frontSide) {
        _frontStrokes = [];
      } else {
        _backStrokes = [];
      }
    });
    _emitChanged();
  }

  void _selectSide(bool front) {
    if (_frontSide == front) return;
    setState(() {
      _frontSide = front;
      _activeStroke = null;
    });
    widget.onSideChanged?.call(front);
    _emitChanged();
  }

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(
          constraints.maxWidth,
          constraints.maxWidth * 1.05,
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (details) => _startStroke(details, size),
          onPanUpdate: (details) => _updateStroke(details, size),
          onPanEnd: (_) => _finishStroke(),
          child: RepaintBoundary(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: CustomPaint(
                isComplex: true,
                willChange: true,
                painter: _PatternDesignPainter(
                  pattern: _activePattern,
                  mask: _activeMask,
                  strokes: [
                    ..._activeStrokes,
                    if (_activeStroke != null) _activeStroke!,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showControls) ...[
          Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text('앞면 (${_frontStrokes.length})'),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('뒷면 (${_backStrokes.length})'),
                    ),
                  ],
                  selected: {_frontSide},
                  onSelectionChanged: (selection) {
                    if (selection.isNotEmpty) _selectSide(selection.first);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _frontSide
                ? '앞면 패턴에 그리고 있습니다 · ${_frontStrokes.length}개 스트로크'
                : '뒷면 패턴에 그리고 있습니다 · ${_backStrokes.length}개 스트로크',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _activeStrokes.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo_rounded, size: 18),
                label: const Text('실행 취소'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _activeStrokes.isEmpty ? null : _clear,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('현재 면 지우기'),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        AspectRatio(
          aspectRatio: 0.95,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: ColoredBox(
              color: Colors.white,
              child: _activePattern == null
                  ? const Center(child: CircularProgressIndicator())
                  : content,
            ),
          ),
        ),
      ],
    );
  }
}

class _PatternDesignPainter extends CustomPainter {
  final ui.Image? pattern;
  final ui.Image? mask;
  final List<PatternStroke> strokes;

  const _PatternDesignPainter({
    required this.pattern,
    required this.mask,
    required this.strokes,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final image = pattern;
    if (image == null) return;

    final source = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final destination = _containRect(
      source.size,
      Offset.zero & size,
    );

    canvas.drawImageRect(
      image,
      source,
      destination,
      Paint()..filterQuality = FilterQuality.high,
    );

    if (strokes.isEmpty) return;

    // 스트로크 레이어를 먼저 만든 뒤 mask의 알파를 dstIn으로 적용합니다.
    // 패턴 이미지 자체는 그대로 유지되고, 사용자가 그린 부분만 잘립니다.
    canvas.saveLayer(destination, Paint());
    for (final stroke in strokes) {
      _drawStroke(canvas, stroke, destination);
    }
    final maskImage = mask;
    if (maskImage != null) {
      final maskSource = Rect.fromLTWH(
        0,
        0,
        maskImage.width.toDouble(),
        maskImage.height.toDouble(),
      );
      canvas.drawImageRect(
        maskImage,
        maskSource,
        destination,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..filterQuality = FilterQuality.high,
      );
    }
    canvas.restore();
  }

  void _drawStroke(Canvas canvas, PatternStroke stroke, Rect destination) {
    if (stroke.points.isEmpty) return;
    final paint = Paint()
      ..color = stroke.color
      ..strokeWidth = stroke.width * destination.shortestSide / 360
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;
    if (stroke.points.length == 1) {
      final point = _map(stroke.points.first, destination);
      canvas.drawCircle(point, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      return;
    }
    final path = Path()..moveTo(
        _map(stroke.points.first, destination).dx,
        _map(stroke.points.first, destination).dy,
      );
    for (final point in stroke.points.skip(1)) {
      final mapped = _map(point, destination);
      path.lineTo(mapped.dx, mapped.dy);
    }
    canvas.drawPath(path, paint);
  }

  Offset _map(Offset normalized, Rect destination) => Offset(
        destination.left + normalized.dx * destination.width,
        destination.top + normalized.dy * destination.height,
      );

  Rect _containRect(Size source, Rect bounds) {
    final scale = (bounds.width / source.width).clamp(
      0.0,
      bounds.height / source.height,
    ).toDouble();
    final width = source.width * scale;
    final height = source.height * scale;
    return Rect.fromLTWH(
      bounds.left + (bounds.width - width) / 2,
      bounds.top + (bounds.height - height) / 2,
      width,
      height,
    );
  }

  @override
  bool shouldRepaint(covariant _PatternDesignPainter oldDelegate) =>
      oldDelegate.pattern != pattern ||
      oldDelegate.mask != mask ||
      oldDelegate.strokes != strokes;
}
