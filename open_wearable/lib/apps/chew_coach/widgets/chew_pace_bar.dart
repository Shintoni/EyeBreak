import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Horizontaler Balken für das Kautempo (Kauschläge pro Minute).
///
/// Der Balken füllt sich anteilig bis zum aktuellen Wert. Die Füllung trägt
/// einen kontinuierlichen Farbverlauf ("Sonnenuntergang"):
/// Gelb (zu langsam) -> Gelbgrün -> Grün (guter Bereich) -> Orange -> Rot.
/// Transparente Messstriche liegen auf dem Balken; die Zonengrenzen
/// ([slowLimit] und [fastLimit]) sind gestrichelt und darunter beschriftet.
///
/// Zones: < [slowLimit] too slow, [slowLimit]..[fastLimit] good, above too fast.
class ChewPaceBar extends StatelessWidget {
  const ChewPaceBar({
    super.key,
    required this.chewsPerMinute,
    required this.isChewing,
  });

  final double chewsPerMinute;
  final bool isChewing;

  static const double maxRate = 120;
  static const double slowLimit = 35;
  static const double fastLimit = 70;

  // Farbverlauf als Stops (rate, r, g, b): Gelb bleibt stabil und kippt erst
  // kurz vor dem guten Bereich ins Gelbgrün; ab [fastLimit] geht es zügig
  // Richtung Orange/Rot.
  static const List<(double, int, int, int)> _stops = [
    (0, 235, 185, 55), // gelb (zu langsam)
    (20, 228, 190, 62), // noch gelb
    (35, 150, 190, 80), // gelbgrün (Annäherung an den guten Bereich)
    (50, 46, 158, 91), // grün (guter Bereich)
    (70, 46, 158, 91), // grün (noch gut)
    (78, 230, 125, 50), // orange (kurz über der Grenze)
    (95, 214, 69, 69), // rot
    (120, 200, 50, 50), // sattes rot (viel zu schnell)
  ];

  /// Farbe, die zu einem Tempo gehört – auch für Zahl und Zonen-Text nutzbar.
  static Color colorAt(double rate) {
    final r = rate.clamp(0.0, maxRate);
    for (var i = 0; i < _stops.length - 1; i++) {
      final (r1, cr1, cg1, cb1) = _stops[i];
      final (r2, cr2, cg2, cb2) = _stops[i + 1];
      if (r <= r2) {
        final t = (r - r1) / (r2 - r1);
        return Color.fromARGB(
          255,
          _lerp(cr1, cr2, t),
          _lerp(cg1, cg2, t),
          _lerp(cb1, cb2, t),
        );
      }
    }
    return const Color.fromARGB(255, 200, 50, 50);
  }

  static int _lerp(int a, int b, double t) => (a + (b - a) * t).round();

  // Feste Label-Farben, abgelesen an Referenzpunkten im Verlauf.
  static Color get slowColor => colorAt(15);
  static Color get goodColor => colorAt(60);
  static Color get fastColor => colorAt(100);

