import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/entities/automix_settings.dart';
import '../../domain/repositories/settings_repository.dart';

class SharedPrefsSettingsRepository implements SettingsRepository {
  SharedPrefsSettingsRepository({required this.prefs});

  static const String _kEnabled = 'automix_enabled';
  static const String _kCrossfade = 'automix_crossfade_seconds';
  static const String _kLeadIn = 'automix_lead_in_seconds';
  static const String _kOutroTrim = 'automix_outro_trim';
  static const String _kAudioQuality = 'audio_quality_v1';

  final SharedPreferences prefs;

  @override
  AutoMixSettings load() {
    return AutoMixSettings(
      enabled: prefs.getBool(_kEnabled) ?? true,
      crossfadeSeconds: (prefs.getDouble(_kCrossfade) ?? 8.0).clamp(2.0, 10.0),
      leadInSeconds: (prefs.getDouble(_kLeadIn) ?? 1.5).clamp(0.0, 3.0),
      outroTrimEnabled: prefs.getBool(_kOutroTrim) ?? true,
      audioQuality: AudioQuality.fromName(prefs.getString(_kAudioQuality)),
    );
  }

  @override
  Future<void> save(AutoMixSettings settings) async {
    await prefs.setBool(_kEnabled, settings.enabled);
    await prefs.setDouble(_kCrossfade, settings.crossfadeSeconds);
    await prefs.setDouble(_kLeadIn, settings.leadInSeconds);
    await prefs.setBool(_kOutroTrim, settings.outroTrimEnabled);
    await prefs.setString(_kAudioQuality, settings.audioQuality.name);
  }
}