import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';
import '../../domain/entities/automix_settings.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          '2-Deck AutoMix & Vocal-Cue',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('เปิดใช้งาน AutoMix'),
          subtitle: const Text('Crossfade อัตโนมัติแบบซ้อนท่อนร้อง'),
          value: settings.enabled,
          onChanged: (v) => notifier.update(settings.copyWith(enabled: v)),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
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
          contentPadding: EdgeInsets.zero,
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
          contentPadding: EdgeInsets.zero,
          title: const Text('ตัด Outro อัตโนมัติ (Outro Trim)'),
          subtitle: const Text('เริ่ม Crossfade ตั้งแต่ท้ายท่อนร้องแทนรอท้ายไฟล์'),
          value: settings.outroTrimEnabled,
          onChanged: settings.enabled
              ? (v) => notifier.update(settings.copyWith(outroTrimEnabled: v))
              : null,
        ),
        const Divider(height: 28),
        Text(
          'คุณภาพเสียงสตรีม (YouTube Audio)',
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        const Text(
          'มีผลกับเพลงถัดไปที่โหลด (YouTube ให้สูงสุด AAC ~128–256 kbps บน iOS และ Opus ~160 kbps บน Android)',
          style: TextStyle(color: Colors.white60, fontSize: 12),
        ),
        const SizedBox(height: 8),
        ...AudioQuality.values.map(
          (q) {
            final selected = settings.audioQuality == q;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: selected ? const Color(0xFF34D399) : Colors.white54,
              ),
              title: Text(q.label),
              subtitle: Text(
                q.subtitle,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              onTap: () => notifier.update(settings.copyWith(audioQuality: q)),
            );
          },
        ),
      ],
    );
  }
}