import 'dart:async';
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide AudioStreamInfo;

import '../../../settings/domain/entities/automix_settings.dart';
import '../../domain/entities/audio_stream_info.dart';
import '../../domain/entities/track.dart';
import '../../domain/repositories/audio_source_repository.dart';

class YouTubeAudioSourceRepository implements AudioSourceRepository {
  YouTubeAudioSourceRepository({YoutubeExplode? yt, this.cacheDirectory})
      : yt = yt ?? YoutubeExplode();

  final YoutubeExplode yt;
  final Directory? cacheDirectory;

  @override
  Future<List<Track>> searchTracks(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <Track>[];

    final results = await yt.search
        .search(trimmed)
        .timeout(const Duration(seconds: 12));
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
  Future<List<Track>> fetchPlaylistTracks(String playlistUrlOrId) async {
    final raw = playlistUrlOrId.trim();
    final uri = Uri.tryParse(raw);
    final playlistId = uri?.queryParameters['list'] ?? raw;
    if (playlistId.isEmpty) return const <Track>[];

    final videos = await yt.playlists
        .getVideos(playlistId)
        .take(100)
        .toList()
        .timeout(const Duration(seconds: 25));

    return videos
        .where((v) => !v.isLive && (v.duration ?? Duration.zero) > Duration.zero)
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
  Future<List<Track>> fetchRelatedTracks(String videoId) async {
    final video =
        await yt.videos.get(videoId).timeout(const Duration(seconds: 10));
    final related = await yt.videos
        .getRelatedVideos(video)
        .timeout(const Duration(seconds: 10));
    if (related == null) return const <Track>[];

    return related
        .where(
          (v) =>
              v.id.value != videoId &&
              !v.isLive &&
              (v.duration ?? Duration.zero) > Duration.zero,
        )
        .take(15)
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
    AudioQuality quality = AudioQuality.highest,
  }) async {
    final clients = <(String, YoutubeApiClient)>[
      ('androidVr', YoutubeApiClient.androidVr),
      ('safari', YoutubeApiClient.safari),
      ('ios', YoutubeApiClient.ios),
      ('tv', YoutubeApiClient.tv),
    ];

    final completer = Completer<AudioStreamInfo>();
    final errors = <String>[];
    var remaining = clients.length;

    for (final (label, client) in clients) {
      unawaited(
        _tryClient(
          videoId: videoId,
          client: client,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: quality,
        ).then((info) {
          if (!completer.isCompleted) {
            completer.complete(info);
          }
        }).catchError((Object e) {
          errors.add('$label: $e');
          remaining--;
          if (remaining == 0 && !completer.isCompleted) {
            completer.completeError(
              StateError(
                'Failed to resolve audio stream for $videoId (${errors.join(' | ')})',
              ),
            );
          }
        }),
      );
    }

    return completer.future;
  }

  Future<AudioStreamInfo> _tryClient({
    required String videoId,
    required YoutubeApiClient client,
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) async {
    final manifest = await yt.videos.streams
        .getManifest(videoId, ytClients: <YoutubeApiClient>[client])
        .timeout(const Duration(seconds: 15));

    final audioStreams = manifest.audioOnly;
    if (audioStreams.isEmpty) {
      throw StateError('No audio-only stream');
    }

    final chosen = _pickStream(
      audioStreams,
      requireIosCompatibleCodec: requireIosCompatibleCodec,
      quality: quality,
    );

    return AudioStreamInfo(
      url: chosen.url,
      container: chosen.container.name,
      codec: chosen.audioCodec,
      bitrateKbps: chosen.bitrate.kiloBitsPerSecond.round(),
    );
  }

  AudioOnlyStreamInfo _pickStream(
    Iterable<AudioOnlyStreamInfo> audioStreams, {
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) {
    List<AudioOnlyStreamInfo> pool;
    if (requireIosCompatibleCodec) {
      final aacMp4 = audioStreams
          .where(
            (s) =>
                s.container == StreamContainer.mp4 &&
                s.audioCodec.toLowerCase().startsWith('mp4a'),
          )
          .toList();
      if (aacMp4.isNotEmpty) {
        pool = aacMp4;
      } else {
        final mp4Streams = audioStreams
            .where((s) => s.container == StreamContainer.mp4)
            .toList();
        if (mp4Streams.isEmpty) {
          throw StateError('No iOS-compatible AAC/M4A stream found');
        }
        pool = mp4Streams;
      }
    } else {
      pool = audioStreams.toList();
    }

    pool.sort(
      (a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond),
    );
    switch (quality) {
      case AudioQuality.low:
        return pool.first;
      case AudioQuality.normal:
        return _closestToKbps(pool, 128);
      case AudioQuality.high:
        final underCap = pool
            .where((s) => s.bitrate.kiloBitsPerSecond <= 256)
            .toList();
        return underCap.isNotEmpty ? underCap.last : pool.last;
      case AudioQuality.highest:
        return pool.last;
    }
  }

  AudioOnlyStreamInfo _closestToKbps(
    List<AudioOnlyStreamInfo> sortedPool,
    double targetKbps,
  ) {
    var best = sortedPool.first;
    var bestDiff = (best.bitrate.kiloBitsPerSecond - targetKbps).abs();
    for (final s in sortedPool.skip(1)) {
      final diff = (s.bitrate.kiloBitsPerSecond - targetKbps).abs();
      if (diff < bestDiff) {
        best = s;
        bestDiff = diff;
      }
    }
    return best;
  }

  void dispose() {
    yt.close();
  }
}
