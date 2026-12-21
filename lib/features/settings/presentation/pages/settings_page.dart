import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        SwitchListTile(
          title: const Text('เปิดใช้งาน AutoMix'),
          subtitle: const Text('Crossfade อัตโนมัติแบบซ้อนท่อนร้อง'),
          value: settings.enabled,
          onChanged: (v) => notifier.update(settings.copyWith(enabled: v)),
        ),
        const Divider(),
        ListTile(
          title: Text(
            'ความยาว Crossfade: ${settings.crossfadeSeconds.toStringAsFixed(1)} วินาที',
          ),
          subtitle: Slider(
            value: settings.crossfadeSeconds,
            min: 2.0,
            max: 10.0,
            divisions: 16,
            onChanged: settings.enabled
                ? (v) => notifier.update(settings.copyWith(crossfadeSeconds: v))
                : null,
          ),
        ),
        ListTile(
          title: Text(
            'Lead-in ก่อนท่อนร้อง: ${settings.leadInSeconds.toStringAsFixed(1)} วินาที',
          ),
          subtitle: Slider(
            value: settings.leadInSeconds,
            min: 0.0,
            max: 3.0,
            divisions: 12,
            onChanged: settings.enabled
                ? (v) => notifier.update(settings.copyWith(leadInSeconds: v))
                : null,
          ),
        ),
        SwitchListTile(
          title: const Text('ตัด Outro อัตโนมัติ (Outro Trim)'),
          subtitle: const Text('เริ่ม Crossfade ตั้งแต่ท้ายท่อนร้องแทนรอท้ายไฟล์'),
          value: settings.outroTrimEnabled,
          onChanged: settings.enabled
              ? (v) => notifier.update(settings.copyWith(outroTrimEnabled: v))
              : null,
        ),
      ],
    );
  }
}