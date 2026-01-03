import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/hr_source.dart';
import '../bridge/rust_bridge.dart';

class HrLogger {
  final RustBridge _rustBridge = RustBridge();
  final DartLogWriter _dartWriter = DartLogWriter();
  bool _recording = false;
  bool _rustAvailable = true;
  Timer? _timer;
  int? _latestBpm;
  HrSource? _latestSource;
  String? _logPath;

  String? get logPath => _logPath;
  bool get isRecording => _recording;

  Future<void> init() async {
    try {
      await _rustBridge.init();
    } catch (_) {
      _rustAvailable = false;
    }
  }

  void updateSample(int bpm, HrSource source) {
    _latestBpm = bpm;
    _latestSource = source;
  }

  Future<void> start() async {
    if (_recording) {
      return;
    }
    _recording = true;
    _logPath = await _dartWriter.ensureLogPath();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _writeTick());
  }

  Future<void> stop() async {
    _recording = false;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _writeTick() async {
    if (!_recording || _latestBpm == null || _latestSource == null || _logPath == null) {
      return;
    }
    final timestampMs = DateTime.now().millisecondsSinceEpoch;
    final bpm = _latestBpm!;
    final source = _latestSource!.logValue;
    if (_rustAvailable) {
      try {
        await _rustBridge.appendHrSample(
          path: _logPath!,
          unixMs: timestampMs,
          bpm: bpm,
          source: source,
        );
        return;
      } catch (_) {
        _rustAvailable = false;
      }
    }
    await _dartWriter.append(
      path: _logPath!,
      unixMs: timestampMs,
      bpm: bpm,
      source: source,
    );
  }
}

class DartLogWriter {
  Future<String> ensureLogPath() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final logsDir = Directory('${baseDir.path}/logs');
    if (!await logsDir.exists()) {
      await logsDir.create(recursive: true);
    }
    final now = DateTime.now();
    final date = _formatDate(now);
    return '${logsDir.path}/heart_rate_$date.csv';
  }

  Future<void> append({
    required String path,
    required int unixMs,
    required int bpm,
    required String source,
  }) async {
    final file = File(path);
    final exists = await file.exists();
    if (!exists) {
      await file.writeAsString('timestamp_ms,bpm,source\n', mode: FileMode.write);
    }
    final line = '$unixMs,$bpm,$source\n';
    await file.writeAsString(line, mode: FileMode.append);
  }

  String _formatDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year$month$day';
  }
}
