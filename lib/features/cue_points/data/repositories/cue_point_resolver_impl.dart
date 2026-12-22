import '../../domain/entities/cue_points.dart';
import '../../domain/entities/skip_segment.dart';
import '../../domain/repositories/cue_point_resolver.dart';
import '../../domain/services/lrc_parser.dart';
import '../../domain/services/title_normalizer.dart';
import '../datasources/lrclib_datasource.dart';
import '../datasources/sponsorblock_datasource.dart';
import '../dtos/lrclib_track_dto.dart';

class CuePointResolverImpl implements CuePointResolver {
  CuePointResolverImpl({
    required this.lrcLibDataSource,
    required this.sponsorBlockDataSource,
    this.titleNormalizer = const TitleNormalizer(),
    this.lrcParser = const LrcParser(),
    this.searchDurationTolerance = const Duration(seconds: 15),
    this.mvOffsetConfidenceTolerance = const Duration(seconds: 5),
  });

  final LrcLibDataSource lrcLibDataSource;
  final SponsorBlockDataSource sponsorBlockDataSource;
  final TitleNormalizer titleNormalizer;
  final LrcParser lrcParser;
  final Duration searchDurationTolerance;
  final Duration mvOffsetConfidenceTolerance;

  final Map<String, CuePoints> _cache = <String, CuePoints>{};

  @override
  void clearCache() => _cache.clear();

  @override
  Future<CuePoints> resolve(CueResolveRequest request) async {
    final cached = _cache[request.videoId];
    if (cached != null) return cached;

    final result = await _resolveUncached(request);
    _cache[request.videoId] = result;
    return result;
  }

