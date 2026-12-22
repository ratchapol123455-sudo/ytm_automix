import '../../../settings/domain/entities/automix_settings.dart';
import '../entities/audio_stream_info.dart';

/// Thrown when YouTube requires the user to sign in to confirm they are not a bot.
class YouTubeLoginRequiredException implements Exception {
  const YouTubeLoginRequiredException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Platform-agnostic interface for extracting playable YouTube audio URLs
/// through a real in-app browser engine (WKWebView on iOS, WebView on Android).
abstract interface class WebViewAudioExtractor {
  Future<AudioStreamInfo> extractAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  });

  Future<void> dispose();
}
