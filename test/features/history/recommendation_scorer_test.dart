import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_automix/features/audio_source/domain/entities/track.dart';
import 'package:ytm_automix/features/history/domain/entities/history_entry.dart';
import 'package:ytm_automix/features/history/domain/services/recommendation_scorer.dart';

void main() {
  const scorer = RecommendationScorer();
  final now = DateTime.utc(2026, 12, 23, 12);

  Track makeTrack(String id, String artist) => Track(
        videoId: id,
        title: 'Title $id',
        artist: artist,
        duration: const Duration(minutes: 3),
      );

  test('PlayHistoryEntry serializes and deserializes cleanly', () {
    final entry = PlayHistoryEntry(
      track: makeTrack('v1', 'Artist A'),
      playCount: 7,
      lastPlayedAt: now,
    );
    final restored = PlayHistoryEntry.fromJson(entry.toJson());
    expect(restored, isNotNull);
    expect(restored!.track.videoId, 'v1');
    expect(restored.playCount, 7);
    expect(restored.lastPlayedAt, now);
  });

  test('rankMostPlayed favors recent frequently played tracks over stale ones', () {
    final recentHigh = PlayHistoryEntry(
      track: makeTrack('recent', 'Artist A'),
      playCount: 5,
      lastPlayedAt: now.subtract(const Duration(hours: 2)),
    );
    final oldHigh = PlayHistoryEntry(
      track: makeTrack('old', 'Artist B'),
      playCount: 5,
      lastPlayedAt: now.subtract(const Duration(days: 30)),
    );

    final ranked = scorer.rankMostPlayed(<PlayHistoryEntry>[oldHigh, recentHigh], now: now);
    expect(ranked.first.track.videoId, 'recent');
  });

  test('rankCandidates excludes recent plays, boosts preferred artists, and diversifies consecutive artists', () {
    final history = <PlayHistoryEntry>[
      PlayHistoryEntry(
        track: makeTrack('played1', 'FavArtist'),
        playCount: 10,
        lastPlayedAt: now.subtract(const Duration(minutes: 10)),
      ),
    ];

    final candidates = <Track>[
      makeTrack('played1', 'FavArtist'),
      makeTrack('c1', 'FavArtist'),
      makeTrack('c2', 'FavArtist'),
      makeTrack('c3', 'OtherArtist'),
    ];

    final ranked = scorer.rankCandidates(
      candidates: candidates,
      history: history,
      now: now,
    );

    expect(ranked.map((t) => t.videoId), isNot(contains('played1')));
    expect(ranked.length, 3);
    expect(ranked[0].artist, 'FavArtist');
    // Diversity pass puts OtherArtist between the two FavArtist songs
    expect(ranked[1].artist, 'OtherArtist');
    expect(ranked[2].artist, 'FavArtist');
  });
}
