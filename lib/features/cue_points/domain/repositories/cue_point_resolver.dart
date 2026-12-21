import '../entities/cue_points.dart';

class CueResolveRequest {
  const CueResolveRequest({
    required this.videoId,
    required this.title,
    required this.artist,
    required this.duration,
    this.album,
    this.defaultVocalStart = Duration.zero,
    this.tailPadding = const Duration(milliseconds: 2500),
  });

  final String videoId;
  final String title;
  final String artist;
  final Duration duration;
  final String? album;
  final Duration defaultVocalStart;
  final Duration tailPadding;
}

abstract interface class CuePointResolver {
  Future<CuePoints> resolve(CueResolveRequest request);

  void clearCache();
}