  /// Text zum aktuellen Tempo ('' solange nicht gekaut wird).
  String paceLabel() {
    if (!isChewing) return '';
    if (chewsPerMinute < slowLimit) return 'zu langsam';
    if (chewsPerMinute > fastLimit) return 'zu schnell';
    return 'gut';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = chewsPerMinute.clamp(0.0, maxRate);
    final color =
        isChewing ? colorAt(value) : theme.colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              isChewing ? value.toStringAsFixed(0) : '–',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(width: 8),
            Text('Kauschläge / min', style: theme.textTheme.bodySmall),
            const SizedBox(width: 8),
            Text(
              paceLabel(),
              style: theme.textTheme.labelLarge?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 26,
          width: double.infinity,
          child: CustomPaint(
            painter: _PaceBarPainter(
              value: value,
              trackColor: theme.colorScheme.surfaceContainerHighest,
              tickColor: theme.colorScheme.onSurface.withValues(alpha: 0.14),
              boundaryColor:
                  theme.colorScheme.onSurface.withValues(alpha: 0.35),
            ),
          ),
        ),
        // Zahlen an den Zonengrenzen (gestrichelte Striche).
        SizedBox(
          height: 14,
          child: Stack(
            children: [
              _boundaryLabel(theme, slowLimit, slowLimit.round().toString()),
              _boundaryLabel(theme, fastLimit, fastLimit.round().toString()),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _ZoneLabel(
              'langsam',
              slowColor,
              isChewing && chewsPerMinute < slowLimit,
              theme.textTheme.labelSmall,
            ),
            _ZoneLabel(
              'gut',
              goodColor,
              isChewing &&
                  chewsPerMinute >= slowLimit &&
                  chewsPerMinute <= fastLimit,
              theme.textTheme.labelSmall,
            ),
            _ZoneLabel(
              'schnell',
              fastColor,
              isChewing && chewsPerMinute > fastLimit,
              theme.textTheme.labelSmall,
            ),
          ],
        ),
      ],
    );
  }

  /// Kleine Zahl unterhalb einer Zonengrenze, exakt an ihrer Position.
  Widget _boundaryLabel(ThemeData theme, double rate, String text) {
    return Positioned.fill(
      child: Align(
        alignment: Alignment(2 * rate / maxRate - 1, 0),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 9,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ZoneLabel extends StatelessWidget {
  const _ZoneLabel(this.text, this.color, this.active, this.style);

  final String text;
  final Color color;
  final bool active;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: style
          ?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          )
          ?.apply(color: color),
    );
  }
}

class _PaceBarPainter extends CustomPainter {
  _PaceBarPainter({
    required this.value,
    required this.trackColor,
    required this.tickColor,
    required this.boundaryColor,
  });

  final double value; // 0..maxRate
  final Color trackColor;
  final Color tickColor;
  final Color boundaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barHeight = 10.0;
    final barRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, size.height / 2 - barHeight / 2, size.width, barHeight),
      const Radius.circular(5),
    );

    double x(double rate) => size.width * (rate / ChewPaceBar.maxRate);

    // Track.
    canvas.drawRRect(barRect, Paint()..color = trackColor);

    // Gefüllter Teil bis zum aktuellen Wert, mit kontinuierlichem Verlauf.
    if (value > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, x(value), size.height));
      final fillPaint = Paint()
        ..shader = LinearGradient(
          colors: [
            for (final (_, r, g, b) in ChewPaceBar._stops)
              Color.fromARGB(255, r, g, b),
          ],
          stops: [
            for (final (rate, _, _, _) in ChewPaceBar._stops)
              rate / ChewPaceBar.maxRate,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
      canvas.drawRRect(barRect, fillPaint);
      canvas.restore();
    }

    // Dünne Skalenstriche alle 20/min (außer an den Zonengrenzen).
    final thin = Paint()
      ..color = tickColor
      ..strokeWidth = 1;
    for (final rate in const [20.0, 60.0, 100.0]) {
      canvas.drawLine(Offset(x(rate), 0), Offset(x(rate), size.height), thin);
    }

    // Gestrichelte Striche an den Zonengrenzen.
    final dashed = Paint()
      ..color = boundaryColor
      ..strokeWidth = 1;
    for (final rate in [ChewPaceBar.slowLimit, ChewPaceBar.fastLimit]) {
      _drawDashedLine(canvas, x(rate), size.height, dashed);
    }
  }

  void _drawDashedLine(Canvas canvas, double x, double height, Paint paint) {
    const dash = 3.0;
    const gap = 3.0;
    double y = 0;
    while (y < height) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, math.min(y + dash, height)),
        paint,
      );
      y += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _PaceBarPainter old) =>
      old.value != value ||
      old.trackColor != trackColor ||
      old.tickColor != tickColor ||
      old.boundaryColor != boundaryColor;
}
