import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../audio_source/domain/entities/track.dart';
import '../../domain/entities/user_playlist.dart';
import '../../domain/entities/youtube_auth_state.dart';
import '../../domain/services/iso_duration_parser.dart';

typedef _JsonMap = Map<String, dynamic>;

class YouTubeLibraryRepository {
  YouTubeLibraryRepository({
    required this.client,
    this.durationParser = const IsoDurationParser(),
    this.timeout = const Duration(seconds: 12),
  });

  static const String youtubeReadonlyScope =
      'https://www.googleapis.com/auth/youtube.readonly';

  final http.Client client;
  final IsoDurationParser durationParser;
  final Duration timeout;

  /// Step 1 of Google OAuth 2.0 Device Authorization Grant (TV & Limited Input).
  Future<DeviceAuthChallenge> startDeviceAuth({
    required String clientId,
  }) async {
    final res = await client
        .post(
          Uri.parse('https://oauth2.googleapis.com/device/code'),
          body: <String, String>{
            'client_id': clientId.trim(),
            'scope': youtubeReadonlyScope,
          },
        )
        .timeout(timeout);

    final body = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final detail = body['error_description'] ?? body['error'] ?? res.body;
      throw StateError('ขอรหัสล็อกอิน Google ไม่สำเร็จ: $detail');
    }

