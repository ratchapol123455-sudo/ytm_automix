import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mocktail/mocktail.dart';
import 'package:ytm_automix/features/cue_points/data/datasources/lrclib_datasource.dart';
import 'package:ytm_automix/features/cue_points/data/datasources/sponsorblock_datasource.dart';
import 'package:ytm_automix/features/cue_points/data/repositories/cue_point_resolver_impl.dart';
import 'package:ytm_automix/features/cue_points/domain/entities/cue_points.dart';
import 'package:ytm_automix/features/cue_points/domain/repositories/cue_point_resolver.dart';

class _MockHttpClient extends Mock implements http.Client {}

void main() {
  late _MockHttpClient client;
  late CuePointResolverImpl resolver;

  setUpAll(() => registerFallbackValue(Uri()));

  setUp(() {
    client = _MockHttpClient();
    resolver = CuePointResolverImpl(
      lrcLibDataSource: LrcLibDataSource(
        client: client,
        timeout: const Duration(milliseconds: 100),
      ),
      sponsorBlockDataSource: SponsorBlockDataSource(
        client: client,
        timeout: const Duration(milliseconds: 100),
      ),
    );
  });

  void stubHttp(Future<http.Response> Function(Uri uri) handler) {
    when(() => client.get(any(), headers: any(named: 'headers'))).thenAnswer(
      (invocation) => handler(invocation.positionalArguments.first as Uri),
    );
  }

  test('1. LRC normal computes vocalStart, vocalEnd, outroStart', () async {
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') {
        return http.Response('Not Found', 404);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 1,
          'trackName': 'Starlight',
          'artistName': 'Muse',
          'duration': 200.0,
          'instrumental': false,
          'syncedLyrics':
              '[00:15.00] Line 1\n[00:19.00] Line 2\n[00:23.00] Line 3\n',
        }),
        200,
      );
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v1',
        title: 'Muse - Starlight (Official Video)',
        artist: 'Muse - Topic',
        duration: Duration(seconds: 200),
      ),
    );

    expect(res.source, CueSource.lrclib);
    expect(res.vocalStart, const Duration(seconds: 15));
    expect(res.vocalEnd, const Duration(seconds: 27));
    expect(res.outroStart, const Duration(milliseconds: 29500));
  });

  test('2. LRC trailing empty line sets vocalEnd', () async {
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') {
        return http.Response('Not Found', 404);
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 2,
          'trackName': 'Fade',
          'artistName': 'A',
          'duration': 180.0,
          'instrumental': false,
          'syncedLyrics': '[00:10.00] First\n[02:30.00] Last\n[02:34.50] \n',
        }),
        200,
      );
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v2',
        title: 'Fade',
        artist: 'A',
        duration: Duration(seconds: 180),
      ),
    );

    expect(res.vocalEnd, const Duration(milliseconds: 154500));
    expect(res.outroStart, const Duration(milliseconds: 157000));
  });

  test('3. Not found returns fallback without throwing', () async {
    stubHttp((uri) async {
      if (uri.path == '/api/search') return http.Response('[]', 200);
      return http.Response('404', 404);
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v3',
        title: 'Unknown',
        artist: 'Unknown',
        duration: Duration(seconds: 210),
        defaultVocalStart: Duration(seconds: 5),
      ),
    );

    expect(res.source, CueSource.fallback);
    expect(res.vocalStart, const Duration(seconds: 5));
    expect(res.outroStart, isNull);
  });

  test('4. Instrumental returns instrumentalFallback', () async {
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') return http.Response('404', 404);
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 4,
          'trackName': 'Orion',
          'artistName': 'M',
          'duration': 500.0,
          'instrumental': true,
          'syncedLyrics': null,
        }),
        200,
      );
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v4',
        title: 'Orion',
        artist: 'M',
        duration: Duration(seconds: 500),
      ),
    );

    expect(res.source, CueSource.instrumentalFallback);
    expect(res.vocalStart, Duration.zero);
    expect(res.outroStart, isNull);
  });

  test('5. Timeout returns fallback without throwing', () async {
    stubHttp((uri) async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return http.Response('{}', 200);
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v5',
        title: 'Slow',
        artist: 'A',
        duration: Duration(seconds: 180),
      ),
    );

    expect(res.source, CueSource.fallback);
  });

  test('6. Malformed JSON returns fallback without throwing', () async {
    stubHttp((uri) async => http.Response('<<<bad json>>>', 200));

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v6',
        title: 'Bad',
        artist: 'A',
        duration: Duration(seconds: 180),
      ),
    );

    expect(res.source, CueSource.fallback);
  });

  test('7a. MV offset confident shifts LRC cues by SponsorBlock intro', () async {
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') {
        return http.Response(
          jsonEncode(<Object>[
            <String, dynamic>{
              'segment': [0.0, 20.0],
              'category': 'music_offtopic',
            },
            <String, dynamic>{
              'segment': [215.0, 240.0],
              'category': 'music_offtopic',
            },
          ]),
          200,
        );
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 7,
          'trackName': 'MV',
          'artistName': 'A',
          'duration': 196.0,
          'instrumental': false,
          'syncedLyrics': '[00:12.00] V1\n[02:55.00] Last\n[03:00.00]\n',
        }),
        200,
      );
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v7a',
        title: 'MV (Official MV)',
        artist: 'A',
        duration: Duration(seconds: 240),
      ),
    );

    expect(res.source, CueSource.lrclibWithSponsorBlock);
    expect(res.vocalStart, const Duration(seconds: 32));
    expect(res.vocalEnd, const Duration(seconds: 200));
    expect(res.outroStart, const Duration(milliseconds: 202500));
  });

  test('7b. MV offset unconfident discards LRC cues and keeps skipSegments', () async {
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') {
        return http.Response(
          jsonEncode(<Object>[
            <String, dynamic>{
              'segment': [0.0, 20.0],
              'category': 'music_offtopic',
            },
          ]),
          200,
        );
      }
      return http.Response(
        jsonEncode(<String, dynamic>{
          'id': 8,
          'trackName': 'Long MV',
          'artistName': 'A',
          'duration': 190.0,
          'instrumental': false,
          'syncedLyrics': '[00:10.00] First\n[02:50.00] Last\n[02:55.00]\n',
        }),
        200,
      );
    });

    final res = await resolver.resolve(
      const CueResolveRequest(
        videoId: 'v7b',
        title: 'Long MV',
        artist: 'A',
        duration: Duration(seconds: 300),
      ),
    );

    expect(res.source, CueSource.sponsorBlockOnly);
    expect(res.skipSegments.length, 1);
    expect(res.outroStart, isNull);
  });

  test('8. Search fallback picks closest duration and caches by videoId', () async {
    var lrcCalls = 0;
    stubHttp((uri) async {
      if (uri.host == 'sponsor.ajay.app') return http.Response('404', 404);
      lrcCalls++;
      if (uri.path == '/api/get') return http.Response('404', 404);
      return http.Response(
        jsonEncode(<Object>[
          <String, dynamic>{
            'id': 10,
            'trackName': 'Hit',
            'artistName': 'B',
            'duration': 250.0,
            'instrumental': false,
            'syncedLyrics': '[00:30.00] Wrong\n[00:35.00]\n',
          },
          <String, dynamic>{
            'id': 11,
            'trackName': 'Hit',
            'artistName': 'B',
            'duration': 202.0,
            'instrumental': false,
            'syncedLyrics': '[00:18.00] Right\n[00:22.00]\n',
          },
        ]),
        200,
      );
    });

    const req = CueResolveRequest(
      videoId: 'v8',
      title: 'Hit (Lyrics)',
      artist: 'B',
      duration: Duration(seconds: 200),
    );

    final first = await resolver.resolve(req);
    final second = await resolver.resolve(req);

    expect(first.vocalStart, const Duration(seconds: 18));
    expect(second, equals(first));
    expect(lrcCalls, 2);
  });
}