import '../../../settings/domain/entities/automix_settings.dart';
import '../entities/audio_stream_info.dart';
import '../entities/track.dart';

abstract interface class AudioSourceRepository {
  Future<List<Track>> searchTracks(String query);

  Future<List<Track>> fetchPlaylistTracks(String playlistUrlOrId);

  Future<List<Track>> fetchRelatedTracks(String videoId);

  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  });
}
