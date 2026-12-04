// This file is only selected for web builds that provide the JS interop APIs.
// ignore_for_file: sdk_version_since

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

void sendGtagEvent(String eventName, Map<String, dynamic> params) {
  final gtag = globalContext['gtag'];
  if (gtag is! JSFunction) return;

  final jsParams = (globalContext['Object']! as JSFunction)
      .callAsConstructor<JSObject>();
  for (final entry in params.entries) {
    jsParams[entry.key] = _toJs(entry.value);
  }
  gtag.callAsFunction('event'.toJS, eventName.toJS, jsParams);
}

JSAny? _toJs(Object? value) {
  if (value == null) return null;
  if (value is String) return value.toJS;
  if (value is num) return value.toJS;
  if (value is bool) return value.toJS;
  if (value is List) {
    final array = JSArray<JSAny?>();
    for (final item in value) {
      array.add(_toJs(item));
    }
    return array;
  }
  if (value is Map) {
    final object = (globalContext['Object']! as JSFunction)
        .callAsConstructor<JSObject>();
    for (final entry in value.entries) {
      object[entry.key.toString()] = _toJs(entry.value);
    }
    return object;
  }
  return value.toString().toJS;
}
