// ignore_for_file: deprecated_member_use
// web_utils_html.dart - 웹 플랫폼용 다운로드 유틸 (dart:html 사용)
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

/// 웹에서 파일 다운로드 트리거
/// Blob URL과 download 속성을 사용해 파일 저장을 요청한다.
///
/// iOS Safari도 data URL을 새 탭으로 열면 주소창에 `data:`가 표시된 채
/// 파일명 저장 단계로 진행되지 않으므로, iOS를 별도로 data URL로 처리하지
/// 않는다. Blob URL을 직접 클릭하면 Safari의 다운로드/공유 동작으로 연결된다.
bool downloadFileWeb(Uint8List bytes, String fileName, String mimeType) {
  try {
    final blob = html.Blob([bytes], mimeType);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', fileName)
      ..style.display = 'none';

    // DOM에 붙인 뒤 클릭해야 iOS Safari와 일부 모바일 WebView에서
    // synthetic click이 무시되지 않는다.
    html.document.body?.children.add(anchor);
    anchor.click();
    anchor.remove();

    // 클릭 직후 해제하면 Safari가 파일을 읽기 전에 URL이 사라질 수 있다.
    Future.delayed(const Duration(seconds: 10), () {
      html.Url.revokeObjectUrl(url);
    });
    return true;
  } catch (_) {
    return false;
  }
}
