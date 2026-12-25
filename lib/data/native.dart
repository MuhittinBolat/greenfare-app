import 'dart:convert';
import 'package:flutter/services.dart';

/// Yerel okuyucuyla konuşan kanal (Android: MainActivity, iPhone: NativeBridge).
class Native {
  static const _m = MethodChannel('greenfare/native');
  static const _e = EventChannel('greenfare/events');

  Stream<void> get changes => _e.receiveBroadcastStream().map((_) {});
  Future<void> setConfig(Map<String, dynamic> c) => _m.invokeMethod('setConfig', jsonEncode(c));
  Future<String> drain() async => await _m.invokeMethod<String>('drain') ?? '';
  Future<void> ack() => _m.invokeMethod('ack');
  Future<Map<String, dynamic>?> shift() async {
    final s = await _m.invokeMethod<String>('shift');
    return s == null ? null : jsonDecode(s);
  }
  Future<bool> startShift() async => await _m.invokeMethod<bool>('startShift') ?? false;
  Future<void> stopShift() => _m.invokeMethod('stopShift');
  Future<Map<String, dynamic>> health() async => Map<String, dynamic>.from(await _m.invokeMethod<Map>('health') ?? {});
  Future<void> open(String what) => _m.invokeMethod('open', what);
  Future<void> request(String what) => _m.invokeMethod('request', what);
  Future<bool> practice(List<String> lines) async => await _m.invokeMethod<bool>('practice', lines) ?? false;
  Future<void> resetHud() => _m.invokeMethod('resetHud');
  Future<void> deleteShots() => _m.invokeMethod('deleteShots');

  /// Yalnız iPhone
  Future<bool> pickBroadcast() async => await _m.invokeMethod<bool>('pickBroadcast') ?? false;
  Future<void> openHud() => _m.invokeMethod('openHud');
}
