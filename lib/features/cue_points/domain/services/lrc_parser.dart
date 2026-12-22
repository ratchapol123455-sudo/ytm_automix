import '../entities/cue_points.dart';

class ParsedLrcCues {
  const ParsedLrcCues({
    required this.vocalStart,
    required this.vocalEnd,
    required this.outroStart,
    required this.usedTrailingEmptyLine,
    this.lyrics = const <LyricLine>[],
  });

  final Duration vocalStart;
  final Duration vocalEnd;
  final Duration outroStart;
  final bool usedTrailingEmptyLine;
  final List<LyricLine> lyrics;
}

class _TimedLine {
  const _TimedLine({
    required this.timestamp,
    required this.text,
    required this.isEmpty,
    required this.isCredit,
  });

  final Duration timestamp;
  final String text;
  final bool isEmpty;
  final bool isCredit;

  bool get isRealLyric => !isEmpty && !isCredit;
}

class LrcParser {
  const LrcParser();

  static final RegExp _timestampPattern = RegExp(
    r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]',
  );

  static final RegExp _offsetTagPattern = RegExp(
    r'^\s*\[offset:\s*([+-]?\d+)\s*\]\s*$',
    caseSensitive: false,
  );

  static final RegExp _metadataOnlyTagPattern = RegExp(
    r'^\s*\[(?:ti|ar|al|au|by|length|re|ve|id):.*\]\s*$',
    caseSensitive: false,
  );

  static final RegExp _symbolOnlyPattern = RegExp(
    r'^[\s♪♫♬♭♯•·\-–—_.*~…()\[\]{}|/\\]+$',
  );

  static final RegExp _creditLinePattern = RegExp(
    r'^(?:'
    r'(?:lyricist|lyrics|composer|composed|written|produced|arranged|mixed|mastered|music|vocals|artist|title|album|performer|producer|作词|作曲|编曲|制作人|演唱|คำร้อง|ทำนอง|เรียบเรียง)\s*[:：]'
    r'|(?:written|produced|composed|arranged|lyrics|music)\s+by\b'
    r'|(?:\(|\[)?\s*instrumental\s*(?:\)|\])?$'
    r')',
    caseSensitive: false,
  );

  static const Duration _defaultSingleLineDuration = Duration(seconds: 3);

  ParsedLrcCues? parse(
    String? syncedLyrics, {
    Duration tailPadding = const Duration(milliseconds: 2500),
    Duration? trackDuration,
  }) {
    if (syncedLyrics == null || syncedLyrics.trim().isEmpty) {
      return null;
    }

    var offsetMs = 0;
    final rawLines = syncedLyrics.split(RegExp(r'\r?\n'));
    final timedLines = <_TimedLine>[];

    for (final line in rawLines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      final offsetMatch = _offsetTagPattern.firstMatch(trimmed);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1)!) ?? 0;
        continue;
      }

      if (_metadataOnlyTagPattern.hasMatch(trimmed)) {
        continue;
      }

      final matches = _timestampPattern.allMatches(trimmed).toList();
      if (matches.isEmpty) continue;

      final content = trimmed.replaceAll(_timestampPattern, '').trim();
      final isEmpty = content.isEmpty;
      final isCredit = !isEmpty && _isCreditOrNonVocal(content);

      for (final match in matches) {
        final minutes = int.tryParse(match.group(1) ?? '');
        final seconds = int.tryParse(match.group(2) ?? '');
        if (minutes == null || seconds == null || seconds >= 60) {
          continue;
        }
        final fracRaw = match.group(3);
        final millis =
            fracRaw == null ? 0 : (int.tryParse(fracRaw.padRight(3, '0')) ?? 0);

        final rawMs = (minutes * 60 + seconds) * 1000 + millis;
        final adjustedMs = rawMs - offsetMs;
        final timestamp = Duration(milliseconds: adjustedMs < 0 ? 0 : adjustedMs);

        timedLines.add(
          _TimedLine(
            timestamp: timestamp,
            text: content,
            isEmpty: isEmpty,
            isCredit: isCredit,
          ),
        );
      }
    }

    if (timedLines.isEmpty) return null;

    timedLines.sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final realLyrics = <_TimedLine>[];
    var lastRealLyricIndex = -1;

    for (var i = 0; i < timedLines.length; i++) {
      if (timedLines[i].isRealLyric) {
        realLyrics.add(timedLines[i]);
        lastRealLyricIndex = i;
      }
    }

    if (realLyrics.isEmpty) return null;

    final vocalStart = realLyrics.first.timestamp;
    final lastLyric = realLyrics.last;

    Duration? trailingEmptyTimestamp;
    for (var i = lastRealLyricIndex + 1; i < timedLines.length; i++) {
      final candidate = timedLines[i];
      if (candidate.isEmpty && candidate.timestamp > lastLyric.timestamp) {
        trailingEmptyTimestamp = candidate.timestamp;
        break;
      }
    }

    final bool usedTrailingEmptyLine;
    Duration vocalEnd;
    if (trailingEmptyTimestamp != null) {
      usedTrailingEmptyLine = true;
      vocalEnd = trailingEmptyTimestamp;
    } else {
      usedTrailingEmptyLine = false;
      final medianLineDuration = _computeMedianLineDuration(realLyrics);
      vocalEnd = lastLyric.timestamp + medianLineDuration;
    }

    if (trackDuration != null && vocalEnd > trackDuration) {
      vocalEnd = trackDuration;
    }

    var outroStart = vocalEnd + tailPadding;
    if (trackDuration != null && outroStart > trackDuration) {
      outroStart = trackDuration;
    }

    final lyricLines = realLyrics
        .map((l) => LyricLine(timestamp: l.timestamp, text: l.text))
        .toList(growable: false);

    return ParsedLrcCues(
      vocalStart: vocalStart,
      vocalEnd: vocalEnd,
      outroStart: outroStart,
      usedTrailingEmptyLine: usedTrailingEmptyLine,
      lyrics: lyricLines,
    );
  }

  bool _isCreditOrNonVocal(String content) {
    if (_symbolOnlyPattern.hasMatch(content)) return true;
    if (_creditLinePattern.hasMatch(content)) return true;
    return false;
  }

  Duration _computeMedianLineDuration(List<_TimedLine> lyrics) {
    if (lyrics.length < 2) {
      return _defaultSingleLineDuration;
    }

    final intervalsMs = <int>[];
    for (var i = 0; i < lyrics.length - 1; i++) {
      final diffMs =
          lyrics[i + 1].timestamp.inMilliseconds - lyrics[i].timestamp.inMilliseconds;
      if (diffMs > 0) {
        intervalsMs.add(diffMs);
      }
    }

    if (intervalsMs.isEmpty) {
      return _defaultSingleLineDuration;
    }

    intervalsMs.sort();
    final mid = intervalsMs.length ~/ 2;
    final medianMs = intervalsMs.length.isOdd
        ? intervalsMs[mid]
        : (intervalsMs[mid - 1] + intervalsMs[mid]) ~/ 2;

    return Duration(milliseconds: medianMs);
  }
}
