import '../utils/theme.dart';

// address_search_widget.dart
// 주소 검색 위젯
// - 웹: HtmlElementView로 kakao_postcode.html iframe 직접 임베드 → postMessage 수신
// - 모바일: WebView 임베드 방식
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

// 웹 전용 구현 (조건부 import)
import 'address_search_web_stub.dart'
    if (dart.library.html) 'address_search_web_impl.dart'
    as addr_web;

// 모바일 전용
import 'package:webview_flutter/webview_flutter.dart';

import '../utils/app_localizations.dart';

// ── 결과 모델 ──
class AddressResult {
  final String zonecode;
  final String address;
  final String roadAddress;
  final String jibunAddress;

  const AddressResult({
    required this.zonecode,
    required this.address,
    required this.roadAddress,
    required this.jibunAddress,
  });
}

/// 주소 검색을 화면 중앙 Dialog로 표시합니다.
Future<AddressResult?> showAddressSearch(BuildContext context) {
  return showDialog<AddressResult>(
    context: context,
    barrierDismissible: true,
    builder: (_) => const _AddressSearchDialog(),
  );
}

// ── 중앙 Dialog 컨테이너 ──
class _AddressSearchDialog extends StatelessWidget {
  const _AddressSearchDialog();

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: SizedBox(
        height: h * 0.82,
        child: Column(
          children: [
            // 핸들바
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            // 헤더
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
                      context.loc.t('주소 검색', '주소 검색'),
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
            // 안내 텍스트
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppColors.accentLight,
              child: Text(
                context.loc.t(
                  '도로명·지번·건물명으로 검색 후 선택하면 자동 입력됩니다',
                  '도로명·지번·건물명으로 검색 후 선택하면 자동 입력됩니다.',
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            // 바디 (웹 or 모바일)
            Expanded(
              child: kIsWeb
                  ? _AddressWebBody(onResult: (r) => Navigator.pop(context, r))
                  : _AddressMobileBody(
                      onResult: (r) => Navigator.pop(context, r),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════
// 웹 전용: HtmlElementView iframe 직접 임베드
// ══════════════════════════════════════════════════════════
class _AddressWebBody extends StatefulWidget {
  final ValueChanged<AddressResult> onResult;
  const _AddressWebBody({required this.onResult});

  @override
  State<_AddressWebBody> createState() => _AddressWebBodyState();
}

class _AddressWebBodyState extends State<_AddressWebBody> {
  @override
  Widget build(BuildContext context) {
    return addr_web.KakaoIframeWidget(
      onResult: (data) {
        final result = AddressResult(
          zonecode: data['zonecode']?.toString() ?? '',
          address: data['address']?.toString() ?? '',
          roadAddress: data['roadAddress']?.toString() ?? '',
          jibunAddress: data['jibunAddress']?.toString() ?? '',
        );
        widget.onResult(result);
      },
    );
  }
}

// ══════════════════════════════════════════════════════════
// 모바일 전용: WebView 임베드
// ══════════════════════════════════════════════════════════
class _AddressMobileBody extends StatefulWidget {
  final ValueChanged<AddressResult> onResult;
  const _AddressMobileBody({required this.onResult});

  @override
  State<_AddressMobileBody> createState() => _AddressMobileBodyState();
}

class _AddressMobileBodyState extends State<_AddressMobileBody> {
  late final WebViewController _ctrl;
  bool _loading = true;
  bool _resultSent = false;

  static const _html = r'''<!DOCTYPE html>
<html><head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<style>html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;}#wrap{width:100%;height:100%;}</style>
</head><body>
<div id="wrap"></div>
<script src="https://t1.kakaocdn.net/mapjsapi/bundle/postcode/prod/postcode.v2.js"></script>
<script>
(function(){
  function sendAddress(d){
    var addr=d.userSelectedType==='R'
      ? (d.roadAddress||d.address||d.jibunAddress)
      : (d.jibunAddress||d.address||d.roadAddress);
    var payload=JSON.stringify({
      zonecode:String(d.zonecode||''),address:addr||'',
      roadAddress:d.roadAddress||'',jibunAddress:d.jibunAddress||''
    });
    // 일부 Android WebView에서는 선택 직후 브리지 객체가 늦게 주입될 수 있어 재전송합니다.
    var attempts=0;
    function post(){
      attempts++;
      try {
        if (window.AddrBridge && AddrBridge.postMessage) {
          AddrBridge.postMessage(payload);
          return;
        }
      } catch(e) {}
      if (attempts < 12) window.setTimeout(post, 150);
    }
    window.setTimeout(post, 100);
  }
  function init(){
    if(typeof daum==='undefined'||typeof daum.Postcode==='undefined'){
      setTimeout(init,250);
      return;
    }
    new daum.Postcode({
      oncomplete:sendAddress,
      width:'100%',height:'100%',animation:false,
      autoClose:true
    }).embed(document.getElementById('wrap'));
  }
  if(document.readyState==='loading'){
    document.addEventListener('DOMContentLoaded',init);
  }else{
    init();
  }
})();
</script></body></html>''';

  @override
  void initState() {
    super.initState();
    _ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..addJavaScriptChannel(
        'AddrBridge',
        onMessageReceived: (msg) {
          try {
            final data = jsonDecode(msg.message) as Map<String, dynamic>;
            final road = data['roadAddress']?.toString().trim() ?? '';
            final jibun = data['jibunAddress']?.toString().trim() ?? '';
            final address =
                (data['address']?.toString().trim().isNotEmpty == true)
                ? data['address'].toString().trim()
                : (road.isNotEmpty ? road : jibun);
            final result = AddressResult(
              zonecode: data['zonecode']?.toString().trim() ?? '',
              address: address,
              roadAddress: road,
              jibunAddress: jibun,
            );
            if (_resultSent || result.address.isEmpty) return;
            _resultSent = true;
            widget.onResult(result);
          } catch (_) {}
        },
      )
      ..loadHtmlString(_html, baseUrl: 'https://nextr.co.kr/');
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        WebViewWidget(controller: _ctrl),
        if (_loading)
          const Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
      ],
    );
  }
}
