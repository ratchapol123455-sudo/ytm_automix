import 'package:youtube_explode_dart/youtube_explode_dart.dart' hide AudioStreamInfo;

import '../../domain/entities/audio_stream_info.dart';
import '../../domain/entities/track.dart';
import '../../domain/repositories/audio_source_repository.dart';

class YouTubeAudioSourceRepository implements AudioSourceRepository {
  YouTubeAudioSourceRepository({YoutubeExplode? yt})
      : yt = yt ?? YoutubeExplode();

  final YoutubeExplode yt;

  @override
  Future<List<Track>> searchTracks(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <Track>[];

    final results = await yt.search.search(trimmed);
    return results
        .where((v) => !v.isLive && (v.duration ?? Duration.zero) > Duration.zero)
        .take(25)
        .map(
          (v) => Track(
            videoId: v.id.value,
            title: v.title,
            artist: v.author,
            duration: v.duration ?? Duration.zero,
            artworkUrl: v.thumbnails.highResUrl,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
  }) async {
    StreamManifest manifest;
    try {
      manifest = await yt.videos.streams.getManifest(
        videoId,
        ytClients: <YoutubeApiClient>[
          YoutubeApiClient.ios,
          YoutubeApiClient.androidVr,
        ],
      );
    } catch (_) {
      manifest = await yt.videos.streams.getManifest(videoId);
    }

    final audioStreams = manifest.audioOnly;
    if (audioStreams.isEmpty) {
      throw StateError('No audio-only stream found for $videoId');
    }

    AudioOnlyStreamInfo chosen;
    if (requireIosCompatibleCodec) {
      // iOS AVPlayer เล่น WebM/Opus ไม่ได้ -> บังคับเลือก AAC/M4A (MP4 container) เท่านั้น
      final mp4Streams = audioStreams
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      if (mp4Streams.isEmpty) {
        throw StateError('No iOS-compatible AAC/M4A stream found for $videoId');
      }
      chosen = mp4Streams.withHighestBitrate();
    } else {
      chosen = audioStreams.withHighestBitrate();
    }

    return AudioStreamInfo(
      url: chosen.url,
      container: chosen.container.name,
      codec: chosen.audioCodec,
      bitrateKbps: chosen.bitrate.kiloBitsPerSecond.round(),
    );
  }

  void dispose() => yt.close();
}