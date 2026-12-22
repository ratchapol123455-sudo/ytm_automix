import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../features/audio_source/data/datasources/youtube_webview_extractor.dart';
import '../../features/audio_source/data/repositories/proxy_audio_source_repository.dart';
import '../../features/audio_source/data/repositories/youtube_audio_source_repository.dart';
import '../../features/audio_source/domain/entities/track.dart';
import '../../features/audio_source/domain/repositories/audio_source_repository.dart';
import '../../features/cue_points/data/datasources/lrclib_datasource.dart';
import '../../features/cue_points/data/datasources/sponsorblock_datasource.dart';
import '../../features/cue_points/data/repositories/cue_point_resolver_impl.dart';
import '../../features/cue_points/domain/repositories/cue_point_resolver.dart';
import '../../features/history/data/repositories/shared_prefs_history_storage.dart';
import '../../features/history/domain/entities/history_entry.dart';
import '../../features/history/domain/services/recommendation_scorer.dart';
import '../../features/library/data/repositories/shared_prefs_auth_storage.dart';
import '../../features/library/data/repositories/youtube_library_repository.dart';
import '../../features/library/domain/entities/youtube_auth_state.dart';
import '../../features/playback/data/audio/dual_deck_audio_engine.dart';
import '../../features/playback/domain/entities/deck_state.dart';
import '../../features/playback/domain/entities/playback_snapshot.dart';
import '../../features/settings/domain/entities/automix_settings.dart';
import '../../features/settings/domain/repositories/settings_repository.dart';

/// ตั้งค่า --dart-define=AUDIO_PROXY_BASE_URL=https://your-fastapi-host เพื่อสลับเป็น Backend Proxy
const String kAudioProxyBaseUrl =
    String.fromEnvironment('AUDIO_PROXY_BASE_URL');

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final webViewAudioExtractorProvider =
    Provider<YouTubeWebViewExtractor?>((ref) => null);

final audioSourceRepositoryProvider = Provider<AudioSourceRepository>((ref) {
  if (kAudioProxyBaseUrl.isNotEmpty) {
    return ProxyAudioSourceRepository(
      baseUrl: kAudioProxyBaseUrl,
      client: ref.watch(httpClientProvider),
    );
  }
  final repo = YouTubeAudioSourceRepository(
    httpClient: ref.watch(httpClientProvider),
    webViewExtractor: ref.watch(webViewAudioExtractorProvider),
  );
  ref.onDispose(repo.dispose);
  return repo;
});

