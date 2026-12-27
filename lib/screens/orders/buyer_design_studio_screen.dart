import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/models.dart';
import '../../utils/navigation_helper.dart';
import '../../utils/theme.dart';
import '../../widgets/net_image.dart';

/// 구매자가 상품별 디자인 파일을 첨부해 제작 전 시안을 확인하는 화면입니다.
/// 관리자 등록 디자인은 유지하고, 구매자 파일은 상담용 미리보기로만 사용합니다.
class BuyerDesignStudioScreen extends StatefulWidget {
  final ProductModel product;

  const BuyerDesignStudioScreen({super.key, required this.product});

  @override
  State<BuyerDesignStudioScreen> createState() =>
      _BuyerDesignStudioScreenState();
}

class _BuyerDesignStudioScreenState extends State<BuyerDesignStudioScreen> {
  static const _maxFileBytes = 10 * 1024 * 1024;
  static const _maxImagePixels = 16 * 1024 * 1024;
  static const _kakaoUrl = 'https://pf.kakao.com/_MQxjXX/chat';

  Uint8List? _frontBytes;
  Uint8List? _backBytes;
  Uint8List? _frontLogoBytes;
  Uint8List? _backLogoBytes;
  String _frontName = '';
  String _backName = '';
  String _frontLogoName = '';
  String _backLogoName = '';
  bool _frontSide = true;
  Offset _frontLogoPosition = Offset.zero;
  Offset _backLogoPosition = Offset.zero;
  double _logoScale = 1;
  Color _garmentColor = const Color(0xFF17324D);
  double _hue = 210;
  double _saturation = 0.70;
  double _brightness = 0.30;
  late final TextEditingController _hexController;
  late final TextEditingController _teamTextController;
  bool _saving = false;
  bool _consulting = false;

  Uint8List? get _activeBytes => _frontSide ? _frontBytes : _backBytes;
  String get _activeName => _frontSide ? _frontName : _backName;
  Uint8List? get _activeLogoBytes =>
      _frontSide ? _frontLogoBytes : _backLogoBytes;
  String get _activeLogoName => _frontSide ? _frontLogoName : _backLogoName;
  Offset get _activeLogoPosition =>
      _frontSide ? _frontLogoPosition : _backLogoPosition;

  /// 상품 이미지 순서로 의류 앞·뒷면 목업을 구분합니다.
  /// 첫 번째 이미지는 앞면, 두 번째 이미지는 뒷면이며,
  /// 뒷면 이미지가 없으면 앞면 이미지를 대체 이미지로 사용합니다.
  String? get _activeGarmentImage {
    final images = widget.product.images;
    if (images.isEmpty) return null;
    if (_frontSide || images.length < 2) return images.first;
    return images[1];
  }

  /// 업로드 이미지 가장자리와 연결된 흰색 배경만 투명하게 만듭니다.
  ///
  /// 가장자리에서 시작하는 flood-fill을 사용하므로, 디자인 내부에
  /// 갇힌 흰색 글자·도형은 제거하지 않습니다. JPEG의 미세한 흰색
  /// 압축 노이즈도 함께 처리해 의류 위에 흰색 사각형이 남지 않게 합니다.
  Uint8List? _removeWhiteBackground(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;

    final image = img.bakeOrientation(decoded);
    final width = image.width;
    final height = image.height;
    if (width == 0 || height == 0 || width * height > _maxImagePixels) {
      return null;
    }

    const whiteThreshold = 238;
    const channelSpread = 24;
    bool isBackgroundPixel(img.Pixel pixel) {
      final r = pixel.r.toInt();
      final g = pixel.g.toInt();
      final b = pixel.b.toInt();
      return r >= whiteThreshold &&
          g >= whiteThreshold &&
          b >= whiteThreshold &&
          (r - g).abs() <= channelSpread &&
          (r - b).abs() <= channelSpread &&
          (g - b).abs() <= channelSpread;
    }

    final visited = List<bool>.filled(width * height, false);
    final queue = <int>[];
    void enqueue(int x, int y) {
      if (x < 0 || x >= width || y < 0 || y >= height) return;
      final index = y * width + x;
      if (visited[index] || !isBackgroundPixel(image.getPixel(x, y))) return;
      visited[index] = true;
      queue.add(index);
    }

    for (var x = 0; x < width; x++) {
      enqueue(x, 0);
      enqueue(x, height - 1);
    }
    for (var y = 1; y < height - 1; y++) {
      enqueue(0, y);
      enqueue(width - 1, y);
    }

    for (var cursor = 0; cursor < queue.length; cursor++) {
      final index = queue[cursor];
      final x = index % width;
      final y = index ~/ width;
      final pixel = image.getPixel(x, y);
      image.setPixelRgba(
        x,
        y,
        pixel.r.toInt(),
        pixel.g.toInt(),
        pixel.b.toInt(),
        0,
      );
      enqueue(x - 1, y);
      enqueue(x + 1, y);
      enqueue(x, y - 1);
      enqueue(x, y + 1);
    }

    return Uint8List.fromList(img.encodePng(image));
  }

