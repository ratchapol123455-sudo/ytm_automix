class NormalizedTrackQuery {
  const NormalizedTrackQuery({
    required this.trackName,
    required this.artistName,
  });

  final String trackName;
  final String artistName;
}

class TitleNormalizer {
  const TitleNormalizer();

  static final RegExp _bracketedNoisePattern = RegExp(
    r'[\(\[\{]\s*(?:'
    r'official\s*(?:music\s*)?(?:video|mv|m/v|audio|lyric(?:s)?(?:\s*video)?|visualizer)?'
    r'|music\s*video|mv|m/v|lyric(?:s)?(?:\s*video)?|audio|visualizer|hd|4k|hq|remastered(?:\s*\d{4})?'
    r'|(?:feat|ft|featuring|with)\.?\s+[^\)\]\}]*'
    r')\s*[\)\]\}]',
    caseSensitive: false,
  );

  static final RegExp _trailingNoisePattern = RegExp(
    r'\s*(?:[-–—|/]|//)\s*(?:'
    r'official\s*(?:music\s*)?(?:video|mv|m/v|audio|lyric(?:s)?(?:\s*video)?|visualizer)?'
    r'|music\s*video|mv|m/v|lyric(?:s)?(?:\s*video)?|audio|hd|4k'
    r')\s*$',
    caseSensitive: false,
  );

  static final RegExp _trailingFeatPattern = RegExp(
    r'\s+(?:feat|ft|featuring)\.?\s+.+$',
    caseSensitive: false,
  );

  static final RegExp _artistTopicSuffix = RegExp(
    r'\s*[-–—]\s*topic\s*$',
    caseSensitive: false,
  );

  static final RegExp _artistOfficialSuffix = RegExp(
    r'\s+official\s*$',
    caseSensitive: false,
  );

  static final RegExp _multiSpace = RegExp(r'\s+');

  NormalizedTrackQuery normalize({
    required String rawTitle,
    required String rawArtist,
  }) {
    var artist = rawArtist
        .replaceAll(_artistTopicSuffix, '')
        .replaceAll(_artistOfficialSuffix, '')
        .replaceAll(_multiSpace, ' ')
        .trim();

    var title = rawTitle;

    if (artist.isNotEmpty) {
      final escapedArtist = RegExp.escape(artist);
      final artistPrefix = RegExp(
        '^$escapedArtist\\s*[-–—:]\\s*',
        caseSensitive: false,
      );
      title = title.replaceFirst(artistPrefix, '');
    }

    String previous;
    do {
      previous = title;
      title = title
          .replaceAll(_bracketedNoisePattern, ' ')
          .replaceAll(_trailingNoisePattern, '')
          .replaceAll(_trailingFeatPattern, '')
          .replaceAll(_multiSpace, ' ')
          .trim();
    } while (title != previous);

    if (title.isEmpty) {
      title = rawTitle.replaceAll(_multiSpace, ' ').trim();
    }
    if (artist.isEmpty) {
      artist = rawArtist.replaceAll(_multiSpace, ' ').trim();
    }

    return NormalizedTrackQuery(trackName: title, artistName: artist);
  }
}
