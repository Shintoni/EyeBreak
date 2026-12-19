import 'package:flutter/foundation.dart';

/// Bang-bang temperature controller for the Ear Warmer app.
///
/// "Heating" is waste heat of the wearable's RGB LED. The OpenEarable has no
/// dedicated heating element and neither firmware nor hardware provide any
/// thermal protection, so all safety logic lives in this controller:
///  - hard temperature cap (device spec: 15–40 °C)
///  - hysteresis to avoid rapid LED switching
///  - watchdog: stop heating when no sensor sample arrives
///  - maximum continuous heating time (forced cool-down)
class EarWarmerController extends ChangeNotifier {
  double _targetTemperature;
  final double hysteresis;
  final double maxSafeTemperature;
  final Duration sampleTimeout;
  final Duration maxOnDuration;

  bool _userEnabled = false;
  bool _isHeating = false;
  DateTime? _heatingSince;
  DateTime? _lastSampleAt;
  String? _stopReason = 'Sichere Maximaltemperatur erreicht (39 °C)';

  EarWarmerController({
    double targetTemperature = 37.0,
    this.hysteresis = 0.5,
    this.maxSafeTemperature = 39.0,
    this.sampleTimeout = const Duration(seconds: 10),
    this.maxOnDuration = const Duration(minutes: 3),
  }) : _targetTemperature = targetTemperature;

  double get targetTemperature => _targetTemperature;
  bool get isHeating => _isHeating;
  bool get userEnabled => _userEnabled;
  String? get stopReason => _stopReason;

  void setTarget(double value) {
    _targetTemperature = value.clamp(30.0, maxSafeTemperature);
    notifyListeners();
  }

  void start() {
    _userEnabled = true;
    _stopReason = null;
    _lastSampleAt = DateTime.now();
    notifyListeners();
  }

  void stop() {
    _userEnabled = false;
    _stopReason = null;
    _setHeating(false);
    notifyListeners();
  }

  /// Feed a fresh temperature sample (°C) into the controller.
  void onSample(double celsius) {
    _lastSampleAt = DateTime.now();
    if (!celsius.isFinite || !_userEnabled) {
      _setHeating(false);
      notifyListeners();
      return;
    }

    if (celsius >= maxSafeTemperature) {
      _stopReason = 'Sichere Maximaltemperatur erreicht (40 °C)';
      _userEnabled = false;
      _setHeating(false);
    } else if (celsius <= _targetTemperature - hysteresis) {
      _setHeating(true);
    } else if (celsius >= _targetTemperature + hysteresis) {
      _setHeating(false);
    }
    notifyListeners();
  }

  /// Safety watchdog – call about once per second.
  void tick() {
    if (!_userEnabled) return;
    final now = DateTime.now();

    final last = _lastSampleAt;
    if (last == null || now.difference(last) > sampleTimeout) {
      _stopReason = 'Kein Temperatursignal – Heizung gestoppt';
      _userEnabled = false;
      _setHeating(false);
      notifyListeners();
      return;
    }

    final since = _heatingSince;
    if (_isHeating && since != null && now.difference(since) >= maxOnDuration) {
      _stopReason = 'Maximale Heizdauer erreicht – Abkühlpause';
      _userEnabled = false;
      _setHeating(false);
      notifyListeners();
    }
  }

  /// Immediate off without notifying – used on disconnect and in dispose().
  void emergencyOff() {
    _userEnabled = false;
    _setHeating(false);
  }

  void _setHeating(bool value) {
    if (_isHeating == value) return;
    _isHeating = value;
    _heatingSince = value ? DateTime.now() : null;
  }
}
