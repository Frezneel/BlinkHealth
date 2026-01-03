import 'dart:io';

import 'package:path_provider/path_provider.dart';

class DailyAverage {
  DailyAverage({
    required this.dateKey,
    required this.averageBpm,
    required this.sampleCount,
  });

  final String dateKey;
  final double averageBpm;
  final int sampleCount;
}

class HrStatsService {
  Future<List<DailyAverage>> loadDailyAverages() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final logsDir = Directory('${baseDir.path}/logs');
    if (!await logsDir.exists()) {
      return [];
    }
    final files = logsDir
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.csv'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));

    final results = <DailyAverage>[];
    for (final file in files) {
      final averages = await _averageFromFile(file);
      if (averages != null) {
        results.add(averages);
      }
    }
    return results;
  }

  Future<DailyAverage?> _averageFromFile(File file) async {
    final content = await file.readAsLines();
    if (content.isEmpty) {
      return null;
    }
    var sum = 0;
    var count = 0;
    for (final line in content.skip(1)) {
      final parts = line.split(',');
      if (parts.length < 2) {
        continue;
      }
      final bpm = int.tryParse(parts[1]);
      if (bpm == null || bpm <= 0) {
        continue;
      }
      sum += bpm;
      count += 1;
    }
    if (count == 0) {
      return null;
    }
    final dateKey = _dateKeyFromPath(file.path) ?? file.path.split(Platform.pathSeparator).last;
    return DailyAverage(
      dateKey: dateKey,
      averageBpm: sum / count,
      sampleCount: count,
    );
  }

  String? _dateKeyFromPath(String path) {
    final name = path.split(Platform.pathSeparator).last;
    final match = RegExp(r'heart_rate_(\d{8})').firstMatch(name);
    if (match == null) {
      return null;
    }
    final raw = match.group(1);
    if (raw == null || raw.length != 8) {
      return null;
    }
    return '${raw.substring(0, 4)}-${raw.substring(4, 6)}-${raw.substring(6, 8)}';
  }
}
