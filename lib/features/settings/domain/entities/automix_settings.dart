enum AudioQuality {
  low('ต่ำ (ประหยัดเน็ต)', '~48–64 kbps'),
  normal('ปกติ', '~128 kbps'),
  high('สูง', '~160–256 kbps'),
  highest('สูงสุด (แนะนำ)', 'บิตเรตสูงสุดที่มี');

  const AudioQuality(this.label, this.subtitle);

  final String label;
  final String subtitle;

  static AudioQuality fromName(String? raw) {
    for (final q in AudioQuality.values) {
      if (q.name == raw) return q;
    }
    return AudioQuality.highest;
  }
}

class AutoMixSettings {
  const AutoMixSettings({
    this.enabled = true,
    this.crossfadeSeconds = 8.0,
    this.leadInSeconds = 1.5,
    this.outroTrimEnabled = true,
    this.audioQuality = AudioQuality.highest,
  });

  final bool enabled;
  final double crossfadeSeconds;
  final double leadInSeconds;
  final bool outroTrimEnabled;
  final AudioQuality audioQuality;

  Duration get fadeDuration =>
      Duration(milliseconds: (crossfadeSeconds.clamp(2.0, 10.0) * 1000).round());

  Duration get leadInDuration =>
      Duration(milliseconds: (leadInSeconds.clamp(0.0, 3.0) * 1000).round());

  AutoMixSettings copyWith({
    bool? enabled,
    double? crossfadeSeconds,
    double? leadInSeconds,
    bool? outroTrimEnabled,
    AudioQuality? audioQuality,
  }) {
    return AutoMixSettings(
      enabled: enabled ?? this.enabled,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      leadInSeconds: leadInSeconds ?? this.leadInSeconds,
      outroTrimEnabled: outroTrimEnabled ?? this.outroTrimEnabled,
      audioQuality: audioQuality ?? this.audioQuality,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AutoMixSettings &&
        other.enabled == enabled &&
        other.crossfadeSeconds == crossfadeSeconds &&
        other.leadInSeconds == leadInSeconds &&
        other.outroTrimEnabled == outroTrimEnabled &&
        other.audioQuality == audioQuality;
  }

  @override
  int get hashCode => Object.hash(
        enabled,
        crossfadeSeconds,
        leadInSeconds,
        outroTrimEnabled,
        audioQuality,
      );
}