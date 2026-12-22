import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_automix/features/audio_source/data/repositories/youtube_audio_source_repository.dart';
import 'package:ytm_automix/features/audio_source/domain/entities/audio_stream_info.dart';
import 'package:ytm_automix/features/audio_source/domain/repositories/webview_audio_extractor.dart';
import 'package:ytm_automix/features/settings/domain/entities/automix_settings.dart';

class _FakeWebViewExtractor implements WebViewAudioExtractor {
  _FakeWebViewExtractor({this.result, this.error});

  final AudioStreamInfo? result;
  final Object? error;
  String? lastVideoId;
  AudioQuality? lastQuality;

  @override
  Future<AudioStreamInfo> extractAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  }) async {
    lastVideoId = videoId;
    lastQuality = quality;
    if (error != null) throw error!;
    return result!;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  test('uses WebViewAudioExtractor first when available', () async {
    final expected = AudioStreamInfo(
      url: Uri.parse('https://manifest.googlevideo.com/api/manifest/hls_variant/test.m3u8'),
      container: 'm3u8',
      codec: 'hls-aac',
      bitrateKbps: 128,
    );
    final fakeExtractor = _FakeWebViewExtractor(result: expected);
    final repo = YouTubeAudioSourceRepository(webViewExtractor: fakeExtractor);

    final actual = await repo.resolveAudioStream(
      'FTA0jyo_GoY',
      requireIosCompatibleCodec: true,
      quality: AudioQuality.high,
    );

    expect(actual.url, expected.url);
    expect(actual.container, 'm3u8');
    expect(fakeExtractor.lastVideoId, 'FTA0jyo_GoY');
    expect(fakeExtractor.lastQuality, AudioQuality.high);

    repo.dispose();
  });

  test('propagates YouTubeLoginRequiredException immediately without fallback',
      () async {
    final fakeExtractor = _FakeWebViewExtractor(
      error: const YouTubeLoginRequiredException('Sign in required'),
    );
    final repo = YouTubeAudioSourceRepository(webViewExtractor: fakeExtractor);

    await expectLater(
      () => repo.resolveAudioStream(
        'FTA0jyo_GoY',
        requireIosCompatibleCodec: true,
      ),
      throwsA(isA<YouTubeLoginRequiredException>()),
    );

    repo.dispose();
  });
}
