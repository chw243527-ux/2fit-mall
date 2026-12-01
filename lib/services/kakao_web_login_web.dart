import 'dart:async';
import 'dart:js' as js;
import 'dart:js_util' as js_util;

import 'kakao_web_login_stub.dart';

Future<KakaoWebLoginResult?> loginWithKakaoWeb() async {
  final kakao = js_util.getProperty<Object?>(js.context, 'Kakao');
  if (kakao == null) {
    throw StateError('Kakao JavaScript SDK가 초기화되지 않았습니다.');
  }

  final completer = Completer<KakaoWebLoginResult?>();
  final auth = js_util.getProperty<Object>(kakao, 'Auth');
  final api = js_util.getProperty<Object>(kakao, 'API');

  final success = js.allowInterop((dynamic authObj) async {
    try {
      final accessToken = js_util.getProperty<String>(authObj, 'access_token');
      final profile = await _requestProfile(api, accessToken);
      if (!completer.isCompleted) completer.complete(profile);
    } catch (error, stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    }
  });
  final failure = js.allowInterop((dynamic error) {
    if (!completer.isCompleted) {
      completer.completeError(StateError('카카오 웹 로그인이 취소되었거나 실패했습니다.'));
    }
  });

  final options = js_util.jsify(<String, dynamic>{
    'scope': 'profile_nickname,profile_image,account_email',
    'success': success,
    'fail': failure,
  });
  js_util.callMethod<void>(auth, 'login', <Object?>[options]);
  return completer.future.timeout(
    const Duration(seconds: 45),
    onTimeout: () => throw TimeoutException('카카오 웹 로그인 응답이 지연되고 있습니다.'),
  );
}

Future<KakaoWebLoginResult> _requestProfile(Object api, String accessToken) {
  final completer = Completer<KakaoWebLoginResult>();
  final success = js.allowInterop((dynamic response) {
    try {
      final account = js_util.getProperty<Object?>(response, 'kakao_account');
      final profile = account == null
          ? null
          : js_util.getProperty<Object?>(account, 'profile');
      final id = js_util.getProperty<Object?>(response, 'id').toString();
      final email = account == null
          ? '$id@kakao.com'
          : (js_util.getProperty<String?>(account, 'email') ?? '$id@kakao.com');
      final name = profile == null
          ? '카카오 사용자'
          : (js_util.getProperty<String?>(profile, 'nickname') ?? '카카오 사용자');
      final photoUrl = profile == null
          ? ''
          : (js_util.getProperty<String?>(profile, 'profile_image_url') ?? '');
      completer.complete(KakaoWebLoginResult(
        accessToken: accessToken,
        kakaoId: id,
        email: email,
        name: name,
        photoUrl: photoUrl,
      ));
    } catch (error, stackTrace) {
      completer.completeError(error, stackTrace);
    }
  });
  final failure = js.allowInterop((dynamic error) {
    completer.completeError(StateError('카카오 사용자 정보를 가져오지 못했습니다.'));
  });
  final properties = js_util.jsify(<String, dynamic>{
    'property_keys': <String>[
      'kakao_account.email',
      'kakao_account.profile',
    ],
    'success': success,
    'fail': failure,
  });
  js_util.callMethod<void>(api, 'request', <Object?>[
    'v2/user/me',
    properties,
  ]);
  return completer.future;
}

Future<void> logoutKakaoWeb() async {
  final kakao = js_util.getProperty<Object?>(js.context, 'Kakao');
  if (kakao == null) return;
  final auth = js_util.getProperty<Object>(kakao, 'Auth');
  final completer = Completer<void>();
  final callback = js.allowInterop(() {
    if (!completer.isCompleted) completer.complete();
  });
  js_util.callMethod<void>(auth, 'logout', <Object?>[callback]);
  await completer.future.timeout(const Duration(seconds: 5), onTimeout: () {});
}
