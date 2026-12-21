class Track {
  const Track({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.duration,
    this.album,
    this.artworkUrl,
  });

  final String videoId;
  final String title;
  final String artist;
  final Duration duration;
  final String? album;
  final String? artworkUrl;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Track &&
        other.videoId == videoId &&
        other.title == title &&
        other.artist == artist &&
        other.duration == duration &&
        other.album == album &&
        other.artworkUrl == artworkUrl;
  }

  @override
  int get hashCode =>
      Object.hash(videoId, title, artist, duration, album, artworkUrl);
}