import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_automix/features/cue_points/domain/services/lrc_parser.dart';
import 'package:ytm_automix/features/cue_points/domain/services/title_normalizer.dart';

void main() {
  const parser = LrcParser();
  const normalizer = TitleNormalizer();

  group('TitleNormalizer', () {
    test('strips Official MV, Lyrics, feat., and Topic suffix', () {
      final result = normalizer.normalize(
        rawTitle: 'The Weeknd - Blinding Lights (Official Music Video) [feat. Rosalia]',
        rawArtist: 'The Weeknd - Topic',
      );

      expect(result.artistName, 'The Weeknd');
      expect(result.trackName, 'Blinding Lights');
    });

    test('strips trailing noise separated by pipe or hyphen', () {
      final result = normalizer.normalize(
        rawTitle: 'Night Dancer | Official MV',
        rawArtist: 'imase Official',
      );

      expect(result.artistName, 'imase');
      expect(result.trackName, 'Night Dancer');
    });
  });

  group('LrcParser', () {
    test('parses normal LRC, skips metadata/credits, estimates vocalEnd via median', () {
      const lrc = '''
[ti:Test Song]
[ar:Test Artist]
[00:02.00] Written by: Someone
[00:05.00] ♪
[00:10.00] Line one
[00:14.00] Line two
[00:19.00] Line three
[00:23.00] Last line
''';

      final parsed = parser.parse(
        lrc,
        trackDuration: const Duration(seconds: 60),
      );

      expect(parsed, isNotNull);
      expect(parsed!.usedTrailingEmptyLine, isFalse);
      expect(parsed.vocalStart, const Duration(seconds: 10));
      expect(parsed.vocalEnd, const Duration(seconds: 27));
      expect(parsed.outroStart, const Duration(milliseconds: 29500));
    });

    test('uses trailing empty timestamped line for vocalEnd', () {
      const lrc = '''
[00:12.50] First line
[00:16.50] Second line
[02:40.00] Final lyric line
[02:44.20]
''';

      final parsed = parser.parse(
        lrc,
        trackDuration: const Duration(seconds: 200),
      );

      expect(parsed, isNotNull);
      expect(parsed!.usedTrailingEmptyLine, isTrue);
      expect(parsed.vocalStart, const Duration(milliseconds: 12500));
      expect(parsed.vocalEnd, const Duration(milliseconds: 164200));
      expect(parsed.outroStart, const Duration(milliseconds: 166700));
    });

    test('returns null on malformed or credit-only LRC', () {
      expect(parser.parse('not an lrc file at all'), isNull);
      expect(parser.parse('[00:99.00] Invalid seconds'), isNull);
      expect(parser.parse('[00:05.00] Composer: Test\n[00:10.00] ♪'), isNull);
    });
  });
}