    return DeviceAuthChallenge(
      deviceCode: body['device_code'] as String? ?? '',
      userCode: body['user_code'] as String? ?? '',
      verificationUrl: body['verification_url'] as String? ??
          'https://www.google.com/device',
      intervalSeconds: (body['interval'] as num?)?.toInt() ?? 5,
      expiresInSeconds: (body['expires_in'] as num?)?.toInt() ?? 1800,
    );
  }

  /// Step 2: Check once if user has approved the device code.
  /// Returns null while `authorization_pending` or `slow_down`.
  Future<YouTubeAuthState?> pollDeviceToken({
    required String clientId,
    required String clientSecret,
    required String deviceCode,
  }) async {
    final res = await client
        .post(
          Uri.parse('https://oauth2.googleapis.com/token'),
          body: <String, String>{
            'client_id': clientId.trim(),
            'client_secret': clientSecret.trim(),
            'device_code': deviceCode,
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          },
        )
        .timeout(timeout);

    final body = _decodeMap(res.body);
    if (res.statusCode == 200) {
      final token = body['access_token'] as String?;
      if (token == null || token.isEmpty) {
        throw StateError('ไม่ได้รับ access_token จาก Google');
      }
      final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
      return YouTubeAuthState(
        accessToken: token,
        refreshToken: body['refresh_token'] as String?,
        expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
        clientId: clientId.trim(),
        clientSecret: clientSecret.trim(),
      );
    }

    final error = body['error'] as String? ?? '';
    if (error == 'authorization_pending' || error == 'slow_down') {
      return null;
    }
    final detail = body['error_description'] ?? error;
    throw StateError('ยืนยันล็อกอินไม่สำเร็จ: $detail');
  }

  Future<YouTubeAuthState> refreshAccessToken(YouTubeAuthState current) async {
    final refreshToken = current.refreshToken;
    final clientId = current.clientId;
    final clientSecret = current.clientSecret;
    if (refreshToken == null ||
        refreshToken.isEmpty ||
        clientId == null ||
        clientId.isEmpty ||
        clientSecret == null ||
        clientSecret.isEmpty) {
      return current;
    }

    final res = await client
        .post(
          Uri.parse('https://oauth2.googleapis.com/token'),
          body: <String, String>{
            'client_id': clientId,
            'client_secret': clientSecret,
            'refresh_token': refreshToken,
            'grant_type': 'refresh_token',
          },
        )
        .timeout(timeout);

    final body = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final detail = body['error_description'] ?? body['error'] ?? res.statusCode;
      throw StateError('ต่ออายุโทเค็นไม่สำเร็จ: $detail');
    }

    final token = body['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw StateError('ไม่ได้รับ access_token ใหม่จาก Google');
    }
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    return current.copyWith(
      accessToken: token,
      expiresAt: DateTime.now().toUtc().add(Duration(seconds: expiresIn)),
    );
  }

  Future<({String title, String? avatarUrl})> fetchMyChannel(
    String accessToken,
  ) async {
    final uri = Uri.parse(
      'https://www.googleapis.com/youtube/v3/channels',
    ).replace(
      queryParameters: const <String, String>{
        'part': 'snippet',
        'mine': 'true',
      },
    );

    final res = await client
        .get(uri, headers: _authHeaders(accessToken))
        .timeout(timeout);
    final body = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError(_extractApiError(res.statusCode, body));
    }

    final items = body['items'];
    if (items is List && items.isNotEmpty && items.first is _JsonMap) {
      final snippet = (items.first as _JsonMap)['snippet'];
      if (snippet is _JsonMap) {
        return (
          title: snippet['title'] as String? ?? 'บัญชี YouTube ของฉัน',
          avatarUrl: _pickThumbnail(snippet['thumbnails']),
        );
      }
    }
    return (title: 'บัญชี YouTube ของฉัน', avatarUrl: null);
  }

  Future<List<UserPlaylist>> fetchMyPlaylists(String accessToken) async {
    final uri = Uri.parse(
      'https://www.googleapis.com/youtube/v3/playlists',
    ).replace(
      queryParameters: const <String, String>{
        'part': 'snippet,contentDetails',
        'mine': 'true',
        'maxResults': '50',
      },
    );

    final res = await client
        .get(uri, headers: _authHeaders(accessToken))
        .timeout(timeout);
    final body = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError(_extractApiError(res.statusCode, body));
    }

    final playlists = <UserPlaylist>[
      const UserPlaylist(
        id: 'LL',
        title: 'เพลงที่ถูกใจ (Liked Songs)',
        itemCount: 0,
        isLikedSongs: true,
      ),
    ];

    final rawItems = body['items'];
    if (rawItems is List) {
      for (final raw in rawItems.whereType<_JsonMap>()) {
        final id = raw['id'] as String? ?? '';
        final snippet = raw['snippet'];
        final details = raw['contentDetails'];
        if (id.isEmpty || snippet is! _JsonMap) continue;
        final title = snippet['title'] as String? ?? 'Untitled Playlist';
        final count = details is _JsonMap
            ? (details['itemCount'] as num?)?.toInt() ?? 0
            : 0;
        playlists.add(
          UserPlaylist(
            id: id,
            title: title,
            itemCount: count,
            thumbnailUrl: _pickThumbnail(snippet['thumbnails']),
          ),
        );
      }
    }

    return playlists;
  }

  Future<List<Track>> fetchPlaylistTracks({
    required String accessToken,
    required String playlistId,
  }) async {
    final uri = Uri.parse(
      'https://www.googleapis.com/youtube/v3/playlistItems',
    ).replace(
      queryParameters: <String, String>{
        'part': 'snippet,contentDetails',
        'playlistId': playlistId,
        'maxResults': '50',
      },
    );

    final res = await client
        .get(uri, headers: _authHeaders(accessToken))
        .timeout(timeout);
    final body = _decodeMap(res.body);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw StateError(_extractApiError(res.statusCode, body));
    }

    final rawItems = body['items'];
    if (rawItems is! List || rawItems.isEmpty) {
      return const <Track>[];
    }

    final draftTracks = <({
      String videoId,
      String title,
      String artist,
      String? artworkUrl,
    })>[];

    for (final raw in rawItems.whereType<_JsonMap>()) {
      final snippet = raw['snippet'];
      if (snippet is! _JsonMap) continue;
      final title = snippet['title'] as String? ?? '';
      if (title == 'Deleted video' || title == 'Private video') continue;

      final resourceId = snippet['resourceId'];
      final contentDetails = raw['contentDetails'];
      final videoId = (contentDetails is _JsonMap
              ? contentDetails['videoId'] as String?
              : null) ??
          (resourceId is _JsonMap ? resourceId['videoId'] as String? : null) ??
          '';
      if (videoId.isEmpty) continue;

      final artist = snippet['videoOwnerChannelTitle'] as String? ??
          snippet['channelTitle'] as String? ??
          'YouTube';
      draftTracks.add((
        videoId: videoId,
        title: title,
        artist: artist,
        artworkUrl: _pickThumbnail(snippet['thumbnails']),
      ));
    }

    if (draftTracks.isEmpty) return const <Track>[];

    final durations = await _fetchVideoDurations(
      accessToken: accessToken,
      videoIds: draftTracks.map((t) => t.videoId).toList(growable: false),
    );

    return draftTracks
        .map(
          (t) => Track(
            videoId: t.videoId,
            title: t.title,
            artist: t.artist,
            duration: durations[t.videoId] ?? const Duration(minutes: 3),
            artworkUrl: t.artworkUrl,
          ),
        )
        .toList(growable: false);
  }

  Future<Map<String, Duration>> _fetchVideoDurations({
    required String accessToken,
    required List<String> videoIds,
  }) async {
    final result = <String, Duration>{};
    for (var i = 0; i < videoIds.length; i += 50) {
      final batch = videoIds.sublist(
        i,
        i + 50 > videoIds.length ? videoIds.length : i + 50,
      );
      final uri = Uri.parse(
        'https://www.googleapis.com/youtube/v3/videos',
      ).replace(
        queryParameters: <String, String>{
          'part': 'contentDetails',
          'id': batch.join(','),
        },
      );
      try {
        final res = await client
            .get(uri, headers: _authHeaders(accessToken))
            .timeout(timeout);
        if (res.statusCode < 200 || res.statusCode >= 300) continue;
        final body = _decodeMap(res.body);
        final items = body['items'];
        if (items is! List) continue;
        for (final item in items.whereType<_JsonMap>()) {
          final id = item['id'] as String? ?? '';
          final details = item['contentDetails'];
          if (id.isEmpty || details is! _JsonMap) continue;
          final parsed = durationParser.parse(details['duration'] as String?);
          if (parsed > Duration.zero) {
            result[id] = parsed;
          }
        }
      } catch (_) {
        // Fallback to default duration if batch lookup fails.
      }
    }
    return result;
  }

  Map<String, String> _authHeaders(String accessToken) => <String, String>{
        'Authorization': 'Bearer $accessToken',
        'Accept': 'application/json',
      };

  _JsonMap _decodeMap(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is _JsonMap ? decoded : const <String, dynamic>{};
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  String _extractApiError(int statusCode, _JsonMap body) {
    final err = body['error'];
    if (err is _JsonMap) {
      final msg = err['message'] as String?;
      if (msg != null && msg.isNotEmpty) {
        return 'YouTube API ($statusCode): $msg';
      }
    }
    if (statusCode == 401) {
      return 'โทเค็นหมดอายุ (401) กรุณาล็อกอินใหม่';
    }
    return 'YouTube API ผิดพลาด (HTTP $statusCode)';
  }

  String? _pickThumbnail(Object? rawThumbnails) {
    if (rawThumbnails is! _JsonMap) return null;
    for (final key in const <String>['high', 'medium', 'standard', 'default']) {
      final entry = rawThumbnails[key];
      if (entry is _JsonMap) {
        final url = entry['url'] as String?;
        if (url != null && url.isNotEmpty) return url;
      }
    }
    return null;
  }
}
