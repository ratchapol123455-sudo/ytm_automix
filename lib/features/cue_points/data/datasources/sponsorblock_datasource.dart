import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/entities/skip_segment.dart';
import '../dtos/sponsorblock_segment_dto.dart';

class SponsorBlockDataSource {
  SponsorBlockDataSource({
    required this.client,
    this.timeout = const Duration(seconds: 5),
  });

  static const String _host = 'sponsor.ajay.app';

  final http.Client client;
  final Duration timeout;

  Future<List<SkipSegment>> getMusicOfftopicSegments(String videoId) async {
    final uri = Uri.https(_host, '/api/skipSegments', <String, String>{
      'videoID': videoId,
      'categories': '["music_offtopic"]',
    });

    final response = await client.get(
      uri,
      headers: const <String, String>{'Accept': 'application/json'},
    ).timeout(timeout);

    if (response.statusCode == 404 ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      return const <SkipSegment>[];
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const <SkipSegment>[];

    final segments = decoded
        .map(SponsorBlockSegmentDto.tryFromJson)
        .whereType<SponsorBlockSegmentDto>()
        .where((dto) => dto.category == 'music_offtopic')
        .map((dto) => dto.toEntity())
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    if (segments.length < 2) return segments;

    final merged = <SkipSegment>[segments.first];
    for (var i = 1; i < segments.length; i++) {
      final current = segments[i];
      final last = merged.last;
      if (current.start <= last.end) {
        merged[merged.length - 1] = SkipSegment(
          start: last.start,
          end: current.end > last.end ? current.end : last.end,
          category: last.category,
        );
      } else {
        merged.add(current);
      }
    }
    return merged;
  }
}