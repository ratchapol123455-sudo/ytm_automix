class AutoMixSettings {
  const AutoMixSettings({
    this.enabled = true,
    this.crossfadeSeconds = 8.0,
    this.leadInSeconds = 1.5,
    this.outroTrimEnabled = true,
  });

  final bool enabled;
  final double crossfadeSeconds;
  final double leadInSeconds;
  final bool outroTrimEnabled;

  Duration get fadeDuration =>
      Duration(milliseconds: (crossfadeSeconds.clamp(2.0, 10.0) * 1000).round());

  Duration get leadInDuration =>
      Duration(milliseconds: (leadInSeconds.clamp(0.0, 3.0) * 1000).round());

  AutoMixSettings copyWith({
    bool? enabled,
    double? crossfadeSeconds,
    double? leadInSeconds,
    bool? outroTrimEnabled,
  }) {
    return AutoMixSettings(
      enabled: enabled ?? this.enabled,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      leadInSeconds: leadInSeconds ?? this.leadInSeconds,
      outroTrimEnabled: outroTrimEnabled ?? this.outroTrimEnabled,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AutoMixSettings &&
        other.enabled == enabled &&
        other.crossfadeSeconds == crossfadeSeconds &&
        other.leadInSeconds == leadInSeconds &&
        other.outroTrimEnabled == outroTrimEnabled;
  }

  @override
  int get hashCode =>
      Object.hash(enabled, crossfadeSeconds, leadInSeconds, outroTrimEnabled);
}