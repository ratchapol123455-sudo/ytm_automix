class LrcLibTrackDto {
  const LrcLibTrackDto({
    required this.id,
    required this.trackName,
    required this.artistName,
    this.albumName,
    this.durationSeconds,
    required this.instrumental,
    this.syncedLyrics,
    this.plainLyrics,
  });

  final int id;
  final String trackName;
  final String artistName;
  final String? albumName;
  final double? durationSeconds;
  final bool instrumental;
  final String? syncedLyrics;
  final String? plainLyrics;

  Duration? get duration => durationSeconds == null
      ? null
      : Duration(milliseconds: (durationSeconds! * 1000).round());

  static LrcLibTrackDto? tryFromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final idRaw = raw['id'];
    final id = idRaw is num ? idRaw.toInt() : 0;
    final trackName = raw['trackName'] is String ? raw['trackName'] as String : '';
    final artistName =
        raw['artistName'] is String ? raw['artistName'] as String : '';
    final albumName = raw['albumName'] is String ? raw['albumName'] as String : null;
    final durationRaw = raw['duration'];
    final durationSeconds = durationRaw is num ? durationRaw.toDouble() : null;
    final instrumental = raw['instrumental'] is bool
        ? raw['instrumental'] as bool
        : false;
    final syncedLyrics =
        raw['syncedLyrics'] is String ? raw['syncedLyrics'] as String : null;
    final plainLyrics =
        raw['plainLyrics'] is String ? raw['plainLyrics'] as String : null;

    return LrcLibTrackDto(
      id: id,
      trackName: trackName,
      artistName: artistName,
      albumName: albumName,
      durationSeconds: durationSeconds,
      instrumental: instrumental,
      syncedLyrics: syncedLyrics,
      plainLyrics: plainLyrics,
    );
  }
}
