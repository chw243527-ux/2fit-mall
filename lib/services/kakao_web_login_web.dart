import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'kakao_web_login_stub.dart';

JSObject _asObject(JSAny value, String name) =>
    value is JSObject ? value : (throw StateError('$name 객체가 올바르지 않습니다.'));

String _stringProperty(
  JSObject object,
  String property, [
  String fallback = '',
]) {
  final value = object[property];
  return value is JSString ? value.toDart : fallback;
}

Future<KakaoWebLoginResult?> loginWithKakaoWeb() async {
  final kakaoValue = globalContext['Kakao'];
  if (kakaoValue == null) {
    throw StateError('Kakao JavaScript SDK가 초기화되지 않았습니다.');
  }
  final kakao = _asObject(kakaoValue, 'Kakao');
  final auth = _asObject(kakao['Auth']!, 'Kakao.Auth');
  final api = _asObject(kakao['API']!, 'Kakao.API');
  final completer = Completer<KakaoWebLoginResult?>();

  // iPhone Safari에서는 SDK 팝업보다 authorize 리디렉션이 안정적이다.
  // 인가 코드는 callback HTML을 거쳐 Firebase Functions에서 교환한다.
  final redirectLogin = globalContext['nextrKakaoRedirectLogin'];
  if (redirectLogin is JSFunction) {
    final success = (JSAny? result) {
      _completeRedirectResult(result, completer);
    }.toJS;
    final failure = (JSAny? error) {
      if (!completer.isCompleted) {
        final message = error is JSObject
            ? _stringProperty(error, 'message', '카카오 웹 로그인이 취소되었습니다.')
            : '카카오 웹 로그인이 취소되었습니다.';
        completer.completeError(StateError(message));
      }
    }.toJS;
    // JSFunction.callAsFunction의 첫 번째 인자는 JavaScript의 thisArg다.
    // null을 명시하지 않으면 success가 this로 소비되어 onFailure가 전달되지 않는다.
    redirectLogin.callAsFunction(null, success, failure);
    return completer.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () => throw TimeoutException('카카오 웹 로그인 응답이 지연되고 있습니다.'),
    );
  }

  final success = (JSAny? authValue) {
    _handleLoginSuccess(authValue, api, completer);
  }.toJS;
  final failure = (JSAny? error) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('카카오 웹 로그인이 취소되었거나 실패했습니다.'));
    }
  }.toJS;

  final options = _newObject();
  options['scope'] = 'profile_nickname,profile_image,account_email'.toJS;
  options['success'] = success;
  options['fail'] = failure;
  auth.callMethodVarArgs<JSAny?>('login'.toJS, [options]);

  return completer.future.timeout(
    const Duration(seconds: 45),
    onTimeout: () => throw TimeoutException('카카오 웹 로그인 응답이 지연되고 있습니다.'),
  );
}

void _completeRedirectResult(
  JSAny? result,
  Completer<KakaoWebLoginResult?> completer,
) {
  try {
    final value = _asObject(result!, '카카오 서버 로그인 응답');
    final accessToken = _stringProperty(value, 'accessToken');
    final kakaoId = _stringProperty(value, 'kakaoId', 'unknown');
    if (accessToken.isEmpty) {
      throw StateError('카카오 access token이 응답되지 않았습니다.');
    }
    completer.complete(
      KakaoWebLoginResult(
        accessToken: accessToken,
        kakaoId: kakaoId,
        email: _stringProperty(value, 'email', '$kakaoId@kakao.com'),
        name: _stringProperty(value, 'name', '카카오 사용자'),
        photoUrl: _stringProperty(value, 'photoUrl'),
      ),
    );
  } catch (error, stackTrace) {
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }
}

Future<void> _handleLoginSuccess(
  JSAny? authValue,
  JSObject api,
  Completer<KakaoWebLoginResult?> completer,
) async {
  try {
    final authObject = _asObject(authValue!, '카카오 인증 응답');
    final accessToken = _stringProperty(authObject, 'access_token');
    final profile = await _requestProfile(api, accessToken);
    if (!completer.isCompleted) completer.complete(profile);
  } catch (error, stackTrace) {
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }
}

Future<KakaoWebLoginResult> _requestProfile(JSObject api, String accessToken) {
  final completer = Completer<KakaoWebLoginResult>();
  final success = (JSAny? responseValue) {
    try {
      final response = _asObject(responseValue!, '카카오 사용자 정보');
      final accountValue = response['kakao_account'];
      final account = accountValue is JSObject ? accountValue : null;
      final profileValue = account?['profile'];
      final profile = profileValue is JSObject ? profileValue : null;
      final id = _stringProperty(response, 'id', 'unknown');
      final email = account == null
          ? '$id@kakao.com'
          : _stringProperty(account, 'email', '$id@kakao.com');
      final name = profile == null
          ? '카카오 사용자'
          : _stringProperty(profile, 'nickname', '카카오 사용자');
      final photoUrl = profile == null
          ? ''
          : _stringProperty(profile, 'profile_image_url');
      completer.complete(
        KakaoWebLoginResult(
          accessToken: accessToken,
          kakaoId: id,
          email: email,
          name: name,
          photoUrl: photoUrl,
        ),
      );
    } catch (error, stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    }
  }.toJS;
  final failure = (JSAny? error) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('카카오 사용자 정보를 가져오지 못했습니다.'));
    }
  }.toJS;

  final properties = _newObject();
  properties['property_keys'] = <JSAny?>[
    'kakao_account.email'.toJS,
    'kakao_account.profile'.toJS,
  ].toJS;
  properties['success'] = success;
  properties['fail'] = failure;
  api.callMethodVarArgs<JSAny?>('request'.toJS, [
    'v2/user/me'.toJS,
    properties,
  ]);
  return completer.future;
}

Future<void> logoutKakaoWeb() async {
  final kakaoValue = globalContext['Kakao'];
  if (kakaoValue == null) return;
  final kakao = _asObject(kakaoValue, 'Kakao');
  final auth = _asObject(kakao['Auth']!, 'Kakao.Auth');
  final completer = Completer<void>();
  final callback = () {
    if (!completer.isCompleted) completer.complete();
  }.toJS;
  auth.callMethodVarArgs<JSAny?>('logout'.toJS, [callback]);
  await completer.future.timeout(const Duration(seconds: 5), onTimeout: () {});
}

bool hasPendingKakaoRedirect() {
  final storageValue = globalContext['sessionStorage'];
  if (storageValue is! JSObject) return false;
  final storage = storageValue;
  final result = storage.callMethodVarArgs<JSAny?>('getItem'.toJS, [
    'nextr_kakao_redirect_result'.toJS,
  ]);
  final error = storage.callMethodVarArgs<JSAny?>('getItem'.toJS, [
    'nextr_kakao_redirect_error'.toJS,
  ]);
  return (result is JSString && result.toDart.isNotEmpty) ||
      (error is JSString && error.toDart.isNotEmpty);
}

JSObject _newObject() =>
    (globalContext['Object']! as JSFunction).callAsConstructor();
