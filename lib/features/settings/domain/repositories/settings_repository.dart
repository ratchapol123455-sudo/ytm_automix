import '../entities/automix_settings.dart';

abstract interface class SettingsRepository {
  AutoMixSettings load();
  Future<void> save(AutoMixSettings settings);
}