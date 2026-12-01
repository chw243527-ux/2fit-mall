import 'dart:js_interop';
import 'dart:js_interop_unsafe';

JSObject? _objectProperty(JSObject object, String property) {
  final value = object[property];
  return value is JSObject ? value : null;
}

String? _stringProperty(JSObject object, String property) {
  final value = object[property];
  return value is JSString ? value.toDart : null;
}

Future<JSAny?> _awaitPromise(JSAny? value) async {
  return value is JSPromise<JSAny?> ? value.toDart : value;
}

// FCM getToken() 호출 전에 현재 origin의 Service Worker가 활성화될 때까지 대기합니다.
Future<void> ensureServiceWorkerReady() async {
  try {
    final navigator = _objectProperty(globalContext, 'navigator');
    final serviceWorker = navigator == null
        ? null
        : _objectProperty(navigator, 'serviceWorker');
    final ready = serviceWorker == null ? null : serviceWorker['ready'];
    await _awaitPromise(ready);
  } catch (_) {
    // Service Worker가 없는 환경에서는 getToken()이 구체적인 오류를 반환하도록 둡니다.
  }
}

// 브라우저 알림 표시
Future<void> showBrowserNotification(String title, [String body = '']) async {
  try {
    final notification = _objectProperty(globalContext, 'Notification');
    if (notification == null ||
        _stringProperty(notification, 'permission') != 'granted') {
      return;
    }
    final options = _newObject();
    if (body.isNotEmpty) options['body'] = body.toJS;
    options['icon'] = '/icons/Icon-192.png'.toJS;
    options['badge'] = '/icons/Icon-192.png'.toJS;
    options['requireInteraction'] = false.toJS;
    options['silent'] = false.toJS;

    final navigator = _objectProperty(globalContext, 'navigator');
    final serviceWorker = navigator == null
        ? null
        : _objectProperty(navigator, 'serviceWorker');
    final ready = serviceWorker == null ? null : serviceWorker['ready'];
    final registrationValue = await _awaitPromise(ready);
    if (registrationValue is! JSObject) return;
    await _awaitPromise(
      registrationValue.callMethodVarArgs<JSAny?>('showNotification'.toJS, [
        title.toJS,
        options,
      ]),
    );
  } catch (_) {
    // Service Worker 표시가 실패한 브라우저에서는 페이지 알림으로 대체합니다.
    try {
      final notificationValue = globalContext['Notification'];
      if (notificationValue is! JSFunction) return;
      final options = _newObject();
      if (body.isNotEmpty) options['body'] = body.toJS;
      options['icon'] = '/icons/Icon-192.png'.toJS;
      notificationValue.callAsConstructor(title.toJS, options);
    } catch (_) {
      // 알림 API를 지원하지 않는 환경에서는 조용히 종료합니다.
    }
  }
}

// 브라우저 알림 권한 요청
Future<String> requestNotificationPermission() async {
  try {
    final notification = _objectProperty(globalContext, 'Notification');
    if (notification == null) return 'not_supported';
    final result = notification.callMethodVarArgs<JSAny?>(
      'requestPermission'.toJS,
    );
    final value = await _awaitPromise(result);
    return value is JSString ? value.toDart : 'denied';
  } catch (_) {
    return 'denied';
  }
}

// 현재 알림 권한 상태 확인
String? getNotificationPermission() {
  try {
    final notification = _objectProperty(globalContext, 'Notification');
    return notification == null
        ? 'not_supported'
        : _stringProperty(notification, 'permission');
  } catch (_) {
    return null;
  }
}

JSObject _newObject() =>
    (globalContext['Object']! as JSFunction).callAsConstructor();
