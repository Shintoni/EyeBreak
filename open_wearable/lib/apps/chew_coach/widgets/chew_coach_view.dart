import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:open_earable_flutter/open_earable_flutter.dart';
import 'package:open_wearable/apps/chew_coach/model/chew_detector.dart';
import 'package:open_wearable/apps/chew_coach/widgets/chew_pace_bar.dart';
import 'package:open_wearable/view_models/sensor_configuration_provider.dart';
import 'package:open_wearable/widgets/common/app_navigation_bar.dart';

/// Chew Coach measurement view.
///
/// Streams the bone-conduction accelerometer (800 Hz) and removes the gravity
/// offset per axis. The gyroscope acts as a motion gate: head rotation produces
/// chewing-like amplitudes, so samples are suppressed while the head moves.
class ChewCoachView extends StatefulWidget {
  final Wearable wearable;
  final Sensor? chewSensor;
  final Sensor? gyroSensor;
  final SensorConfigurationProvider sensorConfigProvider;

  const ChewCoachView({
    super.key,
    required this.wearable,
    required this.sensorConfigProvider,
    this.chewSensor,
    this.gyroSensor,
  });

  @override
  State<ChewCoachView> createState() => _ChewCoachViewState();
}

class _ChewCoachViewState extends State<ChewCoachView> {
  StreamSubscription<SensorValue>? _subscription;
  StreamSubscription<SensorValue>? _gyroSubscription;

  final ChewDetector _detector = ChewDetector();
  ChewState _state = ChewState.idle;

  // Per-axis EWMA baseline removes gravity / DC offset (~15600 LSB at rest).
  final List<double> _baseline = [0, 0, 0];
  bool _baselineInit = false;
  static const double _baselineAlpha = 0.002; // ~0.6 s at 800 Hz

  // Gyroscope motion gate.
  // Measured on device: chewing smoothed ≤ 11 dps, head turn ≥ 87 dps.
  double _gyroSmoothed = 0;
  static const double _gyroAlpha = 0.05; // ~0.2 s at 100 Hz
  static const double _gyroThreshold = 30.0; // dps
  bool _headMoving = false;

  // Demo mode: synthetic chew signal so the UI works without hardware.
  bool _demoMode = false;
  Timer? _demoTimer;
  int _demoTick = 0;

