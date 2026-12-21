class SkipSegment {
  const SkipSegment({
    required this.start,
    required this.end,
    required this.category,
  });

  final Duration start;
  final Duration end;
  final String category;

  Duration get duration => end > start ? end - start : Duration.zero;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SkipSegment &&
        other.start == start &&
        other.end == end &&
        other.category == category;
  }

  @override
  int get hashCode => Object.hash(start, end, category);

  @override
  String toString() =>
      'SkipSegment(start: $start, end: $end, category: $category)';
}
