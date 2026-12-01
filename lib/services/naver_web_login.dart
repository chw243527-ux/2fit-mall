// 웹 빌드용 — 서버 Authorization Code OAuth 팝업 연동
import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

String _readString(JSObject object, String property) {
  final value = object[property];
  return value is JSString ? value.toDart : '';
}

/// 서버 교환용 {code, state, redirectUri}를 반환합니다.
Future<Map<String, String>?> callNaverOAuth() async {
  try {
    final loginFunction = globalContext['naverOAuthLogin'];
    if (loginFunction is! JSFunction) return null;
    final result = loginFunction.callAsFunction();
    if (result is! JSPromise<JSAny?>) return null;
    final value = await result.toDart;
    if (value is! JSObject) return null;
    return {
      'code': _readString(value, 'code'),
      'state': _readString(value, 'state'),
      'redirectUri': _readString(value, 'redirectUri'),
      'error': _readString(value, 'error'),
    };
  } on Object {
    return null;
  }
}
