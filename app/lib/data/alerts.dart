import 'package:flutter/services.dart';

class Alerts {
  static const _channel = MethodChannel('channels/notifications');

  Future<T?> _call<T>(String name, [Object? data]) async {
    try {
      return await _channel.invokeMethod<T>(name, data);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<void> listen(void Function(String, String) onTap) async {
    Future<void> takeTap() async {
      final tap = await _call<List>('takeTap');
      if (tap != null) onTap(tap[0] as String, tap[1] as String);
    }

    _channel.setMethodCallHandler((_) => takeTap());
    await takeTap();
  }

  void detach() => _channel.setMethodCallHandler(null);

  Future<bool> enable() async => await _call<bool>('enable') ?? false;

  Future<void> show(String user, String id, String title, int count) =>
      _call<void>('show', [user, id, title, count]);

  Future<void> cancel(String user, [String? id]) =>
      _call<void>('cancel', [user, id]);
}
