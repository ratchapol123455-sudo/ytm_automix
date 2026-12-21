import 'dart:convert';

import 'package:http/http.dart' as http;

import '../dtos/lrclib_track_dto.dart';

class LrcLibDataSource {
  LrcLibDataSource({
    required this.client,
    this.timeout = const Duration(seconds: 5),
    this.userAgent =
        'YTMAutoMix/0.1.0 (https://github.com/ratchapol123455-sudo/ytm_automix)',
  });

  static const String _host = 'lrclib.net';

  final http.Client client;
  final Duration timeout;
  final String userAgent;

  Map<String, String> get _headers => <String, String>{
        'User-Agent': userAgent,
        'Accept': 'application/json',
      };

  Future<LrcLibTrackDto?> getTrack({
    required String trackName,
    required String artistName,
    String? albumName,
    required int durationSeconds,
  }) async {
    final queryParams = <String, String>{
      'track_name': trackName,
      'artist_name': artistName,
      'duration': durationSeconds.toString(),
    };
    if (albumName != null && albumName.trim().isNotEmpty) {
      queryParams['album_name'] = albumName.trim();
    }

    final uri = Uri.https(_host, '/api/get', queryParams);
    final response = await client.get(uri, headers: _headers).timeout(timeout);

    if (response.statusCode == 404 ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      return null;
    }

    return LrcLibTrackDto.tryFromJson(jsonDecode(response.body));
  }

  Future<List<LrcLibTrackDto>> searchTracks({
    required String trackName,
    required String artistName,
  }) async {
    final queryParams = <String, String>{'track_name': trackName};
    if (artistName.trim().isNotEmpty) {
      queryParams['artist_name'] = artistName.trim();
    }

    final uri = Uri.https(_host, '/api/search', queryParams);
    final response = await client.get(uri, headers: _headers).timeout(timeout);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const <LrcLibTrackDto>[];
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const <LrcLibTrackDto>[];

    return decoded
        .map(LrcLibTrackDto.tryFromJson)
        .whereType<LrcLibTrackDto>()
        .toList();
  }
}