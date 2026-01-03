import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import 'api.dart' as api;
import 'frb_generated.dart';

class RustBridge {
  Future<void> init() async {
    await RustLib.init();
  }

  Future<void> appendHrSample({
    required String path,
    required int unixMs,
    required int bpm,
    required String source,
  }) async {
    await api.appendHrSample(
      path: path,
      unixMs: unixMs,
      bpm: bpm,
      source: source,
    );
  }
}
