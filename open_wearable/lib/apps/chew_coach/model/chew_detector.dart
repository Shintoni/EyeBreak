import 'dart:math' as math;

/// Snapshot of the detector state for the UI.
class ChewState {
  final bool isChewing;
  final int chews;
  final double chewsPerMinute;

  const ChewState({
    required this.isChewing,
    required this.chews,
    required this.chewsPerMinute,
  });

  static const idle = ChewState(isChewing: false, chews: 0, chewsPerMinute: 0);
}

/// Heuristic chewing detector for the bone-conduction accelerometer
/// (800 Hz, raw LSB, gravity already removed by the view).
///
/// Pipeline: 10 Hz envelope → adaptive peak threshold → refractory time →
/// rate check (peaks per 5 s) → regularity check (interval variance).
///
/// Reference measurements (10 s per phase):
///   rest:    median  132 | p95  460 | max 1425
///   chewing: median  771 | p95 2942 | max 5347
///   speech:  median  367 | p95 1992 | max 3715
class ChewDetector {
  /// Envelope resolution: 800 Hz * 0.1 s.
  static const int samplesPerBin = 80;
  static const double binSeconds = 0.1;

  /// Never detect peaks below this (LSB above baseline) – above rest max.
  static const double minPeakThreshold = 1000.0;

  /// Peak threshold = noiseFactor * median of the last window.
  static const double noiseFactor = 2.0;

  /// Minimum distance between two peaks (s).
  static const double refractorySeconds = 0.4;

  /// Sliding window (s) and peaks needed inside it for "chewing".
  static const double windowSeconds = 5.0;
  static const int minPeaksForChewing = 4;

  /// Interval variation allowed for a rhythmic pattern (0.35 = ±35 %).
  static const double maxIntervalVariation = 0.4;

  final List<double> _bins = []; // envelope values, 10 Hz
  final List<double> _recentPeaks = []; // peak timestamps, last 60 s
  final List<double> _peakIntervals = []; // spacing of the last peaks (s)

  double _binMax = 0;
  int _binCount = 0;
  double _now = 0;
  double _lastPeakTime = -100;
  int _chewsTotal = 0;

  ChewState get state => ChewState(
        isChewing: _isChewing,
        chews: _chewsTotal,
        chewsPerMinute: _chewsPerMinute,
      );

  /// Feed one amplitude sample (800 Hz).
  void addSample(double amplitude) {
    if (amplitude > _binMax) _binMax = amplitude;
    _binCount++;
    if (_binCount < samplesPerBin) return;

    final value = _binMax; // one envelope value per 0.1 s
    _binMax = 0;
    _binCount = 0;
    _processBin(value);
  }

  void _processBin(double value) {
    final t = _now;
    _now += binSeconds;

    _bins.add(value);
    final maxBins = (windowSeconds / binSeconds).round();
    while (_bins.length > maxBins) {
      _bins.removeAt(0);
    }

    if (value > _peakThreshold() && t - _lastPeakTime >= refractorySeconds) {
      _registerPeak(t);
    }

    _recentPeaks.removeWhere((p) => _now - p > 60.0);
  }

  /// Adaptive threshold: above the noise floor, never below [minPeakThreshold]
  /// so rest outliers cannot trigger.
  double _peakThreshold() {
    if (_bins.isEmpty) return minPeakThreshold;
    final sorted = [..._bins]..sort();
    final noise = sorted[sorted.length ~/ 2];
    return math.max(minPeakThreshold, noise * noiseFactor);
  }

  void _registerPeak(double t) {
    final dt = t - _lastPeakTime;
    if (dt > 0 && dt <= windowSeconds) {
      _peakIntervals.add(dt);
      if (_peakIntervals.length > 6) _peakIntervals.removeAt(0);
    }
    _lastPeakTime = t;
    _chewsTotal++;
    _recentPeaks.add(t);
  }

  /// Chewing = enough peaks in the window **and** regular spacing
  /// (chewing is rhythmic, head movements are not).
  bool get _isChewing {
    final recent = _recentPeaks.where((t) => _now - t <= windowSeconds).length;
    if (recent < minPeaksForChewing || _peakIntervals.length < 2) return false;

    final mean = _peakIntervals.reduce((a, b) => a + b) / _peakIntervals.length;
    if (mean <= 0) return false;
    final variance = _peakIntervals
            .map((v) => (v - mean) * (v - mean))
            .reduce((a, b) => a + b) /
        _peakIntervals.length;
    return math.sqrt(variance) / mean < maxIntervalVariation;
  }

  /// Rate from the spacing of recent peaks – immediate value, not a 60 s ramp.
  double get _chewsPerMinute {
    final recent = _recentPeaks.where((t) => _now - t <= 20.0).toList();
    if (recent.length < 2) return 0;
    final span = recent.last - recent.first;
    if (span <= 0) return 0;
    return (recent.length - 1) / span * 60.0;
  }

  void reset() {
    _bins.clear();
    _recentPeaks.clear();
    _peakIntervals.clear();
    _binMax = 0;
    _binCount = 0;
    _now = 0;
    _lastPeakTime = -100;
    _chewsTotal = 0;
  }
}
