import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:lifecycle/managers/lifecycle_manager.dart';
import 'package:lifecycle/database/state_database.dart';
import 'package:lifecycle/workers/background_workers.dart';
import 'package:lifecycle/utils/configuration_handler.dart';
import 'package:lifecycle/services/alarm_service.dart';
import 'package:lifecycle/services/foreground_service.dart';
import 'package:lifecycle/managers/state_recovery_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await StateDatabase.database;
  await BackgroundWorkersManager.initialize();
  await BackgroundWorkersManager.scheduleTasks();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lifecycle Console',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF09090B), // Zinc-950
        cardColor: const Color(0xFF18181B), // Zinc-900
        dividerColor: const Color(0xFF27272A), // Zinc-800
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFAFAFA), // Zinc-50
          secondary: Color(0xFFE4E4E7), // Zinc-200
          surface: Color(0xFF18181B), // Zinc-900
          error: Color(0xFFEF4444), // Red-500
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFF27272A)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFF27272A)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: Color(0xFFE4E4E7), width: 1.2),
          ),
          labelStyle: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
          hintStyle: const TextStyle(color: Color(0xFF71717A), fontSize: 13),
          filled: true,
          fillColor: const Color(0xFF09090B),
        ),
      ),
      home: const MainDashboard(),
    );
  }
}

class PulsingDot extends StatefulWidget {
  final Color color;
  const PulsingDot({super.key, required this.color});

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.3, end: 1.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Opacity(
          opacity: _animation.value,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(alpha: 0.5),
                  blurRadius: 4,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class MainDashboard extends StatefulWidget {
  const MainDashboard({super.key});

  @override
  State<MainDashboard> createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> with WidgetsBindingObserver {
  final LifecycleManager _lifecycleManager = LifecycleManager();

  // Configuration Tracking
  String? _orientation;
  String? _brightness;
  String? _locale;
  String? _textScale;

  // Controllers and state for persistence
  final TextEditingController _textController = TextEditingController();
  bool _switchVal = false;
  final ScrollController _scrollController = ScrollController();
  final List<String> _navStack = ['Dashboard'];

  // Alarm fields
  final TextEditingController _alarmIdController = TextEditingController(text: 'alarm_1');
  double _alarmDelaySeconds = 10;

  // Log/Status data
  int _serviceUptime = 0;
  List<String> _lifecycleLogs = [];
  List<dynamic> _workerExecutions = [];
  Timer? _uptimeTimer;
  Timer? _snapshotTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSavedState();

    // Listen to changes in lifecycle manager to update UI
    _lifecycleManager.addListener(_onLifecycleStateChanged);

    // Setup periodic timers
    _uptimeTimer = Timer.periodic(const Duration(seconds: 1), (_) => _fetchServiceUptime());
    _snapshotTimer = Timer.periodic(const Duration(seconds: 5), (_) => _savePeriodicSnapshot());

    // Listeners for real-time SQLite persistence
    _textController.addListener(() {
      StateDatabase.saveState('textInput', _textController.text);
    });
    _scrollController.addListener(() {
      if (_scrollController.hasClients) {
        StateDatabase.saveState('timelineScrollOffset', _scrollController.offset.toString());
      }
    });

    // Load logs initially
    _loadLogs();
  }

  void _onLifecycleStateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycleManager.removeListener(_onLifecycleStateChanged);
    _textController.dispose();
    _alarmIdController.dispose();
    _scrollController.dispose();
    _uptimeTimer?.cancel();
    _snapshotTimer?.cancel();
    super.dispose();
  }

  // Lifecycle Callbacks
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    switch (state) {
      case AppLifecycleState.resumed:
        _lifecycleManager.onAppResumed();
        break;
      case AppLifecycleState.paused:
        _lifecycleManager.onAppPaused();
        break;
      case AppLifecycleState.inactive:
        _lifecycleManager.onAppInactive();
        break;
      case AppLifecycleState.detached:
        _lifecycleManager.onAppDetached();
        break;
      default:
        break;
    }
    _loadLogs();
  }

