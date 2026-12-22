import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide AudioStreamInfo;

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
        .timeout(const Duration(seconds: 15));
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
  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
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
            .timeout(const Duration(seconds: 15));

        final audioStreams = manifest.audioOnly;
        if (audioStreams.isEmpty) {
          throw StateError('No audio-only stream found for $videoId');
        }

        final chosen = _pickStream(
          audioStreams,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
        );
        final localUri = await _getOrDownloadToCache(videoId, chosen);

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
  }) {
    if (requireIosCompatibleCodec) {
      final aacMp4 = audioStreams
          .where(
            (s) =>
                s.container == StreamContainer.mp4 &&
                s.audioCodec.toLowerCase().startsWith('mp4a'),
          )
          .toList();
      if (aacMp4.isNotEmpty) {
        return aacMp4.withHighestBitrate();
      }
      final mp4Streams = audioStreams
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      if (mp4Streams.isEmpty) {
        throw StateError('No iOS-compatible AAC/M4A stream found');
      }
      return mp4Streams.withHighestBitrate();
    }
    return audioStreams.withHighestBitrate();
  }

  Future<Uri> _getOrDownloadToCache(
    String videoId,
    AudioOnlyStreamInfo chosen,
  ) {
    final ext =
        chosen.container == StreamContainer.mp4 ? 'm4a' : chosen.container.name;
    final key = '$videoId.$ext';
    final existing = _inFlightDownloads[key];
    if (existing != null) return existing;

    final future = _downloadToCache(videoId, chosen, ext).whenComplete(() {
      _inFlightDownloads.remove(key);
    });
    _inFlightDownloads[key] = future;
    return future;
  }

  Future<Uri> _downloadToCache(
    String videoId,
    AudioOnlyStreamInfo chosen,
    String ext,
  ) async {
    final dir = cacheDirectory ??
        Directory('${Directory.systemTemp.path}/ytm_automix_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final safeId = videoId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final targetFile = File('${dir.path}/$safeId.$ext');

    if (await targetFile.exists() && await targetFile.length() > 0) {
      try {
        await targetFile.setLastModified(DateTime.now());
      } catch (_) {}
      return Uri.file(targetFile.path);
    }

    final stamp = DateTime.now().microsecondsSinceEpoch;
    final partFile = File('${dir.path}/$safeId.$ext.$stamp.part');
    final sink = partFile.openWrite();
    try {
      await () async {
        await for (final chunk in yt.videos.streams.get(chosen)) {
          sink.add(chunk);
        }
        await sink.flush();
      }()
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      await sink.close();
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    }
    await sink.close();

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
