import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../domain/entities/deck_state.dart';
import '../../domain/entities/playback_snapshot.dart';
import '../widgets/cue_seekbar.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapAsync = ref.watch(playbackSnapshotProvider);
    final engine = ref.read(dualDeckEngineProvider);
    final snap = snapAsync.asData?.value ?? PlaybackSnapshot.initial();
    final track = snap.currentTrack;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        children: <Widget>[
          _DeckAndAutoMixBar(snapshot: snap),
          const Spacer(),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              width: 260,
              height: 260,
              child: track?.artworkUrl != null
                  ? CachedNetworkImage(
                      imageUrl: track!.artworkUrl!,
                      fit: BoxFit.cover,
                      placeholder: (_, _) => const ColoredBox(
                        color: Color(0xFF1F1F24),
                        child: Center(child: Icon(Icons.music_note, size: 56)),
                      ),
                      errorWidget: (_, _, _) => const ColoredBox(
                        color: Color(0xFF1F1F24),
                        child: Center(child: Icon(Icons.music_note, size: 56)),
                      ),
                    )
                  : const ColoredBox(
                      color: Color(0xFF1F1F24),
                      child: Center(child: Icon(Icons.music_note, size: 64)),
                    ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            track?.title ?? 'ยังไม่ได้เลือกเพลง',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            track?.artist ?? 'ค้นหาเพลงจากแท็บ Search เพื่อเริ่มเล่น',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: Colors.white60),
          ),
          const SizedBox(height: 24),
          CueSeekbar(
            position: snap.position,
            duration: snap.duration,
            vocalStart: snap.currentCues?.vocalStart,
            outroTrigger: snap.outroTriggerPoint,
            onSeek: engine.seek,
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              IconButton(
                iconSize: 34,
                onPressed: track == null ? null : engine.skipToPrevious,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              const SizedBox(width: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(18),
                ),
                onPressed: track == null
                    ? null
                    : () => snap.isPlaying ? engine.pause() : engine.play(),
                child: Icon(
                  snap.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 36,
                ),
              ),
              const SizedBox(width: 16),
              IconButton(
                iconSize: 34,
                onPressed: snap.nextTrack == null ? null : engine.skipToNext,
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
          const Spacer(),
          OutlinedButton.icon(
            onPressed: () => _showQueueSheet(context, snap),
            icon: const Icon(Icons.queue_music_rounded),
            label: Text('คิวเพลง (${snap.queue.length})'),
          ),
        ],
      ),
    );
  }

  void _showQueueSheet(BuildContext context, PlaybackSnapshot snap) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF18181C),
      builder: (_) {
        if (snap.queue.isEmpty) {
          return const SizedBox(
            height: 200,
            child: Center(child: Text('คิวเพลงว่าง')),
          );
        }
        return ListView.builder(
          itemCount: snap.queue.length,
          itemBuilder: (ctx, i) {
            final item = snap.queue[i];
            final isCurrent = i == snap.currentIndex;
            return ListTile(
              leading: Icon(
                isCurrent ? Icons.graphic_eq_rounded : Icons.music_note_rounded,
                color: isCurrent ? const Color(0xFF34D399) : Colors.white54,
              ),
              title: Text(
                item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${item.artist} • ${formatDuration(item.duration)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
          },
        );
      },
    );
  }
}

class _DeckAndAutoMixBar extends StatelessWidget {
  const _DeckAndAutoMixBar({required this.snapshot});

  final PlaybackSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final deckLabel = snapshot.activeDeckId == DeckId.deckA ? 'Deck A' : 'Deck B';
    final status = snapshot.automixStatus;

    final statusText = switch (status.phase) {
      AutoMixPhase.off => 'AutoMix Off',
      AutoMixPhase.loading => 'AutoMix Loading...',
      AutoMixPhase.crossfading => 'AutoMix Crossfading...',
      AutoMixPhase.ready =>
        'AutoMix Ready • เข้าท่อนร้องที่ ${formatDuration(status.nextVocalStart)}',
      AutoMixPhase.fallback => status.message ?? 'AutoMix Fallback (-8s)',
      AutoMixPhase.idle => 'AutoMix Standby',
    };

    return Row(
      children: <Widget>[
        Chip(
          label: Text(deckLabel),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            statusText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: status.phase == AutoMixPhase.ready ||
                          status.phase == AutoMixPhase.crossfading
                      ? const Color(0xFF34D399)
                      : Colors.white70,
                ),
          ),
        ),
      ],
    );
  }
}