import 'package:file_picker/file_picker.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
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
  static const _kakaoUrl = 'https://pf.kakao.com/_MQxjXX/chat';

  Uint8List? _frontBytes;
  Uint8List? _backBytes;
  String _frontName = '';
  String _backName = '';
  bool _frontSide = true;
  Color _garmentColor = const Color(0xFF17324D);
  late final TextEditingController _hexController;
  late final TextEditingController _teamTextController;

  Uint8List? get _activeBytes => _frontSide ? _frontBytes : _backBytes;
  String get _activeName => _frontSide ? _frontName : _backName;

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
    if (width == 0 || height == 0) return null;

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

    return Uint8List.fromList(img.encodePng(image, level: 6));
  }

  @override
  void initState() {
    super.initState();
    _hexController = TextEditingController(text: '#17324D');
    _teamTextController = TextEditingController();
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
    final file = result.single;
    final bytes = await file.readAsBytes();
    if (!mounted || bytes.isEmpty) {
      _showMessage('파일을 읽을 수 없습니다. 이미지 파일을 다시 선택해 주세요.');
      return;
    }
    if (bytes.length > _maxFileBytes) {
      _showMessage('이미지는 10MB 이하로 선택해 주세요.');
      return;
    }
    final transparentBytes = _removeWhiteBackground(bytes);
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

  void _applyHex(String value) {
    final normalized = value.trim().replaceFirst('#', '');
    if (normalized.length != 6) return;
    final parsed = int.tryParse(normalized, radix: 16);
    if (parsed == null) return;
    setState(() => _garmentColor = Color(0xFF000000 | parsed));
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
      '',
      '구성원별 사이즈·수량은 카카오채널 연결 후 전달하겠습니다.',
      '기본 사이즈가 없으면 키·몸무게와 줄이고 싶은 기장(cm)을 함께 전달하겠습니다.',
      '디자인 수정은 2회까지 가능하며, 디자인 수정 시작 후 취소할 수 없음을 확인했습니다.',
    ].join('\n');
  }

  Future<void> _openKakao() async {
    await Clipboard.setData(ClipboardData(text: _consultationMessage()));
    final uri = Uri.parse(_kakaoUrl);
    final opened =
        await canLaunchUrl(uri) &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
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
    if (files.isEmpty) {
      _showMessage('먼저 앞면 또는 뒷면 디자인 파일을 첨부해 주세요.');
      return;
    }
    await SharePlus.instance.share(
      ShareParams(files: files, text: _consultationMessage()),
    );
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
                  _buildPreviewCard(),
                  const SizedBox(height: 14),
                  _buildUploadCard(),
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
