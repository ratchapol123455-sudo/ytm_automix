import 'dart:math' as math;

import '../../../audio_source/domain/entities/track.dart';
import '../entities/history_entry.dart';

/// Pure-Dart YouTube-style personalization & diversity scorer.
/// Combines play frequency, 7-day half-life recency decay, artist affinity,
/// and anti-repetition diversity reordering.
class RecommendationScorer {
  const RecommendationScorer({this.halfLifeDays = 7.0});

  final double halfLifeDays;

  double computeEntryAffinity(PlayHistoryEntry entry, {DateTime? now}) {
    final current = (now ?? DateTime.now()).toUtc();
    final ageHours = current
        .difference(entry.lastPlayedAt.toUtc())
        .inMinutes
        .clamp(0, 365 * 24 * 60) /
        60.0;
    final ageDays = ageHours / 24.0;
    final decay = math.exp(-math.ln2 * ageDays / halfLifeDays);
    final freq = math.log(1 + entry.playCount);
    return freq * (0.25 + 0.75 * decay);
  }

  List<PlayHistoryEntry> rankMostPlayed(
    List<PlayHistoryEntry> entries, {
    DateTime? now,
    int limit = 20,
  }) {
    final scored = entries
        .map((e) => (entry: e, score: computeEntryAffinity(e, now: now)))
        .toList();
    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).map((s) => s.entry).toList(growable: false);
  }

  List<Track> rankCandidates({
    required List<Track> candidates,
    required List<PlayHistoryEntry> history,
    Set<String> excludeVideoIds = const <String>{},
    DateTime? now,
    int limit = 20,
  }) {
    final artistAffinity = <String, double>{};
    final recentIds = <String>{...excludeVideoIds};

    for (var i = 0; i < history.length; i++) {
      final entry = history[i];
      final key = _normArtist(entry.track.artist);
      final score = computeEntryAffinity(entry, now: now);
      artistAffinity[key] = (artistAffinity[key] ?? 0.0) + score;
      if (i < 5) {
        recentIds.add(entry.track.videoId);
      }
    }

    final seen = <String>{};
    final scored = <({Track track, double score})>[];
    for (var i = 0; i < candidates.length; i++) {
      final track = candidates[i];
      if (!seen.add(track.videoId)) continue;
      if (recentIds.contains(track.videoId)) continue;

      // Preserve YouTube's own related-video rank while blending user artist affinity.
      final positionPrior = 1.0 / (1.0 + i * 0.15);
      final affinity = artistAffinity[_normArtist(track.artist)] ?? 0.0;
      scored.add((track: track, score: positionPrior + affinity * 0.6));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));

    // Diversity pass: avoid placing the exact same artist back-to-back when alternatives exist.
    final remaining = scored.map((e) => e.track).toList();
    final ordered = <Track>[];
    String? lastArtist;

    while (remaining.isNotEmpty && ordered.length < limit) {
      var pickIndex = 0;
      if (lastArtist != null) {
        final diverseIndex = remaining.indexWhere(
          (t) => _normArtist(t.artist) != lastArtist,
        );
        if (diverseIndex != -1) {
          pickIndex = diverseIndex;
        }
      }
      final picked = remaining.removeAt(pickIndex);
      ordered.add(picked);
      lastArtist = _normArtist(picked.artist);
    }

    return ordered;
  }

  String _normArtist(String artist) => artist.trim().toLowerCase();
}
