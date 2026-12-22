import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart'
    hide AudioStreamInfo;

import '../../../settings/domain/entities/automix_settings.dart';
import '../../domain/entities/audio_stream_info.dart';
import '../../domain/entities/track.dart';
import '../../domain/repositories/audio_source_repository.dart';
import '../../domain/repositories/webview_audio_extractor.dart';

class _InnertubeAudioFormat {
  const _InnertubeAudioFormat({
    required this.url,
    required this.mimeType,
    required this.bitrateBps,
    required this.isMp4,
  });

  final Uri url;
  final String mimeType;
  final int bitrateBps;
  final bool isMp4;

  int get bitrateKbps => (bitrateBps / 1000).round();
}

class YouTubeAudioSourceRepository implements AudioSourceRepository {
  YouTubeAudioSourceRepository({
    YoutubeExplode? yt,
    http.Client? httpClient,
    this.cacheDirectory,
    this.webViewExtractor,
  })  : yt = yt ?? YoutubeExplode(),
        _http = httpClient ?? http.Client(),
        _ownsHttp = httpClient == null;

  static final Uri _playerEndpoint =
      Uri.parse('https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

  static const String _visionOsUa =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15';

  final YoutubeExplode yt;
  final http.Client _http;
  final bool _ownsHttp;
  final Directory? cacheDirectory;
  final WebViewAudioExtractor? webViewExtractor;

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
    final errors = <String>[];

    // 0. Primary on iOS/Android: real in-app WKWebView / WebView extractor
    //    (shares the user's YouTube login cookies & runs YouTube's own JS).
    if (webViewExtractor != null) {
      try {
        return await webViewExtractor!.extractAudioStream(
          videoId,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: quality,
        );
      } on YouTubeLoginRequiredException {
        rethrow;
      } catch (e) {
        errors.add('WebView: $e');
      }
    }

    // 1. Fallback (direct InnerTube clients):
    //    VISIONOS (id 101) and IOS_PRODUCER (id 92) return plain M4A/AAC URLs
    //    and native HLS manifests that AVPlayer & ExoPlayer stream directly.
    final profiles = <Map<String, dynamic>>[
      <String, dynamic>{
        'label': 'VISIONOS',
        'clientId': '101',
        'clientVersion': '1.02',
        'userAgent': _visionOsUa,
        'client': <String, dynamic>{
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice14,1',
          'osName': 'visionOS',
          'osVersion': '2.0',
          'hl': 'en',
          'gl': 'US',
        },
      },
      <String, dynamic>{
        'label': 'IOS_PRODUCER',
        'clientId': '92',
        'clientVersion': '1.0',
        'userAgent': 'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X)',
        'client': <String, dynamic>{
          'clientName': 'IOS_PRODUCER',
          'clientVersion': '1.0',
          'deviceMake': 'Apple',
          'deviceModel': 'iPhone16,2',
          'osName': 'iPhone',
          'osVersion': '18.3.2.22D82',
          'hl': 'en',
          'gl': 'US',
        },
      },
      <String, dynamic>{
        'label': 'TV_EMBEDDED',
        'clientId': '85',
        'clientVersion': '2.0',
        'userAgent': _visionOsUa,
        'client': <String, dynamic>{
          'clientName': 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
          'clientVersion': '2.0',
          'hl': 'en',
          'gl': 'US',
        },
      },
    ];

    for (final profile in profiles) {
      final label = profile['label'] as String;
      try {
        final info = await _resolveViaInnertube(
          videoId: videoId,
          profile: profile,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: quality,
        );
        if (info != null) return info;
        errors.add('$label: no direct audio stream');
      } catch (e) {
        errors.add('$label: $e');
      }
    }

    // 2. Fallback: youtube_explode_dart clients (androidVr / ios / tv)
    for (final (label, client) in <(String, YoutubeApiClient)>[
      ('androidVr', YoutubeApiClient.androidVr),
      ('ios', YoutubeApiClient.ios),
      ('tv', YoutubeApiClient.tv),
    ]) {
      try {
        final manifest = await yt.videos.streams
            .getManifest(videoId, ytClients: <YoutubeApiClient>[client])
            .timeout(const Duration(seconds: 10));
        if (manifest.audioOnly.isEmpty) {
          errors.add('$label: empty');
          continue;
        }
        final chosen = _pickExplodeStream(
          manifest.audioOnly,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: quality,
        );
        return AudioStreamInfo(
          url: chosen.url,
          container: chosen.container.name,
          codec: chosen.audioCodec,
          bitrateKbps: chosen.bitrate.kiloBitsPerSecond.round(),
        );
      } catch (e) {
        errors.add('$label: $e');
      }
    }

    throw StateError(
      'โหลดเสียงไม่สำเร็จสำหรับ $videoId (${errors.join(' | ')})',
    );
  }