  @override
  void initState() {
    super.initState();
    _hexController = TextEditingController(text: '#17324D');
    _teamTextController = TextEditingController();
    _loadDesignDraft();
  }

  String get _draftKey => 'buyer_design_draft_${widget.product.id}';

  Future<void> _loadDesignDraft() async {
    try {
      final box = await Hive.openBox('buyer_design_drafts');
      final raw = box.get(_draftKey);
      if (!mounted || raw is! Map) return;
      final draft = Map<String, dynamic>.from(raw);
      final hex = draft['hex']?.toString();
      final color = hex == null ? null : _colorFromHex(hex);
      setState(() {
        _frontBytes = _bytesFromDraft(draft['frontBytes']);
        _backBytes = _bytesFromDraft(draft['backBytes']);
        _frontLogoBytes = _bytesFromDraft(draft['frontLogoBytes']);
        _backLogoBytes = _bytesFromDraft(draft['backLogoBytes']);
        _frontName = draft['frontName']?.toString() ?? '';
        _backName = draft['backName']?.toString() ?? '';
        _frontLogoName = draft['frontLogoName']?.toString() ?? '';
        _backLogoName = draft['backLogoName']?.toString() ?? '';
        _frontLogoPosition = _offsetFromDraft(draft['frontLogoPosition']);
        _backLogoPosition = _offsetFromDraft(draft['backLogoPosition']);
        _logoScale = (draft['logoScale'] as num?)?.toDouble() ?? 1;
        _teamTextController.text = draft['teamText']?.toString() ?? '';
        if (color != null) {
          _garmentColor = color;
          final hsv = HSVColor.fromColor(color);
          _hue = hsv.hue;
          _saturation = hsv.saturation;
          _brightness = hsv.value;
          _hexController.text = _hex(color);
        }
      });
    } catch (_) {
      // 저장소를 사용할 수 없는 환경에서도 미리보기 기능은 계속 동작합니다.
    }
  }

  Uint8List? _bytesFromDraft(Object? value) {
    if (value is Uint8List) return value;
    if (value is List) return Uint8List.fromList(value.cast<int>());
    return null;
  }

  Offset _offsetFromDraft(Object? value) {
    if (value is Map) {
      return Offset(
        (value['x'] as num?)?.toDouble() ?? 0,
        (value['y'] as num?)?.toDouble() ?? 0,
      );
    }
    return Offset.zero;
  }

  Color? _colorFromHex(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    if (normalized.length != 6) return null;
    final parsed = int.tryParse(normalized, radix: 16);
    return parsed == null ? null : Color(0xFF000000 | parsed);
  }

