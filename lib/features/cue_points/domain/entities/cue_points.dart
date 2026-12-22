import 'skip_segment.dart';

enum CueSource {
  lrclib,
  lrclibWithSponsorBlock,
  sponsorBlockOnly,
  instrumentalFallback,
  fallback,
}

class LyricLine {
  const LyricLine({
    required this.timestamp,
    required this.text,
  });

  final Duration timestamp;
  final String text;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is LyricLine &&
        other.timestamp == timestamp &&
        other.text == text;
  }

  @override
  int get hashCode => Object.hash(timestamp, text);
}

class CuePoints {
  const CuePoints({
    this.vocalStart,
    this.vocalEnd,
    this.outroStart,
    this.skipSegments = const <SkipSegment>[],
    this.lyrics = const <LyricLine>[],
    required this.source,
  });

  final Duration? vocalStart;
  final Duration? vocalEnd;
  final Duration? outroStart;
  final List<SkipSegment> skipSegments;
  final List<LyricLine> lyrics;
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
    List<LyricLine>? lyrics,
    CueSource? source,
  }) {
    return CuePoints(
      vocalStart: clearVocalStart ? null : (vocalStart ?? this.vocalStart),
      vocalEnd: clearVocalEnd ? null : (vocalEnd ?? this.vocalEnd),
      outroStart: clearOutroStart ? null : (outroStart ?? this.outroStart),
      skipSegments: skipSegments ?? this.skipSegments,
      lyrics: lyrics ?? this.lyrics,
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
        other.skipSegments.length != skipSegments.length ||
        other.lyrics.length != lyrics.length) {
      return false;
    }
    for (var i = 0; i < skipSegments.length; i++) {
      if (other.skipSegments[i] != skipSegments[i]) return false;
    }
    for (var i = 0; i < lyrics.length; i++) {
      if (other.lyrics[i] != lyrics[i]) return false;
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
        Object.hashAll(lyrics),
      );

  @override
  String toString() => 'CuePoints('
      'vocalStart: $vocalStart, '
      'vocalEnd: $vocalEnd, '
      'outroStart: $outroStart, '
      'skipSegments: $skipSegments, '
      'lyrics: ${lyrics.length}, '
      'source: $source)';
}