  Future<CuePoints> _resolveUncached(CueResolveRequest request) async {
    final skipSegments = await _safeFetchSponsorBlock(request.videoId);

    final totalOfftopic = skipSegments.fold<Duration>(
      Duration.zero,
      (sum, segment) => sum + segment.duration,
    );
    final effectiveMusicDuration = request.duration > totalOfftopic
        ? request.duration - totalOfftopic
        : request.duration;

    final normalized = titleNormalizer.normalize(
      rawTitle: request.title,
      rawArtist: request.artist,
    );

    final lrcTrack = await _safeFetchLrcLib(
      trackName: normalized.trackName,
      artistName: normalized.artistName,
      albumName: request.album,
      targetDuration: effectiveMusicDuration,
    );

    if (lrcTrack == null) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: skipSegments.isNotEmpty
            ? CueSource.sponsorBlockOnly
            : CueSource.fallback,
      );
    }

    if (lrcTrack.instrumental) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: CueSource.instrumentalFallback,
      );
    }

    final parsed = lrcParser.parse(
      lrcTrack.syncedLyrics,
      tailPadding: request.tailPadding,
      trackDuration: lrcTrack.duration ?? effectiveMusicDuration,
    );

    if (parsed == null) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: skipSegments.isNotEmpty
            ? CueSource.sponsorBlockOnly
            : CueSource.fallback,
      );
    }

    if (skipSegments.isEmpty) {
      return CuePoints(
        vocalStart: parsed.vocalStart,
        vocalEnd: parsed.vocalEnd,
        outroStart: parsed.outroStart,
        skipSegments: const <SkipSegment>[],
        lyrics: parsed.lyrics,
        source: CueSource.lrclib,
      );
    }

    return _applyMvOffsetOrDiscardLrc(
      request: request,
      parsed: parsed,
      lrcDuration: lrcTrack.duration,
      effectiveMusicDuration: effectiveMusicDuration,
      skipSegments: skipSegments,
    );
  }

  Future<List<SkipSegment>> _safeFetchSponsorBlock(String videoId) async {
    try {
      return await sponsorBlockDataSource.getMusicOfftopicSegments(videoId);
    } catch (_) {
      return const <SkipSegment>[];
    }
  }

  Future<LrcLibTrackDto?> _safeFetchLrcLib({
    required String trackName,
    required String artistName,
    String? albumName,
    required Duration targetDuration,
  }) async {
    try {
      final exact = await lrcLibDataSource.getTrack(
        trackName: trackName,
        artistName: artistName,
        albumName: albumName,
        durationSeconds: targetDuration.inSeconds,
      );
      if (exact != null &&
          (exact.instrumental ||
              (exact.syncedLyrics != null &&
                  exact.syncedLyrics!.trim().isNotEmpty))) {
        return exact;
      }

      final candidates = await lrcLibDataSource.searchTracks(
        trackName: trackName,
        artistName: artistName,
      );
      return _pickBestSearchCandidate(candidates, targetDuration);
    } catch (_) {
      return null;
    }
  }

  LrcLibTrackDto? _pickBestSearchCandidate(
    List<LrcLibTrackDto> candidates,
    Duration targetDuration,
  ) {
    LrcLibTrackDto? bestSynced;
    Duration? bestSyncedDiff;
    LrcLibTrackDto? bestInstrumental;
    Duration? bestInstrumentalDiff;

    for (final candidate in candidates) {
      final candidateDuration = candidate.duration;
      if (candidateDuration == null) continue;

      final diff = (candidateDuration - targetDuration).abs();
      if (diff > searchDurationTolerance) continue;

      final hasSynced = candidate.syncedLyrics != null &&
          candidate.syncedLyrics!.trim().isNotEmpty;

      if (hasSynced && !candidate.instrumental) {
        if (bestSyncedDiff == null || diff < bestSyncedDiff) {
          bestSynced = candidate;
          bestSyncedDiff = diff;
        }
      } else if (candidate.instrumental) {
        if (bestInstrumentalDiff == null || diff < bestInstrumentalDiff) {
          bestInstrumental = candidate;
          bestInstrumentalDiff = diff;
        }
      }
    }

    return bestSynced ?? bestInstrumental;
  }

  CuePoints _applyMvOffsetOrDiscardLrc({
    required CueResolveRequest request,
    required ParsedLrcCues parsed,
    required Duration? lrcDuration,
    required Duration effectiveMusicDuration,
    required List<SkipSegment> skipSegments,
  }) {
    if (lrcDuration == null) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: CueSource.sponsorBlockOnly,
      );
    }

    final durationDiff = (effectiveMusicDuration - lrcDuration).abs();
    if (durationDiff > mvOffsetConfidenceTolerance) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: CueSource.sponsorBlockOnly,
      );
    }

    const boundaryThreshold = Duration(seconds: 5);
    const contiguousGap = Duration(seconds: 1);

    final introSegments = <SkipSegment>[];
    for (final seg in skipSegments) {
      if (introSegments.isEmpty) {
        if (seg.start <= boundaryThreshold) {
          introSegments.add(seg);
        } else {
          break;
        }
      } else if (seg.start <= introSegments.last.end + contiguousGap) {
        introSegments.add(seg);
      } else {
        break;
      }
    }

    final outroSegments = <SkipSegment>[];
    for (var i = skipSegments.length - 1; i >= introSegments.length; i--) {
      final seg = skipSegments[i];
      if (outroSegments.isEmpty) {
        if (request.duration - seg.end <= boundaryThreshold) {
          outroSegments.insert(0, seg);
        } else {
          break;
        }
      } else if (outroSegments.first.start <= seg.end + contiguousGap) {
        outroSegments.insert(0, seg);
      } else {
        break;
      }
    }

    final hasMidSongBreak =
        introSegments.length + outroSegments.length < skipSegments.length;
    if (hasMidSongBreak) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: CueSource.sponsorBlockOnly,
      );
    }

    final introOffset =
        introSegments.isEmpty ? Duration.zero : introSegments.last.end;

    final shiftedVocalStart = parsed.vocalStart + introOffset;
    var shiftedVocalEnd = parsed.vocalEnd + introOffset;
    var shiftedOutroStart = shiftedVocalEnd + request.tailPadding;

    final musicEndBoundary =
        outroSegments.isNotEmpty ? outroSegments.first.start : request.duration;

    if (shiftedVocalStart >= musicEndBoundary) {
      return _buildFallback(
        request: request,
        skipSegments: skipSegments,
        source: CueSource.sponsorBlockOnly,
      );
    }

    if (shiftedVocalEnd > musicEndBoundary) {
      shiftedVocalEnd = musicEndBoundary;
    }
    if (shiftedOutroStart > musicEndBoundary) {
      shiftedOutroStart = musicEndBoundary;
    }

    final shiftedLyrics = parsed.lyrics
        .map((l) => LyricLine(timestamp: l.timestamp + introOffset, text: l.text))
        .toList(growable: false);

    return CuePoints(
      vocalStart: shiftedVocalStart,
      vocalEnd: shiftedVocalEnd,
      outroStart: shiftedOutroStart,
      skipSegments: skipSegments,
      lyrics: shiftedLyrics,
      source: CueSource.lrclibWithSponsorBlock,
    );
  }

  CuePoints _buildFallback({
    required CueResolveRequest request,
    required List<SkipSegment> skipSegments,
    required CueSource source,
  }) {
    return CuePoints(
      vocalStart: request.defaultVocalStart,
      vocalEnd: null,
      outroStart: null,
      skipSegments: skipSegments,
      source: source,
    );
  }
}