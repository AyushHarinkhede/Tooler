import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'notification_service.dart';
import 'widget_service.dart';

/// GPS / Trail Waypoint recorded along the walk or transit
class StepTrailPoint {
  final double lat;
  final double lon;
  final double speedKmh;
  final double distanceKm;
  final int steps;
  final bool isVehicle;
  final String activity;
  final DateTime timestamp;

  const StepTrailPoint({
    required this.lat,
    required this.lon,
    required this.speedKmh,
    required this.distanceKm,
    this.steps = 0,
    this.isVehicle = false,
    this.activity = 'Walking',
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'lat': lat,
        'lon': lon,
        'speedKmh': speedKmh,
        'distanceKm': distanceKm,
        'steps': steps,
        'isVehicle': isVehicle,
        'activity': activity,
        'timestamp': timestamp.toIso8601String(),
      };

  factory StepTrailPoint.fromJson(Map<String, dynamic> j) => StepTrailPoint(
        lat: (j['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (j['lon'] as num?)?.toDouble() ?? 0.0,
        speedKmh: (j['speedKmh'] as num?)?.toDouble() ?? 0.0,
        distanceKm: (j['distanceKm'] as num?)?.toDouble() ?? 0.0,
        steps: (j['steps'] as num?)?.toInt() ?? 0,
        isVehicle: j['isVehicle'] == true,
        activity: (j['activity'] as String?) ?? 'Walking',
        timestamp: DateTime.tryParse(j['timestamp'] as String? ?? '') ??
            DateTime.now(),
      );
}

/// Daily Step Activity Record for 7D, 1M, 3M, 6M, 1Y (Strictly Real Data)
class DailyStepRecord {
  final DateTime date;
  final int steps;
  final double distanceKm;
  final double avgSpeedKmh;
  final int caloriesKcal;
  final int activeMinutes;

  const DailyStepRecord({
    required this.date,
    required this.steps,
    required this.distanceKm,
    required this.avgSpeedKmh,
    required this.caloriesKcal,
    required this.activeMinutes,
  });

  Map<String, dynamic> toJson() => {
        'date': date.toIso8601String(),
        'steps': steps,
        'distanceKm': distanceKm,
        'avgSpeedKmh': avgSpeedKmh,
        'caloriesKcal': caloriesKcal,
        'activeMinutes': activeMinutes,
      };

  factory DailyStepRecord.fromJson(Map<String, dynamic> j) => DailyStepRecord(
        date: DateTime.tryParse(j['date'] as String? ?? '') ?? DateTime.now(),
        steps: (j['steps'] as num?)?.toInt() ?? 0,
        distanceKm: (j['distanceKm'] as num?)?.toDouble() ?? 0.0,
        avgSpeedKmh: (j['avgSpeedKmh'] as num?)?.toDouble() ?? 4.5,
        caloriesKcal: (j['caloriesKcal'] as num?)?.toInt() ?? 0,
        activeMinutes: (j['activeMinutes'] as num?)?.toInt() ?? 0,
      );
}

/// Ultra-Safe Hardware-Fused Pedometer Service
/// - 100% Real Time Data (Zero Mock/Fake Data)
/// - Hardware Step Sensor Hub Binding (Android Sensor.TYPE_STEP_COUNTER)
/// - Background Service execution surviving app close / RAM eviction
/// - Zero battery drain: strictly hardware sensor driven (Zero continuous GPS drain)
/// - 100% Crash-immune on all Android versions and chipsets
class PedometerSensorService {
  static final PedometerSensorService _instance =
      PedometerSensorService._internal();
  factory PedometerSensorService() => _instance;
  PedometerSensorService._internal();

  static const MethodChannel _stepChannel =
      MethodChannel('com.tooler.tooler/step_counter');
  static const EventChannel _stepEventChannel =
      EventChannel('com.tooler.tooler/step_counter_events');

  static const String _prefTodayStepsKey = 'tooler_steps_today_count_v2';
  static const String _prefDailyGoalKey = 'tooler_steps_daily_goal_v2';
  static const String _prefHistoryKey = 'tooler_steps_history_records_v2';
  static const String _prefTrailKey = 'tooler_steps_today_trail_v2';
  static const String _prefLastDateKey = 'tooler_steps_last_active_date_v2';
  static const String _prefActiveSecsKey = 'tooler_steps_active_seconds_v2';
  static const String _prefInstallTimeKey = 'tooler_steps_installed_time_v2';

  // Constants
  static const double kDefaultStrideLengthMeters = 0.762; // ~76.2 cm standard human stride
  static const double kCaloriesPerStep = 0.042; // ~42 kcal per 1000 steps

  StreamSubscription? _nativeEventSub;
  Timer? _activeWalkTimer;
  Future<void>? _initFuture;
  bool _initialized = false;

  // Real-time zero initial state (NO fake defaults!)
  int _todaySteps = 0;
  int _dailyGoal = 10000;
  int _activeSeconds = 0;
  final double _strideLengthM = kDefaultStrideLengthMeters;
  bool _hasPermission = true;
  bool _hasStepSensor = true;
  bool _isHardwareSynced = true;
  bool _isBackgroundTracking = false;
  bool _isWalkingNow = false;
  bool _isVehicleMode = false;
  bool _isShakeFiltered = false;
  bool _hasGyroscope = false;
  String _sensorMode = 'hardware_hub';
  int _bufferedSteps = 0;
  double _cadenceSpm = 0.0;
  final bool _hasNavicFix = false;
  final int _satellitesCount = 0;
  String _currentActivity = 'Stationary';
  double _currentSpeedKmh = 0.0;
  double _lastLat = 0.0;
  double _lastLon = 0.0;
  DateTime? _installDate;

  // Trail polyline coordinates for today (Strictly Real Data)
  List<StepTrailPoint> _todayTrail = [];
  List<DailyStepRecord> _historyRecords = [];

  StreamController<int> _stepStreamController =
      StreamController<int>.broadcast();
  Stream<int> get stepStream {
    if (_stepStreamController.isClosed) {
      _stepStreamController = StreamController<int>.broadcast();
    }
    return _stepStreamController.stream;
  }

  // Getters
  int get todaySteps => _todaySteps;
  int get dailyGoal => _dailyGoal <= 0 ? 10000 : _dailyGoal;
  int get activeSeconds => _activeSeconds;
  bool get hasPermission => _hasPermission;
  bool get hasStepSensor => _hasStepSensor;
  bool get isHardwareSynced => _isHardwareSynced;
  bool get isBackgroundTracking => _isBackgroundTracking;
  bool get isWalkingNow => _isWalkingNow;
  bool get isVehicleMode => _isVehicleMode;
  bool get isShakeFiltered => _isShakeFiltered;
  bool get hasGyroscope => _hasGyroscope;
  String get sensorMode => _sensorMode;
  int get bufferedSteps => _bufferedSteps;
  double get cadenceSpm => _cadenceSpm;
  bool get hasNavicFix => _hasNavicFix;
  int get satellitesCount => _satellitesCount;
  String get currentActivity => _currentActivity;
  double get currentSpeedKmh => _currentSpeedKmh;
  double get lastLat => _lastLat;
  double get lastLon => _lastLon;
  DateTime? get installDate => _installDate;
  List<StepTrailPoint> get todayTrail => List.unmodifiable(_todayTrail);
  List<DailyStepRecord> get historyRecords => List.unmodifiable(_historyRecords);

  /// Calculated total walking distance today in kilometers
  double get distanceKm {
    return double.tryParse(
            ((_todaySteps * _strideLengthM) / 1000.0).toStringAsFixed(2)) ??
        0.0;
  }

  /// Calculated average speed in km/h
  double get avgSpeedKmh {
    if (_currentSpeedKmh > 0) return _currentSpeedKmh;
    if (_activeSeconds < 10 || distanceKm <= 0.01) return 0.0;
    final hours = _activeSeconds / 3600.0;
    if (hours <= 0) return 0.0;
    final speed = distanceKm / hours;
    return double.tryParse(speed.clamp(1.0, 14.0).toStringAsFixed(1)) ?? 4.5;
  }

  /// Calories burned today
  int get caloriesKcal {
    return (_todaySteps * kCaloriesPerStep).round();
  }

  /// Zero-padded YYYY-MM-DD key shared identically with Kotlin ToolerStepService.
  static String formatDateKey(DateTime dt) {
    return DateFormat('yyyy-MM-dd').format(dt);
  }

  /// Normalizes legacy unpadded "yyyy-M-d" or ISO timestamps to "yyyy-MM-dd".
  static String? normalizeDateKey(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final clean = raw.trim().split('T').first;
    final parts = clean.split('-');
    if (parts.length != 3) return raw.trim();
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return raw.trim();
    final mm = m.toString().padLeft(2, '0');
    final dd = d.toString().padLeft(2, '0');
    final yyyy = y.toString().padLeft(4, '0');
    return '$yyyy-$mm-$dd';
  }

  Future<void> initialize() async {
    if (_initFuture != null) {
      await _initFuture;
      await checkDayRollover();
      await refreshLiveTelemetry();
      return;
    }

    if (_initialized) {
      await checkDayRollover();
      await _connectNativeService();
      return;
    }

    final future = () async {
      await _loadPersistedState();
      await checkDayRollover();
      await _connectNativeService();
      _initialized = true;
    }();
    _initFuture = future;
    try {
      await future;
    } finally {
      _initFuture = null;
    }
  }

  Future<bool> requestPermissions() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final granted =
            await _stepChannel.invokeMethod<bool>('requestStepPermissions');
        _hasPermission = granted == true;
        if (_hasPermission) {
          await _stepChannel.invokeMethod('startTracking').catchError((_) {});
        }
        await refreshLiveTelemetry();
        if (!_stepStreamController.isClosed) {
          _stepStreamController.add(_todaySteps);
        }
        return _hasPermission;
      } catch (_) {}
    }
    return _hasPermission;
  }

