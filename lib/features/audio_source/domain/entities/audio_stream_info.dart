class AudioStreamInfo {
  const AudioStreamInfo({
    required this.url,
    required this.container,
    required this.codec,
    this.bitrateKbps,
    this.expiresAt,
    this.headers = const <String, String>{},
  });

  final Uri url;
  final String container;
  final String codec;
  final int? bitrateKbps;
  final DateTime? expiresAt;
  final Map<String, String> headers;

  bool isExpired({
    DateTime? now,
    Duration safetyMargin = const Duration(seconds: 60),
  }) {
    final expiry = expiresAt ?? _parseExpireParam(url);
    if (expiry == null) return false;
    final current = (now ?? DateTime.now()).toUtc();
    return !current.add(safetyMargin).isBefore(expiry.toUtc());
  }

  static DateTime? _parseExpireParam(Uri uri) {
    final raw = uri.queryParameters['expire'];
    if (raw == null) return null;
    final epochSeconds = int.tryParse(raw);
    if (epochSeconds == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      epochSeconds * 1000,
      isUtc: true,
    );
  }
}