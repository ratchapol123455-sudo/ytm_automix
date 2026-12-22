import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/di/providers.dart';
import 'features/audio_source/data/datasources/youtube_webview_extractor.dart';
import 'features/audio_source/data/repositories/proxy_audio_source_repository.dart';
import 'features/audio_source/data/repositories/youtube_audio_source_repository.dart';
import 'features/audio_source/domain/repositories/audio_source_repository.dart';
import 'features/cue_points/data/datasources/lrclib_datasource.dart';
import 'features/cue_points/data/datasources/sponsorblock_datasource.dart';
import 'features/cue_points/data/repositories/cue_point_resolver_impl.dart';
import 'features/history/data/repositories/shared_prefs_history_storage.dart';
import 'features/library/data/repositories/shared_prefs_auth_storage.dart';
import 'features/playback/data/audio/automix_audio_handler.dart';
import 'features/playback/data/audio/deck_player_adapter.dart';
import 'features/playback/data/audio/dual_deck_audio_engine.dart';
import 'features/settings/data/repositories/shared_prefs_settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  final settingsRepo = SharedPrefsSettingsRepository(prefs: prefs);
  final authStorage = SharedPrefsAuthStorage(prefs: prefs);
  final historyStorage = SharedPrefsHistoryStorage(prefs: prefs);
  final initialSettings = settingsRepo.load();

  final isIos = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  final isMobile = !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  final YouTubeWebViewExtractor? webViewExtractor =
      (kAudioProxyBaseUrl.isEmpty && isMobile)
          ? YouTubeWebViewExtractor()
          : null;

  final httpClient = http.Client();
  final AudioSourceRepository audioSourceRepo = kAudioProxyBaseUrl.isNotEmpty
      ? ProxyAudioSourceRepository(
          baseUrl: kAudioProxyBaseUrl,
          client: httpClient,
        )
      : YouTubeAudioSourceRepository(
          httpClient: httpClient,
          webViewExtractor: webViewExtractor,
        );

  final cueResolver = CuePointResolverImpl(
    lrcLibDataSource: LrcLibDataSource(client: httpClient),
    sponsorBlockDataSource: SponsorBlockDataSource(client: httpClient),
  );

  final audioSession = await AudioSession.instance;

  final engine = DualDeckAudioEngine(
    deckA: JustAudioDeckAdapter(),
    deckB: JustAudioDeckAdapter(),
    audioSourceRepository: audioSourceRepo,
    cuePointResolver: cueResolver,
    requireIosCompatibleCodec: isIos,
    audioSession: audioSession,
    initialSettings: initialSettings,
  );
  await engine.init();

  try {
    await AudioService.init(
      builder: () => AutoMixAudioHandler(engine: engine),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.example.ytm_automix.audio',
        androidNotificationChannelName: 'YTM AutoMix Playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    ).timeout(const Duration(seconds: 5));
  } catch (e, st) {
    debugPrint('AudioService.init skipped: $e\n$st');
  }

  runApp(
    ProviderScope(
      overrides: [
        httpClientProvider.overrideWithValue(httpClient),
        webViewAudioExtractorProvider.overrideWithValue(webViewExtractor),
        audioSourceRepositoryProvider.overrideWithValue(audioSourceRepo),
        cuePointResolverProvider.overrideWithValue(cueResolver),
        settingsRepositoryProvider.overrideWithValue(settingsRepo),
        authStorageProvider.overrideWithValue(authStorage),
        historyStorageProvider.overrideWithValue(historyStorage),
        dualDeckEngineProvider.overrideWithValue(engine),
      ],
      child: const YtmAutoMixApp(),
    ),
  );
}