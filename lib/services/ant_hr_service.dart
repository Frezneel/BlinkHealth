import 'dart:async';

import 'package:flutter/services.dart';

class AntHrService {
  static const _methodChannel = MethodChannel('com.blinkhealth/ant_plus');
  static const _eventChannel = EventChannel('com.blinkhealth/ant_plus_stream');

  final _bpmController = StreamController<int>.broadcast();
  StreamSubscription<dynamic>? _eventSub;

  Stream<int> get bpmStream => _bpmController.stream;

  Future<bool> isAvailable() async {
    final available = await _methodChannel.invokeMethod<bool>('isAvailable');
    return available ?? false;
  }

  Future<void> start() async {
    await _methodChannel.invokeMethod('startListening');
    _eventSub?.cancel();
    _eventSub = _eventChannel.receiveBroadcastStream().listen((event) {
      if (event is int) {
        _bpmController.add(event);
      } else if (event is double) {
        _bpmController.add(event.round());
      }
    });
  }

  Future<void> stop() async {
    await _methodChannel.invokeMethod('stopListening');
    await _eventSub?.cancel();
    _eventSub = null;
  }

  Future<void> dispose() async {
    await stop();
    await _bpmController.close();
  }
}
