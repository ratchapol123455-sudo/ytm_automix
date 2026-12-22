class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.title,
    required this.itemCount,
    this.thumbnailUrl,
    this.isLikedSongs = false,
  });

  final String id;
  final String title;
  final int itemCount;
  final String? thumbnailUrl;
  final bool isLikedSongs;
}
