/// Parses ISO-8601 durations returned by YouTube Data API v3 (e.g. `PT3M54S`, `PT1H2M5S`).
class IsoDurationParser {
  const IsoDurationParser();

  static final RegExp _pattern = RegExp(
    r'^P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?$',
  );

  Duration parse(String? raw) {
    if (raw == null || raw.isEmpty) return Duration.zero;
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return Duration.zero;

    final days = int.tryParse(match.group(1) ?? '') ?? 0;
    final hours = int.tryParse(match.group(2) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(3) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(4) ?? '') ?? 0;
    return Duration(
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds,
    );
  }
}
