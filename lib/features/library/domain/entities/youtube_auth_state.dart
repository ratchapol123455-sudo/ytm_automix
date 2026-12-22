class YouTubeAuthState {
  const YouTubeAuthState({
    this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.channelTitle,
    this.channelAvatarUrl,
    this.clientId,
    this.clientSecret,
  });

  static const YouTubeAuthState signedOut = YouTubeAuthState();

  final String? accessToken;
  final String? refreshToken;
  final DateTime? expiresAt;
  final String? channelTitle;
  final String? channelAvatarUrl;
  final String? clientId;
  final String? clientSecret;

  bool get isSignedIn => accessToken != null && accessToken!.isNotEmpty;

  bool isExpired({DateTime? now}) {
    final exp = expiresAt;
    if (exp == null) return false;
    final current = (now ?? DateTime.now()).toUtc();
    return !current.add(const Duration(seconds: 60)).isBefore(exp.toUtc());
  }

  YouTubeAuthState copyWith({
    String? accessToken,
    String? refreshToken,
    DateTime? expiresAt,
    String? channelTitle,
    String? channelAvatarUrl,
    String? clientId,
    String? clientSecret,
  }) {
    return YouTubeAuthState(
      accessToken: accessToken ?? this.accessToken,
      refreshToken: refreshToken ?? this.refreshToken,
      expiresAt: expiresAt ?? this.expiresAt,
      channelTitle: channelTitle ?? this.channelTitle,
      channelAvatarUrl: channelAvatarUrl ?? this.channelAvatarUrl,
      clientId: clientId ?? this.clientId,
      clientSecret: clientSecret ?? this.clientSecret,
    );
  }
}

class DeviceAuthChallenge {
  const DeviceAuthChallenge({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUrl,
    required this.intervalSeconds,
    required this.expiresInSeconds,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUrl;
  final int intervalSeconds;
  final int expiresInSeconds;
}
