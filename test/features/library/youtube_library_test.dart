import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ytm_automix/features/library/data/repositories/youtube_library_repository.dart';
import 'package:ytm_automix/features/library/domain/services/iso_duration_parser.dart';

void main() {
  test('IsoDurationParser parses YouTube ISO-8601 durations accurately', () {
    const parser = IsoDurationParser();
    expect(parser.parse('PT3M54S'), const Duration(minutes: 3, seconds: 54));
    expect(
      parser.parse('PT1H2M5S'),
      const Duration(hours: 1, minutes: 2, seconds: 5),
    );
    expect(parser.parse('PT45S'), const Duration(seconds: 45));
    expect(parser.parse('INVALID'), Duration.zero);
    expect(parser.parse(null), Duration.zero);
  });

  test('YouTubeLibraryRepository fetches Liked Songs + user playlists and tracks', () async {
    final mockClient = MockClient((request) async {
      if (request.url.path.endsWith('/playlists')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'PL_TEST_1',
                'snippet': <String, dynamic>{
                  'title': 'My Chill Mix',
                  'thumbnails': <String, dynamic>{
                    'high': <String, dynamic>{'url': 'https://img.example/1.jpg'},
                  },
                },
                'contentDetails': <String, dynamic>{'itemCount': 12},
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/playlistItems')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'snippet': <String, dynamic>{
                  'title': 'Song A',
                  'videoOwnerChannelTitle': 'Artist A',
                  'resourceId': <String, dynamic>{'videoId': 'vidA'},
                  'thumbnails': <String, dynamic>{
                    'medium': <String, dynamic>{'url': 'https://img.example/a.jpg'},
                  },
                },
                'contentDetails': <String, dynamic>{'videoId': 'vidA'},
              },
              <String, dynamic>{
                'snippet': <String, dynamic>{
                  'title': 'Deleted video',
                  'resourceId': <String, dynamic>{'videoId': 'vidDel'},
                },
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/videos')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'vidA',
                'contentDetails': <String, dynamic>{'duration': 'PT4M10S'},
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final repo = YouTubeLibraryRepository(client: mockClient);
    final playlists = await repo.fetchMyPlaylists('test-token');
    expect(playlists.length, 2);
    expect(playlists.first.id, 'LL');
    expect(playlists.first.isLikedSongs, isTrue);
    expect(playlists[1].id, 'PL_TEST_1');
    expect(playlists[1].title, 'My Chill Mix');

    final tracks = await repo.fetchPlaylistTracks(
      accessToken: 'test-token',
      playlistId: 'PL_TEST_1',
    );
    expect(tracks.length, 1);
    expect(tracks.first.videoId, 'vidA');
    expect(tracks.first.duration, const Duration(minutes: 4, seconds: 10));
  });
}