  Future<AudioStreamInfo?> _resolveViaInnertube({
    required String videoId,
    required Map<String, dynamic> profile,
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) async {
    final ua = profile['userAgent'] as String;
    final body = jsonEncode(<String, dynamic>{
      'videoId': videoId,
      'context': <String, dynamic>{'client': profile['client']},
      'contentCheckOk': true,
      'racyCheckOk': true,
    });

    final response = await _http
        .post(
          _playerEndpoint,
          headers: <String, String>{
            'Content-Type': 'application/json',
            'User-Agent': ua,
            'X-YouTube-Client-Name': profile['clientId'] as String,
            'X-YouTube-Client-Version': profile['clientVersion'] as String,
          },
          body: body,
        )
        .timeout(const Duration(seconds: 12));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('HTTP ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Invalid JSON response');
    }

    final playability = decoded['playabilityStatus'];
    if (playability is Map<String, dynamic>) {
      final status = playability['status'] as String?;
      if (status != null && status != 'OK') {
        final reason = playability['reason'] as String? ?? status;
        throw StateError('$status: $reason');
      }
    }

    final streamingData = decoded['streamingData'];
    if (streamingData is! Map<String, dynamic>) {
      return null;
    }

    final formats = <_InnertubeAudioFormat>[];
    final adaptive = streamingData['adaptiveFormats'];
    if (adaptive is List) {
      for (final item in adaptive.whereType<Map<String, dynamic>>()) {
        final mime = item['mimeType'] as String? ?? '';
        final rawUrl = item['url'] as String?;
        if (!mime.startsWith('audio/') || rawUrl == null || rawUrl.isEmpty) {
          continue;
        }
        final uri = Uri.tryParse(rawUrl);
        if (uri == null) continue;
        final bitrate = (item['bitrate'] as num?)?.toInt() ?? 0;
        formats.add(
          _InnertubeAudioFormat(
            url: uri,
            mimeType: mime,
            bitrateBps: bitrate,
            isMp4: mime.toLowerCase().contains('mp4'),
          ),
        );
      }
    }

    if (formats.isNotEmpty) {
      final chosen = _pickInnertubeFormat(
        formats,
        requireIosCompatibleCodec: requireIosCompatibleCodec,
        quality: quality,
      );
      if (chosen != null) {
        final probeOk = await _probeRangeOk(chosen.url, ua);
        if (probeOk) {
          return AudioStreamInfo(
            url: chosen.url,
            container: chosen.isMp4 ? 'mp4' : 'webm',
            codec: chosen.isMp4 ? 'mp4a.40.2' : 'opus',
            bitrateKbps: chosen.bitrateKbps,
          );
        }
      }
    }

    // Native HLS fallback (AVPlayer plays HLS natively even if direct URL is gated).
    final hlsRaw = streamingData['hlsManifestUrl'] as String?;
    if (hlsRaw != null && hlsRaw.isNotEmpty) {
      final hlsUri = Uri.tryParse(hlsRaw);
      if (hlsUri != null) {
        return AudioStreamInfo(
          url: hlsUri,
          container: 'm3u8',
          codec: 'aac-hls',
          bitrateKbps: 128,
        );
      }
    }

    return null;
  }

  Future<bool> _probeRangeOk(Uri url, String userAgent) async {
    try {
      final res = await _http
          .get(
            url,
            headers: <String, String>{
              'User-Agent': userAgent,
              'Range': 'bytes=0-1023',
            },
          )
          .timeout(const Duration(seconds: 6));
      return (res.statusCode == 200 || res.statusCode == 206) &&
          res.bodyBytes.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  _InnertubeAudioFormat? _pickInnertubeFormat(
    List<_InnertubeAudioFormat> formats, {
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) {
    final pool = requireIosCompatibleCodec
        ? formats.where((f) => f.isMp4).toList()
        : List<_InnertubeAudioFormat>.from(formats);
    if (pool.isEmpty) return null;

    pool.sort((a, b) => a.bitrateBps.compareTo(b.bitrateBps));
    switch (quality) {
      case AudioQuality.low:
        return pool.first;
      case AudioQuality.normal:
        return _closestInnertubeToKbps(pool, 128);
      case AudioQuality.high:
        final underCap = pool.where((f) => f.bitrateKbps <= 256).toList();
        return underCap.isNotEmpty ? underCap.last : pool.last;
      case AudioQuality.highest:
        return pool.last;
    }
  }

  _InnertubeAudioFormat _closestInnertubeToKbps(
    List<_InnertubeAudioFormat> sortedPool,
    int targetKbps,
  ) {
    var best = sortedPool.first;
    var bestDiff = (best.bitrateKbps - targetKbps).abs();
    for (final f in sortedPool.skip(1)) {
      final diff = (f.bitrateKbps - targetKbps).abs();
      if (diff < bestDiff) {
        best = f;
        bestDiff = diff;
      }
    }
    return best;
  }

  AudioOnlyStreamInfo _pickExplodeStream(
    Iterable<AudioOnlyStreamInfo> audioStreams, {
    required bool requireIosCompatibleCodec,
    required AudioQuality quality,
  }) {
    List<AudioOnlyStreamInfo> pool;
    if (requireIosCompatibleCodec) {
      final mp4 = audioStreams
          .where((s) => s.container == StreamContainer.mp4)
          .toList();
      if (mp4.isEmpty) {
        throw StateError('No iOS-compatible MP4 audio stream');
      }
      pool = mp4;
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
        var best = pool.first;
        var bestDiff = (best.bitrate.kiloBitsPerSecond - 128).abs();
        for (final s in pool.skip(1)) {
          final diff = (s.bitrate.kiloBitsPerSecond - 128).abs();
          if (diff < bestDiff) {
            best = s;
            bestDiff = diff;
          }
        }
        return best;
      case AudioQuality.high:
        final underCap = pool
            .where((s) => s.bitrate.kiloBitsPerSecond <= 256)
            .toList();
        return underCap.isNotEmpty ? underCap.last : pool.last;
      case AudioQuality.highest:
        return pool.last;
    }
  }

  void dispose() {
    yt.close();
    if (_ownsHttp) {
      _http.close();
    }
  }
}