  Future<bool> _saveDesignDraft() async {
    if (_saving) return false;
    if (mounted) setState(() => _saving = true);
    try {
      final box = await Hive.openBox('buyer_design_drafts');
      await box.put(_draftKey, {
        'frontBytes': _frontBytes,
        'backBytes': _backBytes,
        'frontLogoBytes': _frontLogoBytes,
        'backLogoBytes': _backLogoBytes,
        'frontName': _frontName,
        'backName': _backName,
        'frontLogoName': _frontLogoName,
        'backLogoName': _backLogoName,
        'frontLogoPosition': {
          'x': _frontLogoPosition.dx,
          'y': _frontLogoPosition.dy,
        },
        'backLogoPosition': {
          'x': _backLogoPosition.dx,
          'y': _backLogoPosition.dy,
        },
        'logoScale': _logoScale,
        'hex': _hex(_garmentColor),
        'teamText': _teamTextController.text.trim(),
        'savedAt': DateTime.now().toIso8601String(),
      });
      if (mounted) _showMessage('디자인 초안을 저장했습니다.');
      return true;
    } catch (_) {
      if (mounted) _showMessage('디자인을 저장하지 못했습니다. 잠시 후 다시 시도해 주세요.');
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAndOpenOrderConsultation() async {
    if (_consulting) return;
    if (mounted) setState(() => _consulting = true);
    try {
      final saved = await _saveDesignDraft();
      if (!saved || !mounted) return;
      await _openKakao();
    } finally {
      if (mounted) setState(() => _consulting = false);
    }
  }

  @override
  void dispose() {
    _hexController.dispose();
    _teamTextController.dispose();
    super.dispose();
  }

  Future<void> _pickDesign({required bool front}) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (!mounted || result.isEmpty) return;
    final file = result.files.first;
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      if (mounted) _showMessage('파일을 읽을 수 없습니다. 이미지 파일을 다시 선택해 주세요.');
      return;
    }
    if (!mounted || bytes.isEmpty) {
      _showMessage('파일을 읽을 수 없습니다. 이미지 파일을 다시 선택해 주세요.');
      return;
    }
    if (bytes.length > _maxFileBytes) {
      _showMessage('이미지는 10MB 이하로 선택해 주세요.');
      return;
    }
    Uint8List? transparentBytes;
    try {
      transparentBytes = _removeWhiteBackground(bytes);
    } catch (_) {
      if (mounted) _showMessage('이미지를 처리하지 못했습니다. 다른 파일을 선택해 주세요.');
      return;
    }
    if (transparentBytes == null || transparentBytes.isEmpty) {
      _showMessage('이미지 배경을 처리할 수 없습니다. PNG 또는 JPG 파일을 다시 선택해 주세요.');
      return;
    }
    final transparentName = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '.png');
    setState(() {
      if (front) {
        _frontBytes = transparentBytes;
        _frontName = transparentName;
        _frontSide = true;
      } else {
        _backBytes = transparentBytes;
        _backName = transparentName;
        _frontSide = false;
      }
    });
    _showMessage('흰색 배경을 제거한 투명 PNG로 변환했습니다.');
  }

  Future<void> _pickLogo({required bool front}) async {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
    );
    if (!mounted || result.isEmpty) return;
    final file = result.files.first;
    Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (_) {
      if (mounted) _showMessage('로고 파일을 읽을 수 없습니다. 다시 선택해 주세요.');
      return;
    }
    if (!mounted || bytes.isEmpty) {
      _showMessage('로고 파일을 읽을 수 없습니다. 다시 선택해 주세요.');
      return;
    }
    if (bytes.length > _maxFileBytes) {
      _showMessage('로고 이미지는 10MB 이하로 선택해 주세요.');
      return;
    }
    Uint8List? transparentBytes;
    try {
      transparentBytes = _removeWhiteBackground(bytes);
    } catch (_) {
      if (mounted) _showMessage('로고 이미지를 처리하지 못했습니다. 다른 파일을 선택해 주세요.');
      return;
    }
    if (transparentBytes == null || transparentBytes.isEmpty) {
      _showMessage('로고 배경을 처리할 수 없습니다. PNG 또는 JPG 파일을 다시 선택해 주세요.');
      return;
    }
    final transparentName = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '.png');
    setState(() {
      if (front) {
        _frontLogoBytes = transparentBytes;
        _frontLogoName = transparentName;
        _frontSide = true;
        _frontLogoPosition = Offset.zero;
      } else {
        _backLogoBytes = transparentBytes;
        _backLogoName = transparentName;
        _frontSide = false;
        _backLogoPosition = Offset.zero;
      }
    });
    _showMessage('로고를 투명 PNG로 변환했습니다. 미리보기에서 드래그해 위치를 조절하세요.');
  }

  void _moveActiveLogo(Offset delta) {
    final next = Offset(
      (_activeLogoPosition.dx + delta.dx / 180).clamp(-1.0, 1.0).toDouble(),
      (_activeLogoPosition.dy + delta.dy / 260).clamp(-1.0, 1.0).toDouble(),
    );
    setState(() {
      if (_frontSide) {
        _frontLogoPosition = next;
      } else {
        _backLogoPosition = next;
      }
    });
  }

  void _resetActiveLogoPosition() {
    setState(() {
      if (_frontSide) {
        _frontLogoPosition = Offset.zero;
      } else {
        _backLogoPosition = Offset.zero;
      }
    });
  }

  void _applyHex(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    if (normalized.length != 6) return;
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) return;
    final color = Color(0xFF000000 | parsed);
    final hsv = HSVColor.fromColor(color);
    setState(() {
      _garmentColor = color;
      _hue = hsv.hue;
      _saturation = hsv.saturation;
      _brightness = hsv.value;
      _hexController.value = _hexController.value.copyWith(
        text: _hex(color),
        selection: TextSelection.collapsed(offset: _hex(color).length),
      );
    });
  }

  void _updateColorFromPicker({
    double? hue,
    double? saturation,
    double? brightness,
  }) {
    final nextHue = hue ?? _hue;
    final nextSaturation = saturation ?? _saturation;
    final nextBrightness = brightness ?? _brightness;
    final color = HSVColor.fromAHSV(
      1,
      nextHue,
      nextSaturation,
      nextBrightness,
    ).toColor();
    setState(() {
      _hue = nextHue;
      _saturation = nextSaturation;
      _brightness = nextBrightness;
      _garmentColor = color;
      _hexController.value = _hexController.value.copyWith(
        text: _hex(color),
        selection: TextSelection.collapsed(offset: _hex(color).length),
      );
    });
  }

  String _hex(Color color) {
    final value = color.toARGB32().toRadixString(16).substring(2).toUpperCase();
    return '#$value';
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _consultationMessage() {
    return [
      'NEXTR 구매자 디자인 미리보기 상담',
      '상품명: ${widget.product.name}',
      '상품번호: ${widget.product.productCode.isEmpty ? '-' : widget.product.productCode}',
      '미리보기 색상: ${_hex(_garmentColor)}',
      if (_teamTextController.text.trim().isNotEmpty)
        '팀명·문구: ${_teamTextController.text.trim()}',
      '앞면 파일: ${_frontName.isEmpty ? '미첨부' : _frontName}',
      '뒷면 파일: ${_backName.isEmpty ? '미첨부' : _backName}',
      '앞면 로고: ${_frontLogoName.isEmpty ? '미첨부' : _frontLogoName}',
      '뒷면 로고: ${_backLogoName.isEmpty ? '미첨부' : _backLogoName}',
      '앞면 로고 위치: X ${_frontLogoPosition.dx.toStringAsFixed(2)}, Y ${_frontLogoPosition.dy.toStringAsFixed(2)}',
      '뒷면 로고 위치: X ${_backLogoPosition.dx.toStringAsFixed(2)}, Y ${_backLogoPosition.dy.toStringAsFixed(2)}',
      '로고 크기: ${(_logoScale * 100).round()}%',
      '',
      '구성원별 사이즈·수량은 카카오채널 연결 후 전달하겠습니다.',
      '기본 사이즈가 없으면 키·몸무게와 줄이고 싶은 기장(cm)을 함께 전달하겠습니다.',
      '디자인 수정은 2회까지 가능하며, 디자인 수정 시작 후 취소할 수 없음을 확인했습니다.',
    ].join('\n');
  }

  Future<void> _openKakao() async {
    var opened = false;
    try {
      await Clipboard.setData(ClipboardData(text: _consultationMessage()));
      final uri = Uri.parse(_kakaoUrl);
      opened = await canLaunchUrl(uri) &&
          await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!mounted) return;
    _showMessage(
      opened
          ? '상담 내용이 복사되었습니다. 카카오채널에서 파일도 함께 보내 주세요.'
          : '카카오채널을 열 수 없어 안내 내용을 복사했습니다.',
    );
  }

  Future<void> _shareFiles() async {
    final files = <XFile>[];
    if (_frontBytes != null) {
      files.add(
        XFile.fromData(_frontBytes!, name: _frontName, mimeType: 'image/*'),
      );
    }
    if (_backBytes != null) {
      files.add(
        XFile.fromData(_backBytes!, name: _backName, mimeType: 'image/*'),
      );
    }
    if (_frontLogoBytes != null) {
      files.add(
        XFile.fromData(
          _frontLogoBytes!,
          name: _frontLogoName,
          mimeType: 'image/*',
        ),
      );
    }
    if (_backLogoBytes != null) {
      files.add(
        XFile.fromData(
          _backLogoBytes!,
          name: _backLogoName,
          mimeType: 'image/*',
        ),
      );
    }
    if (files.isEmpty) {
      _showMessage('먼저 앞면 또는 뒷면 디자인 파일을 첨부해 주세요.');
      return;
    }
    try {
      await SharePlus.instance.share(
        ShareParams(files: files, text: _consultationMessage()),
      );
    } catch (_) {
      if (mounted) _showMessage('파일을 공유하지 못했습니다. 잠시 후 다시 시도해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return wrapWithPopScope(
      context,
      Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: const Text('내 디자인 미리보기'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () => goBackOrHome(context),
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildProductHeader(),
                  const SizedBox(height: 14),
                  _buildGuideCard(),
                  const SizedBox(height: 14),
                  _buildPreviewCard(),
                  const SizedBox(height: 14),
                  _buildUploadCard(),
                  const SizedBox(height: 14),
                  _buildLogoCard(),
                  const SizedBox(height: 14),
                  _buildSettingsCard(),
                  const SizedBox(height: 14),
                  _buildNoticeCard(),
                  const SizedBox(height: 16),
                  _buildActions(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProductHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.design_services_rounded, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '구매자 디자인 스튜디오',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 3),
                Text(
                  widget.product.name,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuideCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.touch_app_rounded, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                '이렇게 사용하세요',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _guideStep(
            1,
            '앞면·뒷면 선택',
            '확인할 면을 먼저 선택하세요. 앞면과 뒷면 디자인은 각각 따로 관리됩니다.',
          ),
          _guideStep(
            2,
            '디자인 파일 첨부',
            '앞면·뒷면 파일을 각각 올리면 흰색 배경을 제거한 뒤 의류 위에 미리 표시합니다.',
          ),
          _guideStep(
            3,
            '로고 위치 조절',
            '로고를 올린 뒤 미리보기의 로고를 손가락으로 드래그하세요. 아래 크기 조절기로 확대·축소할 수 있습니다.',
          ),
          _guideStep(
            4,
            '색상 선택',
            'HEX 코드를 직접 입력하거나 색조·채도·밝기 조절기로 원하는 색상을 선택하세요.',
          ),
          _guideStep(
            5,
            '상담 연결',
            '디자인과 색상을 확인한 뒤 파일 공유 또는 카카오채널 상담 연결을 선택하세요.',
          ),
        ],
      ),
    );
  }

  Widget _guideStep(int number, String title, String description) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 12,
                  height: 1.45,
                ),
                children: [
                  TextSpan(
                    text: '$title\n',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  TextSpan(
                    text: description,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewCard() {
    final baseImage = _activeGarmentImage;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                '미리보기',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
              ),
              Text(
                _frontSide ? '앞면' : '뒷면',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 0.86,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(color: _garmentColor.withValues(alpha: 0.12)),
                  if (baseImage != null)
                    ColorFiltered(
                      colorFilter: ColorFilter.mode(
                        _garmentColor.withValues(alpha: 0.22),
                        BlendMode.color,
                      ),
                      child: NetImage(baseImage, fit: BoxFit.contain),
                    )
                  else
                    Icon(
                      Icons.checkroom_rounded,
                      size: 180,
                      color: _garmentColor.withValues(alpha: 0.55),
                    ),
                  if (_activeBytes != null)
                    Padding(
                      padding: const EdgeInsets.all(28),
                      child: Image.memory(_activeBytes!, fit: BoxFit.contain),
                    ),
                  if (_activeLogoBytes != null)
                    Align(
                      alignment: Alignment(
                        _activeLogoPosition.dx,
                        _activeLogoPosition.dy,
                      ),
                      child: GestureDetector(
                        onPanUpdate: (details) =>
                            _moveActiveLogo(details.delta),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.7),
                              width: 1.5,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Image.memory(
                            _activeLogoBytes!,
                            width: 110 * _logoScale,
                            height: 110 * _logoScale,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  if (_teamTextController.text.trim().isNotEmpty)
                    Positioned(
                      bottom: 28,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.62),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text(
                            _teamTextController.text.trim(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_activeBytes == null)
                    const Text(
                      '앞면 또는 뒷면 디자인 파일을 첨부해 주세요',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('앞면')),
              ButtonSegment(value: false, label: Text('뒷면')),
            ],
            selected: {_frontSide},
            onSelectionChanged: (selection) =>
                setState(() => _frontSide = selection.first),
          ),
          if (_activeName.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              '첨부 파일: $_activeName',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          if (_activeLogoName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              '로고: $_activeLogoName · 드래그해서 위치 조절',
              style: const TextStyle(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildUploadCard() {
    return _card(
      title: '디자인 파일 첨부',
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDesign(front: true),
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(_frontBytes == null ? '앞면 파일' : '앞면 교체'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _pickDesign(front: false),
              icon: const Icon(Icons.upload_file_rounded),
              label: Text(_backBytes == null ? '뒷면 파일' : '뒷면 교체'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogoCard() {
    return _card(
      title: '로고 배치',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickLogo(front: true),
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(_frontLogoBytes == null ? '앞면 로고' : '앞면 로고 교체'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickLogo(front: false),
                  icon: const Icon(Icons.upload_file_rounded),
                  label: Text(_backLogoBytes == null ? '뒷면 로고' : '뒷면 로고 교체'),
                ),
              ),
            ],
          ),
          if (_activeLogoBytes != null) ...[
            const SizedBox(height: 8),
            const Text(
              '미리보기의 로고를 손가락으로 드래그해 원하는 위치에 놓으세요.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            Row(
              children: [
                const SizedBox(
                  width: 42,
                  child: Text(
                    '크기',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: _logoScale,
                    min: 0.5,
                    max: 2,
                    divisions: 30,
                    activeColor: AppColors.primary,
                    onChanged: (value) => setState(() => _logoScale = value),
                  ),
                ),
                Text('${(_logoScale * 100).round()}%'),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _resetActiveLogoPosition,
                icon: const Icon(Icons.center_focus_strong_rounded, size: 17),
                label: const Text('위치 초기화'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettingsCard() {
    return _card(
      title: '색상·팀 문구 설정',
      child: Column(
        children: [
          TextField(
            controller: _hexController,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: '의류 색상 HEX 코드',
              prefixIcon: Icon(Icons.palette_rounded, color: _garmentColor),
              suffixIcon: IconButton(
                icon: const Icon(Icons.check_rounded),
                onPressed: () => _applyHex(_hexController.text),
              ),
              border: const OutlineInputBorder(),
            ),
            onSubmitted: _applyHex,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _garmentColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.border, width: 2),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  '색상 조절기로 선택하면 HEX 코드가 자동으로 바뀝니다.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _colorSlider(
            label: '색조',
            value: _hue,
            min: 0,
            max: 360,
            divisions: 360,
            onChanged: (value) => _updateColorFromPicker(hue: value),
          ),
          _colorSlider(
            label: '채도',
            value: _saturation,
            min: 0,
            max: 1,
            divisions: 100,
            onChanged: (value) => _updateColorFromPicker(saturation: value),
          ),
          _colorSlider(
            label: '밝기',
            value: _brightness,
            min: 0,
            max: 1,
            divisions: 100,
            onChanged: (value) => _updateColorFromPicker(brightness: value),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _teamTextController,
            decoration: const InputDecoration(
              labelText: '팀명·문구 (선택)',
              hintText: '예: NEXTR RUN CREW',
              prefixIcon: Icon(Icons.title_rounded),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }

  Widget _colorSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    final displayValue = label == '색조'
        ? '${value.round()}°'
        : '${(value * 100).round()}%';
    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: _garmentColor,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            displayValue,
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _buildNoticeCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.16)),
      ),
      child: const Text(
        '미리보기는 상담용 시안입니다. 실제 제작 전 상담을 통해 디자인·색상·사이즈·기장을 최종 확인합니다. PNG 파일이 가장 선명하며, 파일은 10MB 이하로 첨부해 주세요.',
        style: TextStyle(fontSize: 12, height: 1.5),
      ),
    );
  }

  Widget _buildActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _saving || _consulting ? null : _saveDesignDraft,
          icon: const Icon(Icons.save_outlined),
          label: const Text('디자인 저장'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
        const SizedBox(height: 9),
        FilledButton.icon(
          onPressed: _saving || _consulting
              ? null
              : _saveAndOpenOrderConsultation,
          icon: const Icon(Icons.shopping_bag_outlined),
          label: const Text('이 디자인으로 주문 상담 연결'),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
          ),
        ),
        const SizedBox(height: 9),
        FilledButton.icon(
          onPressed: _shareFiles,
          icon: const Icon(Icons.share_rounded),
          label: const Text('디자인 파일 공유하기'),
        ),
        const SizedBox(height: 9),
        ElevatedButton.icon(
          onPressed: _openKakao,
          icon: const Icon(Icons.chat_rounded),
          label: const Text('카카오채널 상담 연결'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(50),
          ),
        ),
      ],
    );
  }

  Widget _card({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
