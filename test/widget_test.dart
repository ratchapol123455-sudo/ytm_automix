import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ytm_automix/features/playback/presentation/widgets/cue_seekbar.dart';

void main() {
  testWidgets('CueSeekbar renders vocal and outro marker labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CueSeekbar(
            position: const Duration(seconds: 30),
            duration: const Duration(seconds: 180),
            vocalStart: const Duration(seconds: 18),
            outroTrigger: const Duration(seconds: 170),
            onSeek: (_) {},
          ),
        ),
      ),
    );

    expect(find.text('0:30'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('Vocal 0:18'), findsOneWidget);
    expect(find.text('Outro 2:50'), findsOneWidget);
  });
}