final cuePointResolverProvider = Provider<CuePointResolver>((ref) {
  final client = ref.watch(httpClientProvider);
  return CuePointResolverImpl(
    lrcLibDataSource: LrcLibDataSource(client: client),
    sponsorBlockDataSource: SponsorBlockDataSource(client: client),
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  throw UnimplementedError('settingsRepositoryProvider must be overridden');
});

final authStorageProvider = Provider<SharedPrefsAuthStorage>((ref) {
  throw UnimplementedError('authStorageProvider must be overridden');
});

final historyStorageProvider = Provider<SharedPrefsHistoryStorage>((ref) {
  throw UnimplementedError('historyStorageProvider must be overridden');
});

final youtubeLibraryRepositoryProvider =
    Provider<YouTubeLibraryRepository>((ref) {
  return YouTubeLibraryRepository(client: ref.watch(httpClientProvider));
});

final dualDeckEngineProvider = Provider<DualDeckAudioEngine>((ref) {
  throw UnimplementedError('dualDeckEngineProvider must be overridden');
});

final playbackSnapshotProvider = StreamProvider<PlaybackSnapshot>((ref) async* {
  final engine = ref.watch(dualDeckEngineProvider);
  yield engine.currentSnapshot;
  yield* engine.snapshotStream;
});

class SettingsNotifier extends Notifier<AutoMixSettings> {
  @override
  AutoMixSettings build() => ref.watch(settingsRepositoryProvider).load();

  Future<void> update(AutoMixSettings updated) async {
    state = updated;
    await ref.read(settingsRepositoryProvider).save(updated);
    ref.read(dualDeckEngineProvider).updateSettings(updated);
  }
}

final settingsProvider =
    NotifierProvider<SettingsNotifier, AutoMixSettings>(SettingsNotifier.new);

class HistoryNotifier extends Notifier<HistoryState> {
  static const RecommendationScorer _scorer = RecommendationScorer();

  String? _lastRecordedVideoId;
  String? _lastRadioSeedVideoId;
  bool _radioFetching = false;

  @override
  HistoryState build() {
    final initial = ref.watch(historyStorageProvider).load();
    final engine = ref.watch(dualDeckEngineProvider);
    final sub = engine.snapshotStream.listen(_onSnapshot);
    ref.onDispose(sub.cancel);
    return initial;
  }

  void _onSnapshot(PlaybackSnapshot snap) {
    final track = snap.currentTrack;
    if (track == null) return;

    final activeState = snap.stateOf(snap.activeDeckId);
    if ((activeState == DeckState.active || snap.isPlaying) &&
        _lastRecordedVideoId != track.videoId) {
      _lastRecordedVideoId = track.videoId;
      unawaited(recordPlay(track));
    }

    if (state.autoplayRadioEnabled &&
        activeState == DeckState.active &&
        snap.nextTrack == null &&
        !_radioFetching &&
        _lastRadioSeedVideoId != track.videoId) {
      _lastRadioSeedVideoId = track.videoId;
      unawaited(appendRadioTracks(track));
    }
  }

  Future<void> recordSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    final updated = <String>[
      trimmed,
      ...state.searchHistory.where((q) => q != trimmed),
    ].take(30).toList(growable: false);
    state = state.copyWith(searchHistory: updated);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> removeSearch(String query) async {
    final updated =
        state.searchHistory.where((q) => q != query).toList(growable: false);
    state = state.copyWith(searchHistory: updated);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> clearSearchHistory() async {
    state = state.copyWith(searchHistory: const <String>[]);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> recordPlay(Track track) async {
    final now = DateTime.now().toUtc();
    final existingIndex =
        state.playHistory.indexWhere((e) => e.track.videoId == track.videoId);
    final nextEntry = existingIndex >= 0
        ? state.playHistory[existingIndex].copyWith(
            track: track,
            playCount: state.playHistory[existingIndex].playCount + 1,
            lastPlayedAt: now,
          )
        : PlayHistoryEntry(track: track, playCount: 1, lastPlayedAt: now);

    final updated = <PlayHistoryEntry>[
      nextEntry,
      ...state.playHistory.where((e) => e.track.videoId != track.videoId),
    ].take(100).toList(growable: false);

    state = state.copyWith(playHistory: updated);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> clearPlayHistory() async {
    _lastRecordedVideoId = null;
    _lastRadioSeedVideoId = null;
    state = state.copyWith(playHistory: const <PlayHistoryEntry>[]);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> toggleLike(Track track) async {
    final exists = state.likedTracks.any((t) => t.videoId == track.videoId);
    final updated = exists
        ? state.likedTracks
            .where((t) => t.videoId != track.videoId)
            .toList(growable: false)
        : <Track>[track, ...state.likedTracks].take(200).toList(growable: false);
    state = state.copyWith(likedTracks: updated);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<void> setAutoplayRadio(bool enabled) async {
    state = state.copyWith(autoplayRadioEnabled: enabled);
    await ref.read(historyStorageProvider).save(state);
  }

  Future<int> appendRadioTracks(Track seedTrack) async {
    if (_radioFetching) return 0;
    _radioFetching = true;
    try {
      final repo = ref.read(audioSourceRepositoryProvider);
      final engine = ref.read(dualDeckEngineProvider);
      final raw = await repo.fetchRelatedTracks(seedTrack.videoId);
      final existingIds = engine.currentSnapshot.queue
          .map((t) => t.videoId)
          .toSet()
        ..add(seedTrack.videoId);

      final ranked = _scorer.rankCandidates(
        candidates: raw,
        history: state.playHistory,
        excludeVideoIds: existingIds,
        limit: 8,
      );
      for (final track in ranked) {
        engine.addToQueue(track);
      }
      return ranked.length;
    } catch (_) {
      return 0;
    } finally {
      _radioFetching = false;
    }
  }
}

final historyProvider =
    NotifierProvider<HistoryNotifier, HistoryState>(HistoryNotifier.new);

class RecommendationsNotifier extends Notifier<AsyncValue<List<Track>>> {
  static const RecommendationScorer _scorer = RecommendationScorer();

  @override
  AsyncValue<List<Track>> build() => const AsyncData<List<Track>>(<Track>[]);

  Future<void> refresh() async {
    final history = ref.read(historyProvider).playHistory;
    if (history.isEmpty) {
      state = const AsyncData<List<Track>>(<Track>[]);
      return;
    }
    state = const AsyncLoading<List<Track>>();
    state = await AsyncValue.guard(() async {
      final repo = ref.read(audioSourceRepositoryProvider);
      final topSeeds = _scorer
          .rankMostPlayed(history, limit: 2)
          .map((e) => e.track)
          .toList(growable: false);

      final candidates = <Track>[];
      for (final seed in topSeeds) {
        try {
          final related = await repo.fetchRelatedTracks(seed.videoId);
          candidates.addAll(related);
        } catch (_) {
          // Continue with remaining seeds if one fails.
        }
      }

      return _scorer.rankCandidates(
        candidates: candidates,
        history: history,
        limit: 15,
      );
    });
  }
}

final recommendationsProvider =
    NotifierProvider<RecommendationsNotifier, AsyncValue<List<Track>>>(
  RecommendationsNotifier.new,
);

class YouTubeAuthNotifier extends Notifier<YouTubeAuthState> {
  @override
  YouTubeAuthState build() => ref.watch(authStorageProvider).load();

  Future<void> signInWithState(YouTubeAuthState authState) async {
    final repo = ref.read(youtubeLibraryRepositoryProvider);
    final channel = await repo.fetchMyChannel(authState.accessToken!);
    final enriched = authState.copyWith(
      channelTitle: channel.title,
      channelAvatarUrl: channel.avatarUrl,
    );
    state = enriched;
    await ref.read(authStorageProvider).save(enriched);
  }

  Future<void> signInWithAccessToken(String accessToken) async {
    final trimmed = accessToken.trim();
    final repo = ref.read(youtubeLibraryRepositoryProvider);
    final channel = await repo.fetchMyChannel(trimmed);
    final next = state.copyWith(
      accessToken: trimmed,
      channelTitle: channel.title,
      channelAvatarUrl: channel.avatarUrl,
    );
    state = next;
    await ref.read(authStorageProvider).save(next);
  }

  Future<String> getValidAccessToken() async {
    var current = state;
    if (!current.isSignedIn) {
      throw StateError('ยังไม่ได้เชื่อมต่อบัญชี Google');
    }
    if (current.isExpired() && current.refreshToken != null) {
      final refreshed = await ref
          .read(youtubeLibraryRepositoryProvider)
          .refreshAccessToken(current);
      state = refreshed;
      await ref.read(authStorageProvider).save(refreshed);
      current = refreshed;
    }
    return current.accessToken!;
  }

  Future<void> signOut() async {
    await ref.read(authStorageProvider).clear();
    state = YouTubeAuthState(
      clientId: state.clientId,
      clientSecret: state.clientSecret,
    );
  }
}

final youtubeAuthProvider =
    NotifierProvider<YouTubeAuthNotifier, YouTubeAuthState>(
  YouTubeAuthNotifier.new,
);

class SearchNotifier extends Notifier<AsyncValue<List<Track>>> {
  @override
  AsyncValue<List<Track>> build() => const AsyncData<List<Track>>(<Track>[]);

  Future<void> search(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      state = const AsyncData<List<Track>>(<Track>[]);
      return;
    }
    state = const AsyncLoading<List<Track>>();
    state = await AsyncValue.guard(
      () => ref.read(audioSourceRepositoryProvider).searchTracks(trimmed),
    );
  }
}

final searchResultsProvider =
    NotifierProvider<SearchNotifier, AsyncValue<List<Track>>>(
  SearchNotifier.new,
);