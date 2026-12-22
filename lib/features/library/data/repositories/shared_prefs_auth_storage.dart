import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/youtube_auth_state.dart';

class SharedPrefsAuthStorage {
  const SharedPrefsAuthStorage({required this.prefs});

  static const String _kAccessToken = 'yt_auth_access_token';
  static const String _kRefreshToken = 'yt_auth_refresh_token';
  static const String _kExpiresAtMs = 'yt_auth_expires_at_ms';
  static const String _kChannelTitle = 'yt_auth_channel_title';
  static const String _kChannelAvatar = 'yt_auth_channel_avatar';
  static const String _kClientId = 'yt_auth_client_id';
  static const String _kClientSecret = 'yt_auth_client_secret';

  final SharedPreferences prefs;

  YouTubeAuthState load() {
    final accessToken = prefs.getString(_kAccessToken);
    final expMs = prefs.getInt(_kExpiresAtMs);
    return YouTubeAuthState(
      accessToken: accessToken,
      refreshToken: prefs.getString(_kRefreshToken),
      expiresAt: expMs != null
          ? DateTime.fromMillisecondsSinceEpoch(expMs, isUtc: true)
          : null,
      channelTitle: prefs.getString(_kChannelTitle),
      channelAvatarUrl: prefs.getString(_kChannelAvatar),
      clientId: prefs.getString(_kClientId),
      clientSecret: prefs.getString(_kClientSecret),
    );
  }

  Future<void> save(YouTubeAuthState state) async {
    await _setOrRemove(_kAccessToken, state.accessToken);
    await _setOrRemove(_kRefreshToken, state.refreshToken);
    await _setOrRemove(_kChannelTitle, state.channelTitle);
    await _setOrRemove(_kChannelAvatar, state.channelAvatarUrl);
    await _setOrRemove(_kClientId, state.clientId);
    await _setOrRemove(_kClientSecret, state.clientSecret);
    if (state.expiresAt != null) {
      await prefs.setInt(
        _kExpiresAtMs,
        state.expiresAt!.toUtc().millisecondsSinceEpoch,
      );
    } else {
      await prefs.remove(_kExpiresAtMs);
    }
  }

  Future<void> clear({bool keepClientCredentials = true}) async {
    await prefs.remove(_kAccessToken);
    await prefs.remove(_kRefreshToken);
    await prefs.remove(_kExpiresAtMs);
    await prefs.remove(_kChannelTitle);
    await prefs.remove(_kChannelAvatar);
    if (!keepClientCredentials) {
      await prefs.remove(_kClientId);
      await prefs.remove(_kClientSecret);
    }
  }

  Future<void> _setOrRemove(String key, String? value) async {
    if (value != null && value.isNotEmpty) {
      await prefs.setString(key, value);
    } else {
      await prefs.remove(key);
    }
  }
}
