import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_automix/features/playback/domain/services/crossfade_math.dart';

void main() {
  group('CrossfadeMath.computePlan', () {
    test('outro trim ON uses min(outroStart, duration - fadeDuration)', () {
      final plan = CrossfadeMath.computePlan(
        duration: const Duration(seconds: 200),
        fadeDuration: const Duration(seconds: 8),
        outroTrimEnabled: true,
        hasCueData: true,
        outroStart: const Duration(seconds: 180),
      );
      expect(plan.triggerPoint, const Duration(seconds: 180));
      expect(plan.preBufferPoint, const Duration(seconds: 160));
      expect(plan.rampDuration, const Duration(seconds: 8));
    });

    test('outro trim OFF uses duration - fadeDuration', () {
      final plan = CrossfadeMath.computePlan(
        duration: const Duration(seconds: 200),
        fadeDuration: const Duration(seconds: 8),
        outroTrimEnabled: false,
        hasCueData: true,
        outroStart: const Duration(seconds: 170),
      );
      expect(plan.triggerPoint, const Duration(seconds: 192));
      expect(plan.rampDuration, const Duration(seconds: 8));
    });

    test('no cue data uses duration - 8s', () {
      final plan = CrossfadeMath.computePlan(
        duration: const Duration(seconds: 200),
        fadeDuration: const Duration(seconds: 10),
        outroTrimEnabled: true,
        hasCueData: false,
      );
      expect(plan.triggerPoint, const Duration(seconds: 192));
      expect(plan.rampDuration, const Duration(seconds: 8));
    });

    test('short track clamps triggerPoint to 0 and rampDuration to track duration', () {
      final plan = CrossfadeMath.computePlan(
        duration: const Duration(seconds: 5),
        fadeDuration: const Duration(seconds: 8),
        outroTrimEnabled: false,
        hasCueData: true,
      );
      expect(plan.triggerPoint, Duration.zero);
      expect(plan.preBufferPoint, Duration.zero);
      expect(plan.rampDuration, const Duration(seconds: 5));
    });
  });

  group('CrossfadeMath.computeSeekPoint & EqualPowerGain', () {
    test('seekPoint subtracts leadIn once and clamps at zero', () {
      expect(
        CrossfadeMath.computeSeekPoint(
          vocalStart: const Duration(seconds: 18),
          leadIn: const Duration(milliseconds: 1500),
        ),
        const Duration(milliseconds: 16500),
      );
      expect(
        CrossfadeMath.computeSeekPoint(
          vocalStart: const Duration(seconds: 1),
          leadIn: const Duration(seconds: 2),
        ),
        Duration.zero,
      );
    });

    test('equal-power gain satisfies cos^2 + sin^2 = 1 across ramp', () {
      const ramp = Duration(seconds: 8);
      final start = CrossfadeMath.computeEqualPowerGain(
        elapsed: Duration.zero,
        rampDuration: ramp,
      );
      final mid = CrossfadeMath.computeEqualPowerGain(
        elapsed: const Duration(seconds: 4),
        rampDuration: ramp,
      );
      final end = CrossfadeMath.computeEqualPowerGain(
        elapsed: const Duration(seconds: 8),
        rampDuration: ramp,
      );

      expect(start.gainOut, closeTo(1.0, 1e-6));
      expect(start.gainIn, closeTo(0.0, 1e-6));
      expect(mid.gainOut, closeTo(math.sqrt1_2, 1e-6));
      expect(mid.gainIn, closeTo(math.sqrt1_2, 1e-6));
      expect(end.gainOut, closeTo(0.0, 1e-6));
      expect(end.gainIn, closeTo(1.0, 1e-6));
    });
  });
}