  // Detect configuration changes
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mediaQuery = MediaQuery.of(context);
    final orientation = mediaQuery.orientation.toString();
    final brightness = mediaQuery.platformBrightness.toString();
    final locale = Localizations.maybeLocaleOf(context)?.toString() ?? 'unknown';
    final textScale = mediaQuery.textScaler.scale(1).toString();

    _detectConfigChanges(orientation, brightness, locale, textScale);
  }

  void _detectConfigChanges(String orientation, String brightness, String locale, String textScale) async {
    bool isFirstRun = _orientation == null;

    if (_orientation != null && _orientation != orientation) {
      await _lifecycleManager.incrementConfigChangeCount();
      await ConfigurationHandler.onOrientationChanged(_orientation!, orientation);
    }
    _orientation = orientation;

    if (_brightness != null && _brightness != brightness) {
      await ConfigurationHandler.onThemeChanged(_brightness!, brightness);
    }
    _brightness = brightness;

    if (_locale != null && _locale != locale) {
      await ConfigurationHandler.onLocaleChanged(_locale!, locale);
    }
    _locale = locale;

    if (_textScale != null && _textScale != textScale) {
      await ConfigurationHandler.onFontScaleChanged(_textScale!, textScale);
    }
    _textScale = textScale;

    if (!isFirstRun) {
      _loadLogs();
    }
  }

  // State Recovery
  Future<void> _restoreSavedState() async {
    final snapshot = await StateRecoveryManager.restoreFromSnapshot();
    if (snapshot != null) {
      final formData = snapshot['formData'] as Map?;
      final scrollPositions = snapshot['scrollPositions'] as Map?;
      
      if (formData != null) {
        _textController.text = formData['textInput'] ?? '';
        _switchVal = formData['switchState'] ?? false;
      }
      
      if (scrollPositions != null && scrollPositions.containsKey('timelineScrollOffset')) {
        final savedOffset = double.tryParse(scrollPositions['timelineScrollOffset'].toString()) ?? 0.0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollController.hasClients) {
            _scrollController.jumpTo(savedOffset);
          }
        });
      }
      setState(() {});
      return;
    }

    final savedText = await StateDatabase.getState('textInput') ?? '';
    final savedSwitchStr = await StateDatabase.getState('switchState') ?? 'false';
    final savedSwitch = savedSwitchStr == 'true';
    final savedScrollOffsetStr = await StateDatabase.getState('timelineScrollOffset') ?? '0.0';
    final savedScrollOffset = double.tryParse(savedScrollOffsetStr) ?? 0.0;

    _textController.text = savedText;
    _switchVal = savedSwitch;
    setState(() {});

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(savedScrollOffset);
      }
    });
  }

  Future<void> _savePeriodicSnapshot() async {
    await StateRecoveryManager.saveSnapshot(
      navigationStack: _navStack,
      formData: {
        'textInput': _textController.text,
        'switchState': _switchVal,
      },
      scrollPositions: {
        'timelineScrollOffset': _scrollController.hasClients ? _scrollController.offset : 0.0,
      },
    );
  }

  Future<void> _fetchServiceUptime() async {
    try {
      final uptime = await ForegroundService.getServiceUptime();
      if (mounted) {
        setState(() {
          _serviceUptime = uptime;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadLogs() async {
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      
      final logFile = File('${docsDir.path}/app_data/lifecycle_events.log');
      if (await logFile.exists()) {
        final lines = await logFile.readAsLines();
        setState(() {
          _lifecycleLogs = lines.reversed.toList();
        });
      }

      final workerFile = File('${docsDir.path}/app_data/worker_executions.json');
      if (await workerFile.exists()) {
        final content = await workerFile.readAsString();
        final Map<String, dynamic> parsed = jsonDecode(content);
        if (parsed.containsKey('executions')) {
          setState(() {
            _workerExecutions = List.from(parsed['executions']).reversed.toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _startForegroundService() async {
    try {
      await ForegroundService.startService();
      await _lifecycleManager.logLifecycleEvent('foreground_service_started', {});
      _loadLogs();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foreground Service Started')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to start service: $e')),
      );
    }
  }

  Future<void> _stopForegroundService() async {
    try {
      await ForegroundService.stopService();
      await _lifecycleManager.logLifecycleEvent('foreground_service_stopped', {});
      _loadLogs();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foreground Service Stopped')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to stop service: $e')),
      );
    }
  }

  Future<void> _scheduleAlarm() async {
    final alarmId = _alarmIdController.text.trim();
    if (alarmId.isEmpty) return;

    final alarmTime = DateTime.now().add(Duration(seconds: _alarmDelaySeconds.toInt()));
    try {
      await AlarmService.scheduleExactAlarm(alarmTime, alarmId);
      _loadLogs();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Alarm "$alarmId" scheduled in ${_alarmDelaySeconds.toInt()}s')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to schedule alarm: $e')),
      );
    }
  }

  Future<void> _resetState() async {
    await StateDatabase.clearAll();
    final docsDir = await getApplicationDocumentsDirectory();
    final snapshotFile = File('${docsDir.path}/app_data/state_snapshot.json');
    if (await snapshotFile.exists()) {
      await snapshotFile.delete();
    }
    _textController.clear();
    setState(() {
      _switchVal = false;
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Saved states cleared')),
    );
  }

  String _formatUptime(int seconds) {
    final h = (seconds ~/ 3600).toString().padLeft(2, '0');
    final m = ((seconds % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatTimestamp(int ms) {
    final date = DateTime.fromMillisecondsSinceEpoch(ms);
    return "${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}:${date.second.toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.of(context).size;

    return Scaffold(
      body: Container(
        color: const Color(0xFF09090B), // Zinc-950 background
        child: SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Clean Header Bar
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const PulsingDot(color: Color(0xFF10B981)), // emerald-500
                                const SizedBox(width: 10),
                                Text(
                                  "LIFECYCLE CONSOLE",
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: const Color(0xFFFAFAFA),
                                    fontFamily: 'monospace',
                                    fontSize: 18,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              "Production telemetry, persistent states, background tasks",
                              style: TextStyle(
                                color: Color(0xFFA1A1AA), // Zinc-400
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          height: 36,
                          width: 36,
                          decoration: BoxDecoration(
                            color: const Color(0xFF18181B), // Zinc-900
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF27272A)),
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            icon: const Icon(Icons.refresh_rounded, color: Color(0xFFE4E4E7), size: 18),
                            onPressed: _loadLogs,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Status Metrics Grid
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: GridView.count(
                      crossAxisCount: size.width > 600 ? 4 : 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      childAspectRatio: size.width > 600 ? 1.6 : 1.4,
                      children: [
                        _buildDashboardCard(
                          title: "App Lifecycle",
                          valueWidget: _buildStateBadge(_lifecycleManager.lifecycleState),
                          icon: Icons.circle_notifications_rounded,
                          accentColor: _lifecycleManager.lifecycleState == 'resumed'
                              ? const Color(0xFF10B981)
                              : const Color(0xFFF59E0B),
                        ),
                        _buildDashboardCard(
                          title: "Config Changes",
                          valueWidget: Text(
                            "${_lifecycleManager.configurationChangeCount}",
                            style: const TextStyle(
                              fontSize: 20,
                              color: Color(0xFFFAFAFA),
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                          icon: Icons.settings_input_component_rounded,
                          accentColor: const Color(0xFF3B82F6),
                        ),
                        _buildDashboardCard(
                          title: "Service Uptime",
                          valueWidget: Row(
                            children: [
                              if (_serviceUptime > 0) ...[
                                const PulsingDot(color: Color(0xFF8B5CF6)), // violet-500
                                const SizedBox(width: 8),
                              ],
                              Text(
                                _formatUptime(_serviceUptime),
                                style: const TextStyle(
                                  fontSize: 20,
                                  color: Color(0xFFFAFAFA),
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                          icon: Icons.timer_outlined,
                          accentColor: const Color(0xFF8B5CF6),
                        ),
                        _buildDashboardCard(
                          title: "Last Pause",
                          valueWidget: Text(
                            _lifecycleManager.lastPauseTimestamp == null
                                ? "NEVER"
                                : _formatTimestamp(_lifecycleManager.lastPauseTimestamp!),
                            style: const TextStyle(
                              fontSize: 16,
                              color: Color(0xFFE4E4E7),
                              fontWeight: FontWeight.bold,
                              fontFamily: 'monospace',
                            ),
                          ),
                          icon: Icons.watch_later_outlined,
                          accentColor: const Color(0xFFEC4899),
                        ),
                      ],
                    ),
                  ),

                  // Service & Alarm Controls
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 20, top: 20),
                    child: _buildCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "SERVICE & ALARM CONFIGURATIONS",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: Color(0xFF71717A),
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 16),
                          
                          // FGS Buttons
                          Row(
                            children: [
                              Expanded(
                                child: _buildFgsButton(
                                  key: const Key('btn-start-foreground'),
                                  onPressed: _startForegroundService,
                                  text: "Start FGS",
                                  icon: Icons.play_arrow_rounded,
                                  isStart: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildFgsButton(
                                  key: const Key('btn-stop-foreground'),
                                  onPressed: _stopForegroundService,
                                  text: "Stop FGS",
                                  icon: Icons.stop_rounded,
                                  isStart: false,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Exact Alarm Controls
                          const Text(
                            "EXACT ALARM SCHEDULER",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: Color(0xFF71717A),
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _alarmIdController,
                                  style: const TextStyle(fontSize: 13, color: Color(0xFFFAFAFA)),
                                  decoration: const InputDecoration(
                                    labelText: "Alarm ID",
                                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(left: 4.0, bottom: 4.0),
                                      child: Text(
                                        "Trigger Delay: ${_alarmDelaySeconds.toInt()}s",
                                        style: const TextStyle(
                                          color: Color(0xFFA1A1AA),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ),
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        activeTrackColor: const Color(0xFFE4E4E7),
                                        inactiveTrackColor: const Color(0xFF27272A),
                                        thumbColor: const Color(0xFFFAFAFA),
                                        overlayColor: const Color(0xFFFAFAFA).withValues(alpha: 0.1),
                                        trackHeight: 3,
                                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                      ),
                                      child: Slider(
                                        value: _alarmDelaySeconds,
                                        min: 5,
                                        max: 120,
                                        divisions: 23,
                                        onChanged: (val) {
                                          setState(() {
                                            _alarmDelaySeconds = val;
                                          });
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                height: 42,
                                child: ElevatedButton(
                                  key: const Key('btn-schedule-alarm'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFFAFAFA),
                                    foregroundColor: const Color(0xFF18181B),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    padding: const EdgeInsets.symmetric(horizontal: 16),
                                    elevation: 0,
                                  ),
                                  onPressed: _scheduleAlarm,
                                  child: const Text(
                                    "Schedule", 
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Interactive Persistence Fields
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 20, top: 20),
                    child: _buildCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                "PERSISTENT CACHE SANDBOX",
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                  color: Color(0xFF71717A),
                                  letterSpacing: 1.2,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _resetState,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(Icons.delete_sweep_rounded, size: 14, color: Color(0xFFF87171)),
                                label: const Text(
                                  "Reset DB",
                                  style: TextStyle(color: Color(0xFFF87171), fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          
                          TextField(
                            key: const Key('form-text-input'),
                            controller: _textController,
                            style: const TextStyle(fontSize: 13, color: Color(0xFFFAFAFA)),
                            decoration: const InputDecoration(
                              labelText: "Persistent Input Text",
                              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    "Persistent Flag State",
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Color(0xFFE4E4E7)),
                                  ),
                                  SizedBox(height: 2),
                                  Text(
                                    "Stored flag value inside persistent DB",
                                    style: TextStyle(fontSize: 11, color: Color(0xFF71717A)),
                                  ),
                                ],
                              ),
                              Switch(
                                value: _switchVal,
                                activeTrackColor: const Color(0xFF27272A),
                                activeThumbColor: const Color(0xFFFAFAFA),
                                inactiveTrackColor: const Color(0xFF18181B),
                                inactiveThumbColor: const Color(0xFF52525B),
                                trackOutlineColor: WidgetStateProperty.resolveWith<Color?>((states) {
                                  return const Color(0xFF27272A);
                                }),
                                onChanged: (val) {
                                  setState(() {
                                    _switchVal = val;
                                  });
                                  StateDatabase.saveState('switchState', val.toString());
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Event Logs Timeline
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 20, top: 20),
                    child: _buildCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "SYSTEM EVENT TIMELINE",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: Color(0xFF71717A),
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 250,
                            child: _lifecycleLogs.isEmpty
                                ? const Center(
                                    child: Text(
                                      "No telemetry events logged yet",
                                      style: TextStyle(color: Color(0xFF71717A), fontSize: 13, fontFamily: 'monospace'),
                                    ),
                                  )
                                : ListView.builder(
                                    key: const Key('scrollable-list'),
                                    controller: _scrollController,
                                    itemCount: _lifecycleLogs.length,
                                    itemBuilder: (context, index) {
                                      return _buildLogTile(
                                        _lifecycleLogs[index],
                                        index == _lifecycleLogs.length - 1,
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Background Task Executions Log
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: _buildCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "WORKMANAGER TELEMETRY RUNS",
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                              color: Color(0xFF71717A),
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _workerExecutions.isEmpty
                              ? const Center(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(vertical: 16.0),
                                    child: Text(
                                      "No periodic background tasks recorded",
                                      style: TextStyle(color: Color(0xFF71717A), fontSize: 13, fontFamily: 'monospace'),
                                    ),
                                  ),
                                )
                              : ListView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _workerExecutions.length,
                                  itemBuilder: (context, index) {
                                    final execution = _workerExecutions[index];
                                    final isSuccess = execution['success'] as bool? ?? false;
                                    return Container(
                                      margin: const EdgeInsets.symmetric(vertical: 4),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF121214),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF27272A)),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: isSuccess
                                                  ? const Color(0xFF064E3B)
                                                  : const Color(0xFF7F1D1D),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              isSuccess ? "OK" : "ERR",
                                              style: TextStyle(
                                                fontSize: 9,
                                                color: isSuccess
                                                    ? const Color(0xFF10B981)
                                                    : const Color(0xFFEF4444),
                                                fontWeight: FontWeight.bold,
                                                fontFamily: 'monospace',
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  "${execution['taskName']}",
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12,
                                                    color: Color(0xFFFAFAFA),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  "Triggered: ${execution['timestamp']}",
                                                  style: const TextStyle(fontSize: 10, color: Color(0xFFA1A1AA)),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            "${execution['duration_ms']} ms",
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF3B82F6),
                                              fontSize: 11,
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // Dashboard Card Helper
  Widget _buildDashboardCard({
    required String title,
    required Widget valueWidget,
    required IconData icon,
    required Color accentColor,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF121214), // Darker inner cards
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF27272A),
          width: 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF71717A),
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
                Icon(icon, color: accentColor.withValues(alpha: 0.8), size: 15),
              ],
            ),
            const SizedBox(height: 8),
            valueWidget,
          ],
        ),
      ),
    );
  }

  // Card Container Helper
  Widget _buildCard({
    required Widget child,
    double borderRadius = 8.0,
    double padding = 16.0,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF18181B), // Zinc-900 card background
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: const Color(0xFF27272A),
          width: 1.0,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(padding),
        child: child,
      ),
    );
  }

  // FGS Button Helper
  Widget _buildFgsButton({
    required Key key,
    required VoidCallback onPressed,
    required String text,
    required IconData icon,
    required bool isStart,
  }) {
    final bgColor = isStart ? const Color(0xFF064E3B) : const Color(0xFF7F1D1D);
    final fgColor = isStart ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    final borderColor = isStart ? const Color(0xFF065F46) : const Color(0xFF991B1B);

    return SizedBox(
      height: 40,
      child: ElevatedButton.icon(
        key: key,
        style: ElevatedButton.styleFrom(
          backgroundColor: bgColor,
          foregroundColor: fgColor,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: borderColor, width: 1),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 16, color: fgColor),
        label: Text(
          text,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  // State Badge Creator
  Widget _buildStateBadge(String state) {
    Color bg;
    Color fg;
    switch (state.toLowerCase()) {
      case 'resumed':
        bg = const Color(0xFF064E3B);
        fg = const Color(0xFF10B981);
        break;
      case 'paused':
        bg = const Color(0xFF78350F);
        fg = const Color(0xFFF59E0B);
        break;
      case 'inactive':
        bg = const Color(0xFF3F3F46);
        fg = const Color(0xFFA1A1AA);
        break;
      case 'detached':
        bg = const Color(0xFF7F1D1D);
        fg = const Color(0xFFEF4444);
        break;
      default:
        bg = const Color(0xFF27272A);
        fg = const Color(0xFFD4D4D8);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: fg.withValues(alpha: 0.2)),
      ),
      child: Text(
        state.toUpperCase(),
        style: TextStyle(
          fontSize: 10,
          color: fg,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
          fontFamily: 'monospace',
        ),
      ),
    );
  }

  // Parses timeline entries for structured display
  Widget _buildLogTile(String line, bool isLast) {
    try {
      final regex = RegExp(r'^\[(.*?)\] \[(.*?)\] (.*)$');
      final match = regex.firstMatch(line);
      if (match != null) {
        final tsStr = match.group(1)!;
        final eventType = match.group(2)!;
        final metadataStr = match.group(3)!;
        
        DateTime? parsedTime;
        try {
          parsedTime = DateTime.parse(tsStr).toLocal();
        } catch (_) {}

        IconData icon;
        Color color;
        switch (eventType) {
          case 'app_resumed':
            icon = Icons.play_arrow_rounded;
            color = const Color(0xFF10B981); // Emerald
            break;
          case 'app_paused':
            icon = Icons.pause_rounded;
            color = const Color(0xFFF59E0B); // Amber
            break;
          case 'app_inactive':
            icon = Icons.hourglass_empty_rounded;
            color = const Color(0xFFA1A1AA); // Zinc-400
            break;
          case 'app_detached':
            icon = Icons.power_settings_new_rounded;
            color = const Color(0xFFEF4444); // Red
            break;
          case 'config_changed':
            icon = Icons.settings_input_component_rounded;
            color = const Color(0xFF3B82F6); // Blue
            break;
          case 'foreground_service_started':
            icon = Icons.bolt_rounded;
            color = const Color(0xFF8B5CF6); // Violet
            break;
          case 'foreground_service_stopped':
            icon = Icons.power_off_rounded;
            color = const Color(0xFF71717A); // Zinc-500
            break;
          case 'alarm_scheduled':
            icon = Icons.add_alarm_rounded;
            color = const Color(0xFFEC4899); // Pink
            break;
          case 'alarm_triggered':
            icon = Icons.alarm_on_rounded;
            color = const Color(0xFF06B6D4); // Cyan
            break;
          case 'background_task_executed':
            icon = Icons.task_alt_rounded;
            color = const Color(0xFF10B981); // Emerald
            break;
          default:
            icon = Icons.info_outline;
            color = const Color(0xFF71717A);
        }

        // Format metadata JSON to simple readable text
        String metaSummary = '';
        try {
          final Map<String, dynamic> data = jsonDecode(metadataStr);
          if (data.isNotEmpty) {
            metaSummary = data.entries.map((e) => '${e.key}: ${e.value}').join(', ');
          }
        } catch (_) {
          metaSummary = metadataStr;
        }

        final timeStr = parsedTime != null
            ? '${parsedTime.hour.toString().padLeft(2, '0')}:${parsedTime.minute.toString().padLeft(2, '0')}:${parsedTime.second.toString().padLeft(2, '0')}'
            : '';

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 32,
                child: Column(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                        border: Border.all(color: color.withValues(alpha: 0.25), width: 1.0),
                      ),
                      child: Icon(icon, color: color, size: 12),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          color: const Color(0xFF27272A),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          eventType.replaceAll('_', ' ').toUpperCase(),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFFAFAFA),
                            letterSpacing: 0.5,
                          ),
                        ),
                        Text(
                          timeStr,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 9,
                            color: Color(0xFF71717A),
                          ),
                        ),
                      ],
                    ),
                    if (metaSummary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        metaSummary,
                        style: const TextStyle(fontSize: 10, color: Color(0xFFA1A1AA)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ],
          ),
        );
      }
    } catch (_) {}
    
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    color: Color(0xFF52525B),
                    shape: BoxShape.circle,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: const Color(0xFF27272A),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 9,
                    color: Color(0xFFA1A1AA),
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
