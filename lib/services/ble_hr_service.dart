import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

class BleHrService {
  final _bpmController = StreamController<int>.broadcast();
  final _scanResultsController = StreamController<List<ScanResult>>.broadcast();

  Stream<int> get bpmStream => _bpmController.stream;
  Stream<List<ScanResult>> get scanResultsStream => _scanResultsController.stream;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _hrCharacteristic;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  bool _connecting = false;

  BluetoothDevice? get connectedDevice => _device;
  bool get isConnecting => _connecting;

  Future<void> startScan() async {
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
    _scanSub?.cancel();
    _scanSub = FlutterBluePlus.scanResults.listen((results) {
      _scanResultsController.add(results);
    });
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    await _scanSub?.cancel();
    _scanSub = null;
  }

  Future<void> connect(BluetoothDevice device) async {
    if (_connecting) {
      return;
    }
    _connecting = true;
    try {
      await disconnect();
      await Future.delayed(const Duration(milliseconds: 300));
      _device = device;
      await device.connect(
        timeout: const Duration(seconds: 30),
        autoConnect: true,
        mtu: null,
      );
    } finally {
      _connecting = false;
    }
    _connSub = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        _cleanupNotifications();
      }
    });
    await _waitForConnected(device);
    var services = await device.discoverServices();
    _hrCharacteristic = _findHrCharacteristic(services);
    if (_hrCharacteristic == null) {
      await Future.delayed(const Duration(milliseconds: 800));
      services = await device.discoverServices();
      _hrCharacteristic = _findHrCharacteristic(services);
    }
    if (_hrCharacteristic == null) {
      debugPrint('HR characteristic not found. Services: ${_formatServices(services)}');
      throw StateError('Heart rate characteristic not found');
    }
    await _hrCharacteristic!.setNotifyValue(true);
    _notifySub = _hrCharacteristic!.value.listen((value) {
      final bpm = _parseBpm(value);
      if (bpm != null) {
        _bpmController.add(bpm);
      }
    });
  }

  Future<void> disconnect() async {
    await _cleanupNotifications();
    final device = _device;
    if (device != null) {
      await device.disconnect();
    }
    _device = null;
  }

  Future<void> _cleanupNotifications() async {
    await _notifySub?.cancel();
    _notifySub = null;
    if (_hrCharacteristic != null) {
      try {
        await _hrCharacteristic!.setNotifyValue(false);
      } catch (_) {}
    }
    await _connSub?.cancel();
    _connSub = null;
  }

  Future<void> _waitForConnected(BluetoothDevice device) async {
    final currentState = await device.connectionState.first;
    if (currentState == BluetoothConnectionState.connected) {
      return;
    }
    await device.connectionState
        .firstWhere((state) => state == BluetoothConnectionState.connected)
        .timeout(const Duration(seconds: 10));
  }

  BluetoothCharacteristic? _findHrCharacteristic(List<BluetoothService> services) {
    for (final service in services) {
      if (_uuidMatches(service.uuid.str, full: '0000180d-0000-1000-8000-00805f9b34fb', short: '180d')) {
        for (final characteristic in service.characteristics) {
          if (_uuidMatches(
            characteristic.uuid.str,
            full: '00002a37-0000-1000-8000-00805f9b34fb',
            short: '2a37',
          )) {
            return characteristic;
          }
        }
      }
    }
    for (final service in services) {
      for (final characteristic in service.characteristics) {
        if (_uuidMatches(
          characteristic.uuid.str,
          full: '00002a37-0000-1000-8000-00805f9b34fb',
          short: '2a37',
        )) {
          return characteristic;
        }
      }
    }
    return null;
  }

  bool _uuidMatches(String raw, {required String full, required String short}) {
    final uuid = raw.toLowerCase();
    final fullLower = full.toLowerCase();
    final shortLower = short.toLowerCase();
    if (uuid == shortLower) {
      return true;
    }
    if (uuid == fullLower) {
      return true;
    }
    final noHyphen = uuid.replaceAll('-', '');
    final fullNoHyphen = fullLower.replaceAll('-', '');
    if (noHyphen == fullNoHyphen) {
      return true;
    }
    if (uuid.length == 8 && uuid.startsWith('0000') && uuid.endsWith(shortLower)) {
      return true;
    }
    return false;
  }

  String _formatServices(List<BluetoothService> services) {
    return services
        .map((service) {
          final chars = service.characteristics.map((c) => c.uuid.str).join(',');
          return '${service.uuid.str}[$chars]';
        })
        .join(' | ');
  }

  int? _parseBpm(List<int> data) {
    if (data.isEmpty) {
      return null;
    }
    final flags = data[0];
    final is16Bit = (flags & 0x01) != 0;
    if (is16Bit) {
      if (data.length < 3) {
        return null;
      }
      return data[1] | (data[2] << 8);
    }
    if (data.length < 2) {
      return null;
    }
    return data[1];
  }

  Future<void> dispose() async {
    await disconnect();
    await _scanSub?.cancel();
    _scanSub = null;
    await _bpmController.close();
    await _scanResultsController.close();
  }
}
