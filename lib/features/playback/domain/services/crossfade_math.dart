import 'dart:math' as math;

class EqualPowerGain {
  const EqualPowerGain({
    required this.progress,
    required this.gainOut,
    required this.gainIn,
  });

  final double progress;
  final double gainOut;
  final double gainIn;
}

class CrossfadePlan {
  const CrossfadePlan({
    required this.triggerPoint,
    required this.preBufferPoint,
    required this.rampDuration,
  });

  final Duration triggerPoint;
  final Duration preBufferPoint;
  final Duration rampDuration;
}

class CrossfadeMath {
  const CrossfadeMath();

  static const Duration fallbackTailWindow = Duration(seconds: 8);
  static const Duration defaultPreBufferLead = Duration(seconds: 20);
  static const Duration manualNextFadeDuration = Duration(milliseconds: 1500);

  static CrossfadePlan computePlan({
    required Duration duration,
    required Duration fadeDuration,
    required bool outroTrimEnabled,
    required bool hasCueData,
    Duration? outroStart,
    Duration preBufferLead = defaultPreBufferLead,
  }) {
    if (duration <= Duration.zero) {
      return const CrossfadePlan(
        triggerPoint: Duration.zero,
        preBufferPoint: Duration.zero,
        rampDuration: Duration.zero,
      );
    }

    Duration rawTrigger;
    if (!hasCueData) {
      rawTrigger = duration - fallbackTailWindow;
    } else if (outroTrimEnabled && outroStart != null) {
      final standard = duration - fadeDuration;
      rawTrigger = outroStart < standard ? outroStart : standard;
    } else {
      rawTrigger = duration - fadeDuration;
    }

    final triggerPoint = _clampDuration(rawTrigger, Duration.zero, duration);
    final remaining = duration - triggerPoint;
    final targetFade = hasCueData ? fadeDuration : fallbackTailWindow;
    final rampDuration = remaining < targetFade ? remaining : targetFade;
    final preBufferPoint = _clampDuration(
      triggerPoint - preBufferLead,
      Duration.zero,
      triggerPoint,
    );

    return CrossfadePlan(
      triggerPoint: triggerPoint,
      preBufferPoint: preBufferPoint,
      rampDuration: rampDuration,
    );
  }

  static Duration computeSeekPoint({
    required Duration? vocalStart,
    required Duration leadIn,
  }) {
    final shifted = (vocalStart ?? Duration.zero) - leadIn;
    return shifted < Duration.zero ? Duration.zero : shifted;
  }

  static EqualPowerGain computeEqualPowerGain({
    required Duration elapsed,
    required Duration rampDuration,
  }) {
    if (rampDuration <= Duration.zero) {
      return const EqualPowerGain(progress: 1.0, gainOut: 0.0, gainIn: 1.0);
    }
    final p = (elapsed.inMicroseconds / rampDuration.inMicroseconds)
        .clamp(0.0, 1.0);
    final angle = p * (math.pi / 2.0);
    return EqualPowerGain(
      progress: p,
      gainOut: math.cos(angle).clamp(0.0, 1.0),
      gainIn: math.sin(angle).clamp(0.0, 1.0),
    );
  }

  static Duration _clampDuration(Duration value, Duration min, Duration max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}