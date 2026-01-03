import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/hr_source.dart';
import 'services/ant_hr_service.dart';
import 'services/ble_hr_service.dart';
import 'services/hr_logger.dart';
import 'services/hr_stats.dart';

void main() {
  runApp(const BlinkHealthApp());
}

class BlinkHealthApp extends StatelessWidget {
  const BlinkHealthApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0F766E);
    final lightScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      background: const Color(0xFFF4F2EE),
      surface: const Color(0xFFFFFFFF),
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
      background: const Color(0xFF121212),
      surface: const Color(0xFF1C1C1C),
    );
    return MaterialApp(
      title: 'BlinkHealth HR Monitor',
      themeMode: ThemeMode.system,
      theme: ThemeData(
        colorScheme: lightScheme,
        textTheme: GoogleFonts.spaceGroteskTextTheme(),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          backgroundColor: Colors.transparent,
        ),
      ),
      darkTheme: ThemeData(
        colorScheme: darkScheme,
        textTheme: GoogleFonts.spaceGroteskTextTheme(ThemeData(brightness: Brightness.dark).textTheme),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          elevation: 0,
          backgroundColor: Colors.transparent,
        ),
      ),
      home: const HrMonitorScreen(),
    );
  }
}

class HrMonitorScreen extends StatefulWidget {
  const HrMonitorScreen({super.key});

  @override
  State<HrMonitorScreen> createState() => _HrMonitorScreenState();
}

class _HrMonitorScreenState extends State<HrMonitorScreen> {
  final BleHrService _bleService = BleHrService();
  final AntHrService _antService = AntHrService();
  final HrLogger _logger = HrLogger();
  final MethodChannel _widgetChannel = const MethodChannel('com.blinkhealth/widget');
  static const _prefLastBleId = 'last_ble_id';
  static const _prefLastBleName = 'last_ble_name';

  StreamSubscription<List<ScanResult>>? _scanSub;
  List<ScanResult> _scanResults = [];
  HrSource _source = HrSource.ble;
  int? _currentBpm;
  String? _connectedDevice;
  bool _scanning = false;
  bool _connecting = false;
  bool _antAvailable = false;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  Future<void> _setup() async {
    await _requestPermissions();
    await _logger.init();
    await _logger.start();
    _scanSub = _bleService.scanResultsStream.listen((results) {
      setState(() {
        _scanResults = results;
      });
    });
    _bleService.bpmStream.listen((bpm) => _handleBpm(bpm, HrSource.ble));
    _antService.bpmStream.listen((bpm) => _handleBpm(bpm, HrSource.antPlus));
    _antAvailable = await _antService.isAvailable();
    await _tryAutoReconnect();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
  }

  void _handleBpm(int bpm, HrSource source) {
    if (_source != source) {
      return;
    }
    setState(() {
      _currentBpm = bpm;
    });
    _logger.updateSample(bpm, source);
    _updateWidgetBpm(bpm);
  }

  Future<void> _startBleScan() async {
    setState(() {
      _scanning = true;
      _scanResults = [];
    });
    await _bleService.startScan();
    await Future.delayed(const Duration(seconds: 11));
    if (mounted) {
      setState(() {
        _scanning = false;
      });
    }
  }

