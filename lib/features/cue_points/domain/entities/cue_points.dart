import 'skip_segment.dart';

enum CueSource {
  lrclib,
  lrclibWithSponsorBlock,
  sponsorBlockOnly,
  instrumentalFallback,
  fallback,
}

class CuePoints {
  const CuePoints({
    this.vocalStart,
    this.vocalEnd,
    this.outroStart,
    this.skipSegments = const <SkipSegment>[],
    required this.source,
  });

  final Duration? vocalStart;
  final Duration? vocalEnd;
  final Duration? outroStart;
  final List<SkipSegment> skipSegments;
  final CueSource source;

  bool get isFallback =>
      source == CueSource.fallback ||
      source == CueSource.instrumentalFallback ||
      source == CueSource.sponsorBlockOnly;

  bool get hasSyncedVocalCue =>
      source == CueSource.lrclib || source == CueSource.lrclibWithSponsorBlock;

  CuePoints copyWith({
    Duration? vocalStart,
    bool clearVocalStart = false,
    Duration? vocalEnd,
    bool clearVocalEnd = false,
    Duration? outroStart,
    bool clearOutroStart = false,
    List<SkipSegment>? skipSegments,
    CueSource? source,
  }) {
    return CuePoints(
      vocalStart: clearVocalStart ? null : (vocalStart ?? this.vocalStart),
      vocalEnd: clearVocalEnd ? null : (vocalEnd ?? this.vocalEnd),
      outroStart: clearOutroStart ? null : (outroStart ?? this.outroStart),
      skipSegments: skipSegments ?? this.skipSegments,
      source: source ?? this.source,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CuePoints) return false;
    if (other.vocalStart != vocalStart ||
        other.vocalEnd != vocalEnd ||
        other.outroStart != outroStart ||
        other.source != source ||
        other.skipSegments.length != skipSegments.length) {
      return false;
    }
    for (var i = 0; i < skipSegments.length; i++) {
      if (other.skipSegments[i] != skipSegments[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        vocalStart,
        vocalEnd,
        outroStart,
        source,
        Object.hashAll(skipSegments),
      );

  @override
  String toString() => 'CuePoints('
      'vocalStart: $vocalStart, '
      'vocalEnd: $vocalEnd, '
      'outroStart: $outroStart, '
      'skipSegments: $skipSegments, '
      'source: $source)';
}