  /// Request runtime location permission for map route display
  Future<bool> requestLocationPermission() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _stepChannel.invokeMethod<bool>('requestLocationPermission');
        return res == true;
      } catch (_) {}
    }
    return false;
  }

  /// Fetch accurate live GPS coordinates for centering map on user
  Future<Map<String, dynamic>?> getCurrentLocation() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final res = await _stepChannel.invokeMethod<Map>('getCurrentLocation');
        if (res != null) {
          final lat = (res['latitude'] as num?)?.toDouble() ?? 0.0;
          final lon = (res['longitude'] as num?)?.toDouble() ?? 0.0;
          if (lat != 0.0 && lon != 0.0) {
            _lastLat = lat;
            _lastLon = lon;
          }
          return Map<String, dynamic>.from(res);
        }
      } catch (_) {}
    }
    return null;
  }

  /// Starts live high-precision GPS tracking while map is opened
  Future<void> startLiveTrailTracking() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _stepChannel.invokeMethod('startLiveTrailTracking');
      } catch (_) {}
    }
  }

  /// Stops GPS location listener when map is closed to save 100% battery
  Future<void> stopLiveTrailTracking() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _stepChannel.invokeMethod('stopLiveTrailTracking');
      } catch (_) {}
    }
  }

  static double _calculateDist(double lat1, double lon1, double lat2, double lon2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLon = (lon2 - lon1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return r * c;
  }

  /// Filters out stationary GPS jitter/noise (spider web pattern while sitting or resting)
  static List<StepTrailPoint> cleanJitterPoints(List<StepTrailPoint> points) {
    if (points.length <= 1) return points;

    // If total steps taken across all points is < 20 and not driving, there is no real street trail yet
    final totalStepsSpan = (points.last.steps - points.first.steps).abs();
    final hasVehicle = points.any((p) => p.isVehicle || p.activity == 'Drive' || p.speedKmh > 16.0);
    if (!hasVehicle && (points.last.steps < 25 || totalStepsSpan < 20)) {
      // User took < 25 steps today; return just the latest valid location point
      return [points.last];
    }

    final List<StepTrailPoint> cleaned = [];
    cleaned.add(points.first);

    for (int i = 1; i < points.length; i++) {
      final curr = points[i];
      final prev = cleaned.last;
      final distM = _calculateDist(prev.lat, prev.lon, curr.lat, curr.lon);
      final stepDelta = (curr.steps - prev.steps).abs();
      final isDrive = curr.isVehicle || curr.activity == 'Drive' || curr.speedKmh > 16.0;

      if (isDrive) {
        // Vehicle transit: Requires reasonable displacement (>= 20m)
        if (distM < 18.0) continue;
        cleaned.add(curr);
      } else {
        // Walking or running:
        // 1. Must have taken real steps between waypoints (at least 4 steps)
        if (stepDelta < 4) continue;
        // 2. Minimum distance threshold to prevent clustering
        if (distM < 8.0) continue;
        // 3. Stride consistency: Max human stride running is ~2.2m per step + GPS error buffer
        if (distM > (stepDelta * 2.2 + 25.0)) continue;
        // 4. Maximum human walking/running speed cap (~28 km/h max sprint)
        if (curr.speedKmh > 28.0) continue;

        cleaned.add(curr);
      }
    }

    if (cleaned.length <= 1) {
      return cleaned.isNotEmpty ? [cleaned.last] : [];
    }

    return cleaned;
  }

  /// Appends real verified waypoint to today's walk trail with anti-jitter precision gate
  void addTrailPoint(StepTrailPoint pt) {
    final isDrive = pt.isVehicle || pt.activity == 'Drive' || pt.speedKmh > 16.0;

    // Discard stationary walk point if user has less than 20 total steps and not driving
    if (!isDrive && pt.steps < 20) {
      _lastLat = pt.lat;
      _lastLon = pt.lon;
      return;
    }

    if (_todayTrail.isNotEmpty) {
      final last = _todayTrail.last;
      final distM = _calculateDist(last.lat, last.lon, pt.lat, pt.lon);
      final stepDelta = (pt.steps - last.steps).abs();

      if (isDrive) {
        if (distM < 20.0 || pt.speedKmh < 15.0) return;
      } else {
        // Walking/running:
        // Reject if no real steps taken (GPS drift indoors)
        if (stepDelta < 5) return;
        // Reject if displacement is too small
        if (distM < 8.0) return;
        // Reject if GPS jumped beyond human stride capability
        if (distM > (stepDelta * 2.2 + 25.0)) return;
      }
    }

    _todayTrail.add(pt);
    _lastLat = pt.lat;
    _lastLon = pt.lon;
    if (_todayTrail.length > 500) {
      _todayTrail.removeAt(0);
    }
    _persistState();
  }

  /// Sanitize current trail in memory and SharedPreferences
  void cleanAndPersistTrail() {
    _todayTrail = cleanJitterPoints(_todayTrail);
    _persistState();
  }

  void setDailyGoal(int goal) {
    _dailyGoal = goal.clamp(1000, 50000);
    SharedPreferences.getInstance().then((prefs) async {
      await prefs.setInt(_prefDailyGoalKey, _dailyGoal);
    }).catchError((_) {});
    if (!_stepStreamController.isClosed) {
      _stepStreamController.add(_todaySteps);
    }
  }

  /// Reset & purge any old mock/fake data from previous versions
  Future<void> clearAllFakeData() async {
    _todaySteps = 0;
    _activeSeconds = 0;
    _todayTrail = [];
    _historyRecords = [];
    _currentSpeedKmh = 0.0;
    _isWalkingNow = false;
    _isVehicleMode = false;

    try {
      if (!kIsWeb && Platform.isAndroid) {
        await _stepChannel.invokeMethod('clearAllFakeData');
      }
    } catch (_) {}

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefTodayStepsKey, 0);
    await prefs.setInt(_prefActiveSecsKey, 0);
    await prefs.setString(_prefTrailKey, '[]');
    await prefs.setString(_prefHistoryKey, '[]');
    await prefs.setString(
      _prefInstallTimeKey,
      DateTime.now().toIso8601String(),
    );
    _installDate = DateTime.now();

    if (!_stepStreamController.isClosed) {
      _stepStreamController.add(0);
    }
  }

  /// Pulls hardware-synced step state & permission flags immediately from Android.
  Future<void> refreshLiveTelemetry() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final status =
          await _stepChannel.invokeMethod<Map>('getHardwareStepStatus');
      if (status != null) {
        _hasStepSensor = status['hasStepSensor'] != false;
        _hasPermission = status['hasPermission'] != false;
        _hasGyroscope = status['hasGyroscope'] == true;
        _isBackgroundTracking = status['isServiceRunning'] == true;
        final mode = status['sensorMode'] as String?;
        if (mode != null && mode.isNotEmpty) _sensorMode = mode;
      }

      final live = await _stepChannel.invokeMethod<Map>('getLiveStepData');
      if (live != null) {
        applyNativeTelemetry(live);
      }
    } catch (_) {}
  }

  Future<void> _connectNativeService() async {
    if (!kIsWeb && Platform.isAndroid) {
      // 1. Query hardware sensors & runtime permission status
      try {
        final res =
            await _stepChannel.invokeMethod<Map>('getHardwareStepStatus');
        if (res != null) {
          _hasStepSensor = res['hasStepSensor'] != false;
          _hasPermission = res['hasPermission'] != false;
          _hasGyroscope = res['hasGyroscope'] == true;
          _isBackgroundTracking = res['isServiceRunning'] == true;
          final mode = res['sensorMode'] as String?;
          if (mode != null && mode.isNotEmpty) _sensorMode = mode;
          _isHardwareSynced = _hasStepSensor && _hasPermission;
        }
      } catch (_) {}

      // 2. Listen to Native Live Step Telemetry stream before triggering start/flush
      if (_nativeEventSub == null) {
        try {
          _nativeEventSub = _stepEventChannel.receiveBroadcastStream().listen(
            (dynamic event) {
              if (event is Map) {
                applyNativeTelemetry(event);
              }
            },
            onError: (_) {},
          );
        } catch (_) {}
      }

      // 3. Start Android Hardware Service & immediately hydrate snapshot
      if (_hasPermission || !_hasStepSensor) {
        await _stepChannel.invokeMethod('startTracking').catchError((_) {});
      }
      try {
        final live = await _stepChannel.invokeMethod<Map>('getLiveStepData');
        if (live != null) {
          applyNativeTelemetry(live);
        }
      } catch (_) {}
    }
  }

  void _scheduleWalkingTimeout() {
    _activeWalkTimer?.cancel();
    _activeWalkTimer = Timer(const Duration(milliseconds: 4500), () {
      if (_isWalkingNow) {
        _isWalkingNow = false;
        if (!_isVehicleMode) _currentActivity = 'Stationary';
        if (!_stepStreamController.isClosed) {
          _stepStreamController.add(_todaySteps);
        }
      }
    });
  }

  /// Applies a telemetry payload from either EventChannel or getLiveStepData.
  void applyNativeTelemetry(Map<dynamic, dynamic> event) {
    final steps = (event['todaySteps'] as num?)?.toInt();
    final secs = (event['activeSeconds'] as num?)?.toInt();
    final speed = (event['avgSpeedKmh'] as num?)?.toDouble();
    final hw = event['isHardwareSynced'] == true;
    final bgTracking = event['isBackgroundTracking'] as bool?;
    final walking = event['isWalking'] == true;
    final vehicle = event['isVehicle'] == true;
    final shakeFiltered = event['isShakeFiltered'] == true;
    final hasGyro = event['hasGyroscope'] as bool?;
    final mode = event['sensorMode'] as String?;
    final buffered = (event['bufferedSteps'] as num?)?.toInt();
    final cadence = (event['cadenceSpm'] as num?)?.toDouble();
    final act = (event['activity'] as String?) ?? _currentActivity;
    final lat = (event['latitude'] as num?)?.toDouble() ?? 0.0;
    final lon = (event['longitude'] as num?)?.toDouble() ?? 0.0;

    bool stepsChanged = false;
    bool statusChanged = false;

    if (steps != null && steps >= 0 && steps != _todaySteps) {
      _todaySteps = steps;
      stepsChanged = true;
    }
    if (secs != null && secs >= 0 && secs != _activeSeconds) {
      _activeSeconds = secs;
      statusChanged = true;
    }
    if (speed != null && speed != _currentSpeedKmh) {
      _currentSpeedKmh = speed;
      statusChanged = true;
    }
    if (_isHardwareSynced != hw ||
        (bgTracking != null && _isBackgroundTracking != bgTracking) ||
        _isWalkingNow != walking ||
        _isVehicleMode != vehicle ||
        _isShakeFiltered != shakeFiltered ||
        (hasGyro != null && _hasGyroscope != hasGyro) ||
        (mode != null && mode.isNotEmpty && _sensorMode != mode) ||
        (buffered != null && _bufferedSteps != buffered) ||
        (cadence != null && _cadenceSpm != cadence) ||
        _currentActivity != act) {
      statusChanged = true;
    }
    _isHardwareSynced = hw;
    if (bgTracking != null) _isBackgroundTracking = bgTracking;
    _isWalkingNow = walking;
    _isVehicleMode = vehicle;
    _isShakeFiltered = shakeFiltered;
    if (hasGyro != null) _hasGyroscope = hasGyro;
    if (mode != null && mode.isNotEmpty) _sensorMode = mode;
    if (buffered != null && buffered >= 0) _bufferedSteps = buffered;
    if (cadence != null && cadence >= 0.0) _cadenceSpm = cadence;
    _currentActivity = act;
    if (walking) {
      _scheduleWalkingTimeout();
    } else {
      _activeWalkTimer?.cancel();
      _activeWalkTimer = null;
    }
    if (lat != 0.0 && lon != 0.0) {
      _lastLat = lat;
      _lastLon = lon;
    }

    if ((stepsChanged || statusChanged) && !_stepStreamController.isClosed) {
      _stepStreamController.add(_todaySteps);
    }
    if (stepsChanged) {
      unawaited(_checkStepNotifications());
      unawaited(WidgetService().syncStepsToNative());
    }
  }

  Future<void> checkDayRollover({DateTime? nowOverride}) async {
    final now = nowOverride ?? DateTime.now();
    final todayStr = formatDateKey(now);
    final prefs = await SharedPreferences.getInstance();
    final rawLastDateStr = prefs.getString(_prefLastDateKey);
    final lastDateStr = normalizeDateKey(rawLastDateStr);

    if (lastDateStr != null && lastDateStr != todayStr) {
      // Roll over: Save yesterday's summary into history
      if (_todaySteps > 0) {
        final yesterday = DateTime.tryParse(lastDateStr) ??
            now.subtract(const Duration(days: 1));
        final record = DailyStepRecord(
          date: yesterday,
          steps: _todaySteps,
          distanceKm: distanceKm,
          avgSpeedKmh: avgSpeedKmh > 0 ? avgSpeedKmh : 4.5,
          caloriesKcal: caloriesKcal,
          activeMinutes: (_activeSeconds / 60).round(),
        );
        _historyRecords.insert(0, record);
        if (_historyRecords.length > 365) {
          _historyRecords = _historyRecords.take(365).toList();
        }
      }
      // Reset for today
      _todaySteps = 0;
      _activeSeconds = 0;
      _todayTrail = [];
      await prefs.setString(_prefLastDateKey, todayStr);
      await prefs.setInt('tooler_last_step_milestone_notified', 0);
      await prefs.remove('tooler_step_goal_notif_date');
      await _persistState();
      if (!_stepStreamController.isClosed) {
        _stepStreamController.add(0);
      }
    } else if (rawLastDateStr == null || rawLastDateStr != todayStr) {
      // First run or upgrading legacy unpadded "yyyy-M-d" for today -> preserve steps!
      await prefs.setString(_prefLastDateKey, todayStr);
    }
  }

  Future<void> _checkStepNotifications() async {
    if (_todaySteps <= 0) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

      // 1. Goal Complete Check (Strictly once per day upon crossing goal)
      if (_todaySteps >= dailyGoal) {
        final lastGoalDate = prefs.getString('tooler_step_goal_notif_date');
        if (lastGoalDate != todayStr) {
          await prefs.setString('tooler_step_goal_notif_date', todayStr);
          await NotificationService().showStepGoalAchievedNotification(
            steps: _todaySteps,
            goal: dailyGoal,
            distanceKm: distanceKm,
            calories: caloriesKcal,
          );
        }
      }

      // 2. 1,000 Step Milestone Check (har 1,000 cover karne par)
      final lastMilestone = prefs.getInt('tooler_last_step_milestone_notified') ?? 0;
      if (_todaySteps >= lastMilestone + 1000 && _todaySteps >= 1000) {
        final currentMilestone = (_todaySteps ~/ 1000) * 1000;
        if (currentMilestone > lastMilestone) {
          await prefs.setInt('tooler_last_step_milestone_notified', currentMilestone);
          await NotificationService().showStepMilestoneNotification(
            milestoneSteps: currentMilestone,
            distanceKm: distanceKm,
            calories: caloriesKcal,
          );
        }
      }

      // 3. Every 6 Hours Periodic Check (daytime between 8:00 AM and 10:00 PM)
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final last6HrMs = prefs.getInt('tooler_last_step_6hr_notif_time') ?? 0;
      final hourNow = DateTime.now().hour;
      if ((nowMs - last6HrMs >= 6 * 3600 * 1000) && hourNow >= 8 && hourNow <= 22) {
        await prefs.setInt('tooler_last_step_6hr_notif_time', nowMs);
        await NotificationService().showStepPeriodic6HourNotification(
          steps: _todaySteps,
          distanceKm: distanceKm,
          calories: caloriesKcal,
        );
      }
    } catch (_) {}
  }

  Future<void> _loadPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Zero-default clean loading (do not clobber newer live steps downward)
      final persistedSteps = prefs.getInt(_prefTodayStepsKey) ?? 0;
      if (persistedSteps > _todaySteps) {
        _todaySteps = persistedSteps;
      }
      _dailyGoal = prefs.getInt(_prefDailyGoalKey) ?? 10000;
      final persistedSecs = prefs.getInt(_prefActiveSecsKey) ?? 0;
      if (persistedSecs > _activeSeconds) {
        _activeSeconds = persistedSecs;
      }

      final installRaw = prefs.getString(_prefInstallTimeKey);
      if (installRaw != null) {
        _installDate = DateTime.tryParse(installRaw);
      } else {
        _installDate = DateTime.now();
        await prefs.setString(_prefInstallTimeKey, _installDate!.toIso8601String());
      }

      // Load Real Trail (with stationary anti-jitter cleaning)
      final trailRaw = prefs.getString(_prefTrailKey);
      if (trailRaw != null && trailRaw.isNotEmpty) {
        final List decoded = jsonDecode(trailRaw);
        final rawList = decoded
            .map((e) =>
                StepTrailPoint.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _todayTrail = cleanJitterPoints(rawList);
        if (_todayTrail.isNotEmpty) {
          _lastLat = _todayTrail.last.lat;
          _lastLon = _todayTrail.last.lon;
        }
      }

      // Load Real History
      final histRaw = prefs.getString(_prefHistoryKey);
      if (histRaw != null && histRaw.isNotEmpty) {
        final List decoded = jsonDecode(histRaw);
        _historyRecords = decoded
            .map((e) =>
                DailyStepRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }

      if (_historyRecords.length > 365) {
        _historyRecords = _historyRecords.take(365).toList();
        await prefs.setString(
          _prefHistoryKey,
          jsonEncode(_historyRecords.map((e) => e.toJson()).toList()),
        );
      }
    } catch (_) {}
  }

  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefTodayStepsKey, _todaySteps);
      await prefs.setInt(_prefDailyGoalKey, _dailyGoal);
      await prefs.setInt(_prefActiveSecsKey, _activeSeconds);
      await prefs.setString(
        _prefTrailKey,
        jsonEncode(_todayTrail.take(400).map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        _prefHistoryKey,
        jsonEncode(_historyRecords.take(365).map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  @visibleForTesting
  void resetForTest({
    int todaySteps = 0,
    int dailyGoal = 10000,
    int activeSeconds = 0,
    bool hasPermission = true,
    bool hasStepSensor = true,
    bool isHardwareSynced = true,
  }) {
    _nativeEventSub?.cancel();
    _nativeEventSub = null;
    _activeWalkTimer?.cancel();
    _activeWalkTimer = null;
    _initialized = false;
    _initFuture = null;
    _todaySteps = todaySteps;
    _dailyGoal = dailyGoal;
    _activeSeconds = activeSeconds;
    _hasPermission = hasPermission;
    _hasStepSensor = hasStepSensor;
    _isHardwareSynced = isHardwareSynced;
    _isBackgroundTracking = false;
    _isWalkingNow = false;
    _isVehicleMode = false;
    _isShakeFiltered = false;
    _hasGyroscope = false;
    _sensorMode = 'hardware_hub';
    _bufferedSteps = 0;
    _cadenceSpm = 0.0;
    _currentActivity = 'Stationary';
    _currentSpeedKmh = 0.0;
    _todayTrail = [];
    _historyRecords = [];
  }

  void dispose() {
    _nativeEventSub?.cancel();
    _activeWalkTimer?.cancel();
    _stepStreamController.close();
  }
}