  @override
  void initState() {
    super.initState();
    // Sensor config writes notify providers → must happen after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startGyroStreaming();
      _startStreaming();
    });
  }

  void _startGyroStreaming() {
    final gyro = widget.gyroSensor;
    if (gyro == null) return;

    try {
      _configureSensorForStreaming(gyro, targetFrequencyHz: 100);

      _gyroSubscription = gyro.sensorStream.listen(
        (data) {
          final v = _valuesAsDoubles(data);
          if (v == null || v.length < 3) return;

          final magnitude = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
          _gyroSmoothed += _gyroAlpha * (magnitude - _gyroSmoothed);
        },
        onError: (e, _) => debugPrint('ChewCoach gyro error: $e'),
      );
    } catch (e) {
      debugPrint('ChewCoach gyro start failed: $e');
    }
  }

  void _startStreaming() {
    final sensor = widget.chewSensor;
    if (sensor == null) return;

    try {
      _configureSensorForStreaming(sensor, targetFrequencyHz: 800);

      _subscription?.cancel();
      _subscription = sensor.sensorStream.listen(
        (data) {
          final values = _valuesAsDoubles(data);
          if (values == null || values.isEmpty) return;

          if (!_baselineInit) {
            for (var i = 0; i < values.length && i < 3; i++) {
              _baseline[i] = values[i];
            }
            _baselineInit = true;
            return;
          }

          // Dynamic amplitude = largest deviation from the slow baseline.
          double amplitude = 0;
          for (var i = 0; i < values.length && i < 3; i++) {
            final d = values[i] - _baseline[i];
            _baseline[i] += _baselineAlpha * d;
            if (d.abs() > amplitude) amplitude = d.abs();
          }

          // Feed 0 while the head moves: no peaks, envelope keeps advancing.
          final headMoving = _gyroSmoothed > _gyroThreshold;
          _detector.addSample(headMoving ? 0 : amplitude);

          if (!mounted) return;
          setState(() {
            _headMoving = headMoving;
            _state = _detector.state;
          });
        },
        onError: (e, _) => debugPrint('ChewCoach stream error: $e'),
      );
    } catch (e) {
      debugPrint('ChewCoach start failed: $e');
    }
  }

  /// Synthetic 1 chew/s signal fed straight into the detector (UI test only).
  void _toggleDemo() {
    if (_demoMode) {
      _demoTimer?.cancel();
      _demoTimer = null;
      setState(() => _demoMode = false);
      return;
    }

    _demoTick = 0;
    setState(() => _demoMode = true);
    _demoTimer = Timer.periodic(const Duration(milliseconds: 10), (_) {
      // 10 ms ≈ 8 samples at 800 Hz; one chew per second.
      final ms = _demoTick * 10;
      final amp = (ms % 1000) < 250 ? 2500.0 : 120.0;
      for (var i = 0; i < 8; i++) {
        _detector.addSample(amp);
      }
      _demoTick++;
      if (_demoTick % 10 == 0 && mounted) {
        setState(() {
          _headMoving = false;
          _state = _detector.state;
        });
      }
    });
  }

  /// Enables streaming mode and picks the closest available frequency option.
  void _configureSensorForStreaming(
    Sensor sensor, {
    required int targetFrequencyHz,
  }) {
    final configProvider = widget.sensorConfigProvider;
    final configuration = sensor.relatedConfigurations.firstOrNull;
    if (configuration == null) return;

    if (configuration is ConfigurableSensorConfiguration &&
        configuration.availableOptions.contains(StreamSensorConfigOption())) {
      configProvider.addSensorConfigurationOption(
        configuration,
        StreamSensorConfigOption(),
        markPending: false,
      );
    }

    final values = configProvider.getSensorConfigurationValues(
      configuration,
      distinct: true,
    );
    if (values.isEmpty) return;

    final frequencyValues =
        values.whereType<SensorFrequencyConfigurationValue>().toList();
    SensorConfigurationValue selected = values.first;
    if (frequencyValues.isNotEmpty) {
      SensorFrequencyConfigurationValue? nextBigger;
      SensorFrequencyConfigurationValue? maxValue;
      for (final value in frequencyValues) {
        if (maxValue == null || value.frequencyHz > maxValue.frequencyHz) {
          maxValue = value;
        }
        if (value.frequencyHz >= targetFrequencyHz &&
            (nextBigger == null ||
                value.frequencyHz < nextBigger.frequencyHz)) {
          nextBigger = value;
        }
      }
      selected = nextBigger ?? maxValue ?? values.first;
    }

    configProvider.addSensorConfiguration(
      configuration,
      selected,
      markPending: false,
    );
    final resolved =
        configProvider.getSelectedConfigurationValue(configuration) ?? selected;
    configuration.setConfiguration(resolved);
  }

  List<double>? _valuesAsDoubles(SensorValue data) {
    return switch (data) {
      SensorDoubleValue v => v.values,
      SensorIntValue v =>
        v.values.map((e) => e.toDouble()).toList(growable: false),
      _ => null,
    };
  }

  @override
  void dispose() {
    _demoTimer?.cancel();
    _gyroSubscription?.cancel();
    _subscription?.cancel();
    unawaited(widget.sensorConfigProvider.turnOffAllSensors());
    super.dispose();
  }

  /// Short coaching hint for the current pace.
  String _hint() {
    if (_headMoving) return 'Kopf ruhig halten';
    if (!_state.isChewing) return 'Kaue, um zu starten';
    if (_state.chewsPerMinute < ChewPaceBar.slowLimit) {
      return 'Zu langsam – zügiger kauen';
    }
    if (_state.chewsPerMinute > ChewPaceBar.fastLimit) {
      return 'Zu schnell – langsamer kauen';
    }
    return 'Gutes Tempo';
  }

  Widget _statusChip(ThemeData theme) {
    final String label;
    final Color color;
    if (_demoMode) {
      label = 'Demo';
      color = theme.colorScheme.tertiary;
    } else if (_headMoving) {
      label = 'Bewegung';
      color = theme.colorScheme.tertiary;
    } else if (_state.isChewing) {
      label = 'Kauen erkannt';
      color = theme.colorScheme.primary;
    } else {
      label = 'Ruhig';
      color = theme.colorScheme.onSurfaceVariant;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelLarge?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (widget.chewSensor == null && !_demoMode) {
      return Scaffold(
        appBar: AppNavigationBar(title: const Text('Chew Coach')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('No bone-conduction accelerometer found'),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: _toggleDemo,
                child: const Text('Demo starten'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppNavigationBar(title: const Text('Chew Coach')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _statusChip(theme),
              const SizedBox(height: 24),
              Text(
                '${_state.chews}',
                style: theme.textTheme.displayLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text('Kaubewegungen', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 28),
              ChewPaceBar(
                chewsPerMinute: _state.chewsPerMinute,
                isChewing: _state.isChewing && !_headMoving,
              ),
              const SizedBox(height: 16),
              Text(_hint(), style: theme.textTheme.titleMedium),
              const SizedBox(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _detector.reset();
                      _state = _detector.state;
                    }),
                    child: const Text('Zurücksetzen'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _toggleDemo,
                    child: Text(_demoMode ? 'Demo aus' : 'Demo an'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
