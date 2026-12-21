import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../features/audio_source/data/repositories/proxy_audio_source_repository.dart';
import '../../features/audio_source/data/repositories/youtube_audio_source_repository.dart';
import '../../features/audio_source/domain/entities/track.dart';
import '../../features/audio_source/domain/repositories/audio_source_repository.dart';
import '../../features/cue_points/data/datasources/lrclib_datasource.dart';
import '../../features/cue_points/data/datasources/sponsorblock_datasource.dart';
import '../../features/cue_points/data/repositories/cue_point_resolver_impl.dart';
import '../../features/cue_points/domain/repositories/cue_point_resolver.dart';
import '../../features/playback/data/audio/dual_deck_audio_engine.dart';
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

final audioSourceRepositoryProvider = Provider<AudioSourceRepository>((ref) {
  if (kAudioProxyBaseUrl.isNotEmpty) {
    return ProxyAudioSourceRepository(
      baseUrl: kAudioProxyBaseUrl,
      client: ref.watch(httpClientProvider),
    );
  }
  final repo = YouTubeAudioSourceRepository();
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