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
  final Map<String, Future<Uri>> _inFlightDownloads = <String, Future<Uri>>{};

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
    final clientSets = <List<YoutubeApiClient>?>[
      <YoutubeApiClient>[YoutubeApiClient.androidVr],
      <YoutubeApiClient>[YoutubeApiClient.ios],
      null,
    ];

    Object? lastError;
    for (final clients in clientSets) {
      try {
        final manifest = await (clients == null
                ? yt.videos.streams.getManifest(videoId)
                : yt.videos.streams.getManifest(
                    videoId,
                    ytClients: clients,
                  ))
            .timeout(const Duration(seconds: 8));

        final audioStreams = manifest.audioOnly;
        if (audioStreams.isEmpty) {
          throw StateError('No audio-only stream found for $videoId');
        }

        final chosen = _pickStream(
          audioStreams,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: quality,
        );
        final localUri = await _getOrDownloadToCache(videoId, chosen, quality);

        return AudioStreamInfo(
          url: localUri,
          container: chosen.container.name,
          codec: chosen.audioCodec,
          bitrateKbps: chosen.bitrate.kiloBitsPerSecond.round(),
        );
      } catch (e) {
        lastError = e;
      }
    }

    throw StateError(
      'Failed to resolve audio stream for $videoId: $lastError',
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

    pool.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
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

  Future<Uri> _getOrDownloadToCache(
    String videoId,
    AudioOnlyStreamInfo chosen,
    AudioQuality quality,
  ) {
    final ext =
        chosen.container == StreamContainer.mp4 ? 'm4a' : chosen.container.name;
    final key = '$videoId.${quality.name}.$ext';
    final existing = _inFlightDownloads[key];
    if (existing != null) return existing;

    final future =
        _downloadToCache(videoId, chosen, ext, quality).whenComplete(() {
      _inFlightDownloads.remove(key);
    });
    _inFlightDownloads[key] = future;
    return future;
  }

  Future<Uri> _downloadToCache(
    String videoId,
    AudioOnlyStreamInfo chosen,
    String ext,
    AudioQuality quality,
  ) async {
    final dir = cacheDirectory ??
        Directory('${Directory.systemTemp.path}/ytm_automix_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final safeId = videoId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final targetFile = File('${dir.path}/$safeId.${quality.name}.$ext');

    if (await targetFile.exists() && await targetFile.length() > 0) {
      try {
        await targetFile.setLastModified(DateTime.now());
      } catch (_) {
        // Best-effort LRU timestamp update.
      }
      return Uri.file(targetFile.path);
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final partFile = File('${dir.path}/$safeId.$ext.$stamp.part');
    final sink = partFile.openWrite();
    var failed = false;
    try {
      await for (final chunk in yt.videos.streams
          .get(chosen)
          .timeout(const Duration(seconds: 12))) {
        sink.add(chunk);
      }
      await sink.flush();
    } catch (_) {
      failed = true;
      rethrow;
    } finally {
      await sink.close();
      if (failed && await partFile.exists()) {
        await partFile.delete();
      }
    }

    if (!await partFile.exists() || await partFile.length() == 0) {
      if (await partFile.exists()) await partFile.delete();
      throw StateError('Downloaded audio stream is empty for $videoId');
    }

    if (await targetFile.exists()) {
      await targetFile.delete();
    }
    await partFile.rename(targetFile.path);
    await _trimCache(dir, maxFiles: 15);
    return Uri.file(targetFile.path);
  }

  Future<void> _trimCache(Directory dir, {required int maxFiles}) async {
    try {
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => !f.path.endsWith('.part'))
          .toList();
      if (files.length <= maxFiles) return;
      files.sort(
        (a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()),
      );
      for (final file in files.take(files.length - maxFiles)) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cache cleanup.
    }
  }

  void dispose() => yt.close();
}
