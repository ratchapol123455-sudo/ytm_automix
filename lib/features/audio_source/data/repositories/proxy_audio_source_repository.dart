import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../settings/domain/entities/automix_settings.dart';
import '../../domain/entities/audio_stream_info.dart';
import '../../domain/entities/track.dart';
import '../../domain/repositories/audio_source_repository.dart';

/// Backend Proxy Implementation (FastAPI + yt-dlp)
/// สลับใช้งานผ่าน DI ใน providers.dart โดยไม่ต้องแก้ domain หรือ presentation layer
typedef _JsonMap = Map<String, dynamic>;

class ProxyAudioSourceRepository implements AudioSourceRepository {
  ProxyAudioSourceRepository({
    required this.baseUrl,
    required this.client,
    this.timeout = const Duration(seconds: 10),
  });

  final String baseUrl;
  final http.Client client;
  final Duration timeout;

  @override
  Future<List<Track>> searchTracks(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const <Track>[];

    final uri = Uri.parse('$baseUrl/search').replace(
      queryParameters: <String, String>{'q': trimmed},
    );
    final res = await client.get(uri).timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Proxy search failed: HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const <Track>[];

    return decoded.whereType<_JsonMap>().map((item) {
      final durationSec = (item['duration_seconds'] as num?)?.toInt() ?? 0;
      return Track(
        videoId: item['video_id'] as String? ?? '',
        title: item['title'] as String? ?? '',
        artist: item['artist'] as String? ?? '',
        duration: Duration(seconds: durationSec),
        album: item['album'] as String?,
        artworkUrl: item['artwork_url'] as String?,
      );
    }).where((t) => t.videoId.isNotEmpty).toList(growable: false);
  }


  @override
  Future<List<Track>> fetchPlaylistTracks(String playlistUrlOrId) async {
    final trimmed = playlistUrlOrId.trim();
    if (trimmed.isEmpty) return const <Track>[];

    final uri = Uri.parse('$baseUrl/playlist').replace(
      queryParameters: <String, String>{'url': trimmed},
    );
    final res = await client.get(uri).timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Proxy playlist failed: HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const <Track>[];

    return decoded.whereType<_JsonMap>().map((item) {
      final durationSec = (item['duration_seconds'] as num?)?.toInt() ?? 0;
      return Track(
        videoId: item['video_id'] as String? ?? '',
        title: item['title'] as String? ?? '',
        artist: item['artist'] as String? ?? '',
        duration: Duration(seconds: durationSec),
        album: item['album'] as String?,
        artworkUrl: item['artwork_url'] as String?,
      );
    }).where((t) => t.videoId.isNotEmpty).toList(growable: false);
  }


  @override
  Future<List<Track>> fetchRelatedTracks(String videoId) async {
    final uri = Uri.parse('$baseUrl/related/$videoId');
    final res = await client.get(uri).timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      return const <Track>[];
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const <Track>[];
    return decoded.whereType<_JsonMap>().map((item) {
      final durationSec = (item['duration_seconds'] as num?)?.toInt() ?? 0;
      return Track(
        videoId: item['video_id'] as String? ?? '',
        title: item['title'] as String? ?? '',
        artist: item['artist'] as String? ?? '',
        duration: Duration(seconds: durationSec),
        album: item['album'] as String?,
        artworkUrl: item['artwork_url'] as String?,
      );
    }).where((t) => t.videoId.isNotEmpty).toList(growable: false);
  }

  @override
  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  }) async {
    final uri = Uri.parse('$baseUrl/stream/$videoId').replace(
      queryParameters: <String, String>{
        'codec': requireIosCompatibleCodec ? 'aac' : 'best',
        'quality': quality.name,
      },
    );
    final res = await client.get(uri).timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError('Proxy stream resolve failed: HTTP ${res.statusCode}');
    }

    final map = jsonDecode(res.body) as Map<String, dynamic>;
    final rawHeaders = map['headers'];
    final headers = rawHeaders is Map<String, dynamic>
        ? rawHeaders.map((k, v) => MapEntry<String, String>(k, '$v'))
        : const <String, String>{};

    return AudioStreamInfo(
      url: Uri.parse(map['url'] as String),
      container: map['container'] as String? ?? 'mp4',
      codec: map['codec'] as String? ?? 'aac',
      bitrateKbps: (map['bitrate_kbps'] as num?)?.toInt(),
      headers: headers,
    );
  }
}