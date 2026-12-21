import '../../domain/entities/skip_segment.dart';

class SponsorBlockSegmentDto {
  const SponsorBlockSegmentDto({
    required this.startSeconds,
    required this.endSeconds,
    required this.category,
  });

  final double startSeconds;
  final double endSeconds;
  final String category;

  SkipSegment toEntity() {
    return SkipSegment(
      start: Duration(milliseconds: (startSeconds * 1000).round()),
      end: Duration(milliseconds: (endSeconds * 1000).round()),
      category: category,
    );
  }

  static SponsorBlockSegmentDto? tryFromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final segment = raw['segment'];
    final category = raw['category'];
    if (segment is! List || segment.length < 2 || category is! String) {
      return null;
    }
    final startRaw = segment[0];
    final endRaw = segment[1];
    if (startRaw is! num || endRaw is! num) return null;

    final start = startRaw.toDouble();
    final end = endRaw.toDouble();
    if (start < 0 || end <= start) return null;

    return SponsorBlockSegmentDto(
      startSeconds: start,
      endSeconds: end,
      category: category,
    );
  }
}
