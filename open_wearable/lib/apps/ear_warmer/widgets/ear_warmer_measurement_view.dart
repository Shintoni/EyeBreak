import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:open_earable_flutter/open_earable_flutter.dart';
import 'package:open_wearable/apps/ear_warmer/ear_warmer_controller.dart';
import 'package:open_wearable/view_models/sensor_configuration_provider.dart';
import 'package:open_wearable/widgets/common/app_navigation_bar.dart';

/// Measurements view for the Ear Warmer app.
///
/// Reads the optical temperature sensor and drives a bang-bang controller
/// which switches the RGB LED on as a (mild) heat source. All safety logic
/// lives in [EarWarmerController] – the hardware has no thermal protection.
class EarWarmerMeasurementView extends StatefulWidget {
  final Wearable wearable;
  final Sensor? temperatureSensor;
  final SensorConfigurationProvider sensorConfigProvider;

  const EarWarmerMeasurementView({
    super.key,
    required this.wearable,
    required this.sensorConfigProvider,
    this.temperatureSensor,
  });

  @override
  State<EarWarmerMeasurementView> createState() =>
      _EarWarmerMeasurementViewState();
}

class _EarWarmerMeasurementViewState extends State<EarWarmerMeasurementView> {
  StreamSubscription<SensorValue>? _temperatureSubscription;
  Timer? _watchdogTimer;
  double? _measuredTemperature;

  final EarWarmerController _controller = EarWarmerController();
  RgbLed? _led;
  StatusLed? _statusLed;
  bool _heatingActive = false;

  @override
  void initState() {
    super.initState();
    _led = widget.wearable.getCapability<RgbLed>();
    _statusLed = widget.wearable.getCapability<StatusLed>();
    debugPrint('EarWarmer: led=${_led != null} status=${_statusLed != null}');
    _controller.addListener(_onControllerChanged);
    // Failsafe: never leave the LED on when the BLE link drops.
    widget.wearable.addDisconnectListener(_onDisconnected);
    _watchdogTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _controller.tick(),
    );
    _startStreaming();
  }

  void _onDisconnected() {
    _controller.emergencyOff();
    unawaited(_applyHeatingEffort(false));
  }

  void _onControllerChanged() {
    final shouldHeat = _controller.isHeating;
    if (shouldHeat != _heatingActive) {
      _heatingActive = shouldHeat;
      unawaited(_applyHeatingEffort(shouldHeat));
    }
    if (mounted) setState(() {});
  }

  /// Switches the "heating effort" on/off.
  /// Heat is LED waste heat – moderate values on purpose (no full blast).
  Future<void> _applyHeatingEffort(bool on) async {
    try {
      await _statusLed?.showStatus(false);
      await _led?.writeLedColor(
        r: on ? 200 : 0,
        g: on ? 30 : 0,
        b: 0,
      );
    } catch (e) {
      debugPrint('EarWarmer: failed to apply heating effort: $e');
    }
  }

  void _startStreaming() {
    final sensor = widget.temperatureSensor;
    if (sensor == null) return;

    _configureSensorForStreaming(sensor, targetFrequencyHz: 5);

    _temperatureSubscription = sensor.sensorStream.listen((data) {
      final celsius = _extractTemperature(sensor, data);
      if (celsius == null) return;
      if (mounted) {
        setState(() => _measuredTemperature = celsius);
      }
      _controller.onSample(celsius);
    });
  }

  /// Copies the config pattern from HeartTrackerPage: enable streaming mode,
  /// pick the closest frequency option, apply it.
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

  double? _extractTemperature(Sensor sensor, SensorValue data) {
    final List<double>? values = switch (data) {
      SensorDoubleValue v => v.values,
      SensorIntValue v =>
        v.values.map((e) => e.toDouble()).toList(growable: false),
      _ => null,
    };
    if (values == null || values.isEmpty) return null;

    int index = 0;
    for (var i = 0; i < sensor.axisNames.length; i++) {
      final axis = sensor.axisNames[i].toLowerCase();
      if (axis.contains('temp')) {
        index = i;
        break;
      }
    }
    if (index >= values.length) return null;
    final celsius = values[index];
    return celsius.isFinite ? celsius : null;
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    _temperatureSubscription?.cancel();
    _controller.removeListener(_onControllerChanged);
    _controller.emergencyOff();
    unawaited(_applyHeatingEffort(false)); // LED sicher aus
    unawaited(widget.sensorConfigProvider.turnOffAllSensors());
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.temperatureSensor == null) {
      return Scaffold(
        appBar: AppNavigationBar(title: const Text('Ear Warmer')),
        body: const Center(
          child: Text('No optical temperature sensor found on this wearable'),
        ),
      );
    }

    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppNavigationBar(title: const Text('Ear Warmer')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _measuredTemperature == null
                    ? '--.- °C'
                    : '${_measuredTemperature!.toStringAsFixed(1)} °C',
                style: theme.textTheme.displaySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Gemessene Ohr-Temperatur',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              Text(
                'Ziel: ${_controller.targetTemperature.toStringAsFixed(1)} °C',
                style: theme.textTheme.titleMedium,
              ),
              Slider(
                value: _controller.targetTemperature,
                min: 30,
                max: 39,
                divisions: 16,
                label: '${_controller.targetTemperature.toStringAsFixed(1)} °C',
                onChanged: _controller.setTarget,
              ),
              const SizedBox(height: 8),
              Text(
                _controller.isHeating
                    ? '🔥 Heizen aktiv'
                    : _controller.stopReason ?? 'Bereit',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _controller.userEnabled
                    ? _controller.stop
                    : _controller.start,
                icon: const Icon(Icons.local_fire_department),
                label: Text(
                  _controller.userEnabled ? 'Stoppen' : 'Wärmen starten',
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Nur ein Gag – keine medizinische Anwendung. '
                'Heizen erfolgt über die LED-Abwärme, Limit 40 °C.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