  Future<void> _connectBle(ScanResult result) async {
    try {
      await _bleService.stopScan();
      if (mounted) {
        setState(() {
          _connecting = true;
        });
      }
      await _bleService.connect(result.device);
      setState(() {
        _connectedDevice = result.device.platformName.isNotEmpty
            ? result.device.platformName
            : result.device.remoteId.str;
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefLastBleId, result.device.remoteId.str);
      await prefs.setString(_prefLastBleName, _connectedDevice ?? result.device.remoteId.str);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('BLE connect failed: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  Future<void> _startAnt() async {
    try {
      await _antService.start();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ANT+ start failed: $error')),
        );
      }
    }
  }

  Future<void> _stopAnt() async {
    await _antService.stop();
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _bleService.dispose();
    _antService.dispose();
    _logger.stop();
    super.dispose();
  }

  Future<void> _disconnectBle() async {
    await _bleService.disconnect();
    if (mounted) {
      setState(() {
        _connectedDevice = null;
        _currentBpm = null;
      });
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefLastBleId);
    await prefs.remove(_prefLastBleName);
    await _updateWidgetBpm(0);
  }

  Future<void> _tryAutoReconnect() async {
    if (_source != HrSource.ble || _connecting) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final lastId = prefs.getString(_prefLastBleId);
    final lastName = prefs.getString(_prefLastBleName);
    if (lastId == null || lastId.isEmpty) {
      return;
    }
    try {
      setState(() {
        _connecting = true;
        if (lastName != null && lastName.isNotEmpty) {
          _connectedDevice = lastName;
        }
      });
      final device = BluetoothDevice(remoteId: DeviceIdentifier(lastId));
      await _bleService.connect(device);
      setState(() {
        _connectedDevice = device.remoteId.str;
      });
    } catch (_) {
      await _bleService.disconnect();
    } finally {
      if (mounted) {
        setState(() {
          _connecting = false;
        });
      }
    }
  }

  Future<void> _updateWidgetBpm(int bpm) async {
    try {
      await _widgetChannel.invokeMethod('updateBpm', {'bpm': bpm});
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final logPath = _logger.logPath;
    return Scaffold(
      appBar: AppBar(
        title: const Text('BlinkHealth HR Monitor'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) async {
              switch (value) {
                case 'disconnect_ble':
                  await _disconnectBle();
                  break;
                case 'stop_ant':
                  await _stopAnt();
                  break;
                case 'daily_avg':
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const DailyAverageScreen(),
                    ),
                  );
                  break;
              }
            },
            itemBuilder: (context) {
              return [
                if (_connectedDevice != null) const PopupMenuItem(
                  value: 'disconnect_ble',
                  child: Text('Disconnect BLE'),
                ),
                if (_source == HrSource.antPlus) const PopupMenuItem(
                  value: 'stop_ant',
                  child: Text('Stop ANT+'),
                ),
                const PopupMenuItem(
                  value: 'daily_avg',
                  child: Text('Daily Avg BPM'),
                ),
              ];
            },
          ),
        ],
      ),
      extendBodyBehindAppBar: true,
      body: Stack(
        children: [
          _buildBackground(context),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHrMiniCard(),
                  const SizedBox(height: 18),
                  _buildSourceSelector(),
                  const SizedBox(height: 18),
                  if (_source == HrSource.ble) _buildBleSection(),
                  if (_source == HrSource.antPlus) _buildAntSection(),
                  const SizedBox(height: 18),
                  if (logPath != null)
                    Text(
                      'Log: $logPath',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackground(BuildContext context) {
    return const _AppBackground();
  }

  Widget _buildHrMiniCard() {
    final bpm = _currentBpm?.toString() ?? '--';
    final source = _source.label;
    final device = _connectedDevice ?? (_source == HrSource.antPlus ? 'ANT+ (no device)' : 'No device');
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: isDark ? const Color(0xFF1B1F22) : const Color(0xFFFFFFFF),
      elevation: 12,
      shadowColor: Colors.black.withOpacity(0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withOpacity(isDark ? 0.25 : 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.favorite, color: Color(0xFF0F766E)),
                ),
                const SizedBox(width: 12),
                Text(
                  bpm,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 12),
                Text('BPM', style: Theme.of(context).textTheme.titleMedium?.copyWith(letterSpacing: 1)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF2B3236) : const Color(0xFFF2F0EC),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(source, style: Theme.of(context).textTheme.labelMedium),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              device,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceSelector() {
    return Row(
      children: HrSource.values.map((source) {
        final selected = _source == source;
        return Padding(
          padding: const EdgeInsets.only(right: 10),
          child: ChoiceChip(
            label: Text(source.label),
            selected: selected,
            onSelected: (_) async {
              setState(() {
                _source = source;
                _currentBpm = null;
              });
              if (source == HrSource.antPlus && !_antAvailable) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('ANT+ service not available. Install ANT+ Plugins Service.'),
                  ),
                );
              }
            },
          ),
        );
      }).toList(),
    );
  }

  Widget _buildBleSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: isDark ? const Color(0xFF1A1E21) : const Color(0xFFFFFFFF),
      elevation: 8,
      shadowColor: Colors.black.withOpacity(0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('BLE Devices', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (_connectedDevice == null) ...[
              Row(
                children: [
                  ElevatedButton.icon(
                    onPressed: _scanning ? null : _startBleScan,
                    icon: const Icon(Icons.radar),
                    label: Text(_scanning ? 'Scanning...' : 'Scan BLE'),
                  ),
                  const SizedBox(width: 12),
                  Text(_connecting ? 'Connecting...' : 'Not connected'),
                ],
              ),
              const SizedBox(height: 12),
              if (_scanResults.isEmpty)
                Text(
                  _scanning ? 'Looking for devices...' : 'No devices yet. Tap Scan.',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _scanResults.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final result = _scanResults[index];
                    final name = result.device.platformName.isNotEmpty
                        ? result.device.platformName
                        : result.device.remoteId.str;
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF23282C) : const Color(0xFFF6F4F0),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: Theme.of(context).textTheme.titleSmall),
                                Text('RSSI: ${result.rssi}', style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: _connecting ? null : () => _connectBle(result),
                            child: const Text('Connect'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ] else ...[
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _connectedDevice ?? '',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _connecting ? 'Reconnecting...' : 'Connected. Use menu (⋮) to disconnect.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAntSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      color: isDark ? const Color(0xFF1A1E21) : const Color(0xFFFFFFFF),
      elevation: 8,
      shadowColor: Colors.black.withOpacity(0.08),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ANT+ Control', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              _antAvailable ? 'ANT+ service detected' : 'ANT+ service not installed',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton(
                  onPressed: _antAvailable ? _startAnt : null,
                  child: const Text('Start ANT+'),
                ),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: _antAvailable ? _stopAnt : null,
                  child: const Text('Stop ANT+'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

}

class DailyAverageScreen extends StatefulWidget {
  const DailyAverageScreen({super.key});

  @override
  State<DailyAverageScreen> createState() => _DailyAverageScreenState();
}

class _DailyAverageScreenState extends State<DailyAverageScreen> {
  final HrStatsService _statsService = HrStatsService();
  late Future<List<DailyAverage>> _future;

  @override
  void initState() {
    super.initState();
    _future = _statsService.loadDailyAverages();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daily Average BPM'),
      ),
      body: Stack(
        children: [
          const _AppBackground(),
          FutureBuilder<List<DailyAverage>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data ?? [];
              if (data.isEmpty) {
                return const Center(child: Text('No logs yet'));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: data.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final item = data[index];
                  return Card(
                    color: isDark ? const Color(0xFF1A1E21) : const Color(0xFFFFFFFF),
                    elevation: 8,
                    shadowColor: Colors.black.withOpacity(0.08),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Text(
                            item.dateKey,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          Text(
                            item.averageBpm.toStringAsFixed(1),
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(width: 8),
                          const Text('BPM'),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _AppBackground extends StatelessWidget {
  const _AppBackground();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF0D0F10), Color(0xFF12171A), Color(0xFF111313)]
              : const [Color(0xFFF4F2EE), Color(0xFFECE9E1), Color(0xFFF6F3EA)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -40,
            top: 80,
            child: _glowBlob(isDark ? const Color(0xFF155E75) : const Color(0xFFB8E2DA)),
          ),
          Positioned(
            left: -30,
            bottom: 120,
            child: _glowBlob(isDark ? const Color(0xFF5B3B1E) : const Color(0xFFF4CFA3)),
          ),
        ],
      ),
    );
  }

  Widget _glowBlob(Color color) {
    return Container(
      width: 160,
      height: 160,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withOpacity(0.35),
        boxShadow: [
          BoxShadow(
            color: color.withOpacity(0.35),
            blurRadius: 60,
            spreadRadius: 10,
          ),
        ],
      ),
    );
  }
}
