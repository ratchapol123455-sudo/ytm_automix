import '../../../audio_source/domain/entities/track.dart';

class PlayHistoryEntry {
  const PlayHistoryEntry({
    required this.track,
    required this.playCount,
    required this.lastPlayedAt,
  });

  final Track track;
  final int playCount;
  final DateTime lastPlayedAt;

  PlayHistoryEntry copyWith({
    Track? track,
    int? playCount,
    DateTime? lastPlayedAt,
  }) {
    return PlayHistoryEntry(
      track: track ?? this.track,
      playCount: playCount ?? this.playCount,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'videoId': track.videoId,
        'title': track.title,
        'artist': track.artist,
        'durationMs': track.duration.inMilliseconds,
        'album': track.album,
        'artworkUrl': track.artworkUrl,
        'playCount': playCount,
        'lastPlayedAtMs': lastPlayedAt.toUtc().millisecondsSinceEpoch,
      };

  static PlayHistoryEntry? fromJson(Map<String, dynamic> json) {
    final track = trackFromJson(json);
    if (track == null) return null;
    final playCount = (json['playCount'] as num?)?.toInt() ?? 1;
    final lastPlayedMs = (json['lastPlayedAtMs'] as num?)?.toInt() ?? 0;
    return PlayHistoryEntry(
      track: track,
      playCount: playCount < 1 ? 1 : playCount,
      lastPlayedAt: DateTime.fromMillisecondsSinceEpoch(
        lastPlayedMs,
        isUtc: true,
      ),
    );
  }

  static Map<String, dynamic> trackToJson(Track track) => <String, dynamic>{
        'videoId': track.videoId,
        'title': track.title,
        'artist': track.artist,
        'durationMs': track.duration.inMilliseconds,
        'album': track.album,
        'artworkUrl': track.artworkUrl,
      };

  static Track? trackFromJson(Map<String, dynamic> json) {
    final videoId = json['videoId'] as String?;
    final title = json['title'] as String?;
    final artist = json['artist'] as String?;
    if (videoId == null || videoId.isEmpty || title == null || artist == null) {
      return null;
    }
    final durationMs = (json['durationMs'] as num?)?.toInt() ?? 0;
    return Track(
      videoId: videoId,
      title: title,
      artist: artist,
      duration: Duration(milliseconds: durationMs),
      album: json['album'] as String?,
      artworkUrl: json['artworkUrl'] as String?,
    );
  }
}

class HistoryState {
  const HistoryState({
    this.searchHistory = const <String>[],
    this.playHistory = const <PlayHistoryEntry>[],
    this.likedTracks = const <Track>[],
    this.autoplayRadioEnabled = true,
  });

  final List<String> searchHistory;
  final List<PlayHistoryEntry> playHistory;
  final List<Track> likedTracks;
  final bool autoplayRadioEnabled;

  bool isLiked(String videoId) =>
      likedTracks.any((t) => t.videoId == videoId);

  HistoryState copyWith({
    List<String>? searchHistory,
    List<PlayHistoryEntry>? playHistory,
    List<Track>? likedTracks,
    bool? autoplayRadioEnabled,
  }) {
    return HistoryState(
      searchHistory: searchHistory ?? this.searchHistory,
      playHistory: playHistory ?? this.playHistory,
      likedTracks: likedTracks ?? this.likedTracks,
      autoplayRadioEnabled: autoplayRadioEnabled ?? this.autoplayRadioEnabled,
    );
  }
}
