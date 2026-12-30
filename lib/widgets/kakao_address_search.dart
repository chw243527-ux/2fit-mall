import '../utils/theme.dart';

// kakao_address_search.dart
// 카카오 우편번호 서비스
// - 웹(kIsWeb): JS interop + 팝업 방식
// - 모바일: WebView 방식
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../providers/providers.dart';

// 모바일에서만 사용
import 'package:webview_flutter/webview_flutter.dart';

// 웹 전용 구현은 별도 파일로 분리 (조건부 import)
import 'kakao_address_web_stub.dart'
    if (dart.library.html) 'kakao_address_web_impl.dart'
    as web_impl;
import '../utils/app_localizations.dart';

class KakaoAddressResult {
  final String zonecode;
  final String address;
  final String roadAddress;
  final String jibunAddress;
  const KakaoAddressResult({
    required this.zonecode,
    required this.address,
    required this.roadAddress,
    required this.jibunAddress,
  });
}

Future<KakaoAddressResult?> showKakaoAddressSearch(BuildContext context) {
  return showDialog<KakaoAddressResult>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _KakaoAddressDialog(),
  );
}

class _KakaoAddressDialog extends StatelessWidget {
  const _KakaoAddressDialog();
  @override
  Widget build(BuildContext context) {
    final loc = context.watch<LanguageProvider>().loc;
    final h = MediaQuery.of(context).size.height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        height: h * 0.82,
        child: Column(
          children: [
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.location_on_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loc.kakaoAddressSearch,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 22),
                    onPressed: () => Navigator.pop(context),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.border),
            const Expanded(
              child: kIsWeb ? _KakaoWebViewWeb() : _KakaoWebView(),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// 모바일 전용: WebViewController
// ─────────────────────────────────────────────
class _KakaoWebView extends StatefulWidget {
  const _KakaoWebView();
  @override
  State<_KakaoWebView> createState() => _KakaoWebViewState();
}

class _KakaoWebViewState extends State<_KakaoWebView> {
  late final WebViewController _ctrl;
  bool _isLoading = true;
  String? _errMsg;

  static const String _pageHtml = r'''
<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<style>
  html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#fff;}
  #layer{width:100%;height:100%;}
</style>
</head>
<body>
<div id="layer"></div>
<script src="https://t1.kakaocdn.net/mapjsapi/bundle/postcode/prod/postcode.v2.js"></script>
<script>
function ready(){
  new daum.Postcode({
    width:'100%',
    height:'100%',
    animation:false,
    oncomplete:function(d){
      var addr = d.userSelectedType==='R' ? d.roadAddress : d.jibunAddress;
      var payload = JSON.stringify({
        zonecode: d.zonecode,
        address: addr,
        roadAddress: d.roadAddress,
        jibunAddress: d.jibunAddress
      });
      try{ AddrBridge.postMessage(payload); }catch(e){}
    }
  }).embed(document.getElementById('layer'));
}
if(document.readyState==='loading'){
  document.addEventListener('DOMContentLoaded',ready);
}else{ ready(); }
</script>
</body>
</html>
''';

  @override
  void initState() {
    super.initState();
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => setState(() {
            _isLoading = true;
            _errMsg = null;
          }),
          onPageFinished: (_) => setState(() => _isLoading = false),
          onWebResourceError: (err) => setState(() {
            _isLoading = false;
            _errMsg = context.loc.t(
              '주소_검색_로딩_실패',
              '주소 검색 로딩 실패\n인터넷 연결을 확인해주세요.',
            );
            if (kDebugMode) debugPrint('WebView error: ${err.description}');
          }),
        ),
      )
      ..addJavaScriptChannel(
        'AddrBridge',
        onMessageReceived: (msg) {
          try {
            final data = jsonDecode(msg.message) as Map<String, dynamic>;
            final result = KakaoAddressResult(
              zonecode: data['zonecode'] as String? ?? '',
              address: data['address'] as String? ?? '',
              roadAddress: data['roadAddress'] as String? ?? '',
              jibunAddress: data['jibunAddress'] as String? ?? '',
            );
            if (mounted &&
                result.zonecode.isNotEmpty &&
                result.address.isNotEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) Navigator.pop(context, result);
              });
            }
          } catch (e) {
            if (kDebugMode) debugPrint('address_parse_failed');
          }
        },
      )
      ..loadHtmlString(_pageHtml);
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.watch<LanguageProvider>().loc;
    if (_errMsg != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.wifi_off_rounded,
              size: 48,
              color: AppColors.textHint,
            ),
            const SizedBox(height: 12),
            Text(
              _errMsg!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                setState(() {
                  _isLoading = true;
                  _errMsg = null;
                });
                _ctrl.loadHtmlString(_pageHtml);
              },
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(loc.kakaoAddressRetry),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
              ),
            ),
          ],
        ),
      );
    }
    return Stack(
      children: [
        WebViewWidget(controller: _ctrl),
        if (_isLoading)
          Container(
            color: Colors.white,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(
                    color: AppColors.primary,
                    strokeWidth: 3,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    loc.kakaoAddressLoading,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// 웹 전용: iframe 방식 카카오 주소 검색
// ─────────────────────────────────────────────
class _KakaoWebViewWeb extends StatefulWidget {
  const _KakaoWebViewWeb();
  @override
  State<_KakaoWebViewWeb> createState() => _KakaoWebViewWebState();
}

class _KakaoWebViewWebState extends State<_KakaoWebViewWeb> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    web_impl.registerKakaoIframeListener((data) {
      if (_done || !mounted) return;
      _done = true;
      final result = KakaoAddressResult(
        zonecode: data['zonecode'] as String? ?? '',
        address: data['address'] as String? ?? '',
        roadAddress: data['roadAddress'] as String? ?? '',
        jibunAddress: data['jibunAddress'] as String? ?? '',
      );
      // BottomSheet를 닫으면서 결과를 반환
      // Navigator.of(context) 는 BottomSheet 자체의 route를 pop함
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.of(context).pop(result);
        }
      });
    });
  }

  @override
  void dispose() {
    // 위젯 소멸 시 리스너 정리
    web_impl.cancelKakaoIframeListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return web_impl.buildKakaoIframeView();
  }
}
