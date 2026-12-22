import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../../app/di/providers.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../audio_source/presentation/pages/youtube_login_page.dart';
import '../../../cue_points/domain/entities/cue_points.dart';
import '../../data/audio/dual_deck_audio_engine.dart';
import '../../domain/entities/deck_state.dart';
import '../../domain/entities/playback_snapshot.dart';
import '../widgets/cue_seekbar.dart';

class PlayerPage extends ConsumerWidget {
  const PlayerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(historyProvider);
    final snapAsync = ref.watch(playbackSnapshotProvider);
    final engine = ref.read(dualDeckEngineProvider);
    final snap = snapAsync.asData?.value ?? PlaybackSnapshot.initial();
    final track = snap.currentTrack;
    final isLoading = snap.stateOf(snap.activeDeckId) == DeckState.loading;
    final isLiked = track != null && history.isLiked(track.videoId);
    final hasLyrics = (snap.currentCues?.lyrics.isNotEmpty ?? false);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxHeight < 620;
        final artSize = isCompact ? 120.0 : 240.0;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 24).clamp(0.0, double.infinity),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                _DeckAndAutoMixBar(snapshot: snap),
                SizedBox(height: isCompact ? 10 : 20),
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    width: artSize,
                    height: artSize,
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
          SizedBox(height: isCompact ? 8 : 18),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      track?.title ?? 'ยังไม่ได้เลือกเพลง',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      track?.artist ?? 'ค้นหาเพลงจากแท็บ Search เพื่อเริ่มเล่น',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: Colors.white60),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: isLiked ? 'เลิกถูกใจ' : 'ถูกใจเพลงนี้',
                onPressed: track == null
                    ? null
                    : () => ref.read(historyProvider.notifier).toggleLike(track),
                icon: Icon(
                  isLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: isLiked ? const Color(0xFF34D399) : Colors.white70,
                ),
              ),
            ],
          ),
          if (isLoading)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'กำลังโหลดเสียง...',
                style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 12),
              ),
            ),
          if (!isLoading && snap.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    snap.errorMessage!,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFF6B6B),
                      fontSize: 12,
                    ),
                  ),
                  if (snap.errorMessage!.contains('LOGIN_REQUIRED') ||
                      snap.errorMessage!.contains('not a bot') ||
                      snap.errorMessage!.contains('ล็อกอิน'))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: FilledButton.icon(
                        onPressed: () async {
                          final done = await Navigator.of(context).push<bool>(
                            MaterialPageRoute<bool>(
                              builder: (_) => const YouTubeLoginPage(),
                            ),
                          );
                          if (done == true && snap.queue.isNotEmpty) {
                            await engine.playQueue(
                              snap.queue,
                              startIndex: snap.currentIndex < 0
                                  ? 0
                                  : snap.currentIndex,
                            );
                          }
                        },
                        icon: const Icon(Icons.login_rounded, size: 18),
                        label: const Text('ล็อกอิน YouTube (แก้ติดบอท)'),
                      ),
                    ),
                ],
              ),
            ),
          SizedBox(height: isCompact ? 6 : 14),
          CueSeekbar(
            position: snap.position,
            duration: snap.duration,
            vocalStart: snap.currentCues?.vocalStart,
            outroTrigger: snap.outroTriggerPoint,
            onSeek: engine.seek,
          ),
          SizedBox(height: isCompact ? 6 : 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: <Widget>[
              IconButton(
                tooltip: 'สุ่มเพลง (Shuffle)',
                onPressed: snap.queue.length <= 1 ? null : engine.toggleShuffle,
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: snap.shuffleEnabled
                      ? const Color(0xFF34D399)
                      : Colors.white60,
                ),
              ),
              IconButton(
                iconSize: 34,
                onPressed: track == null ? null : engine.skipToPrevious,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(16),
                ),
                onPressed: (track == null || isLoading)
                    ? null
                    : () => snap.isPlaying ? engine.pause() : engine.play(),
                child: isLoading
                    ? const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.black,
                        ),
                      )
                    : Icon(
                        snap.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 34,
                      ),
              ),
              IconButton(
                iconSize: 34,
                onPressed: snap.nextTrack == null ? null : engine.skipToNext,
                icon: const Icon(Icons.skip_next_rounded),
              ),
              IconButton(
                tooltip: 'เล่นซ้ำ (Repeat)',
                onPressed: track == null ? null : engine.cycleRepeatMode,
                icon: Icon(
                  snap.repeatMode == RepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: snap.repeatMode == RepeatMode.off
                      ? Colors.white60
                      : const Color(0xFF34D399),
                ),
              ),
            ],
          ),
          SizedBox(height: isCompact ? 12 : 20),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: track == null
                    ? null
                    : () => _showLyricsSheet(context),
                icon: Icon(
                  Icons.lyrics_rounded,
                  size: 18,
                  color: hasLyrics ? const Color(0xFF34D399) : null,
                ),
                label: const Text('เนื้อเพลง'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showQueueSheet(context, engine),
                icon: const Icon(Icons.queue_music_rounded, size: 18),
                label: Text('คิว (${snap.queue.length})'),
              ),
              OutlinedButton.icon(
                onPressed: track == null
                    ? null
                    : () async {
                        final added = await ref
                            .read(historyProvider.notifier)
                            .appendRadioTracks(track);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              added > 0
                                  ? 'เพิ่มเพลงแนะนำ Radio $added เพลงเข้าคิวแล้ว'
                                  : 'ไม่พบเพลงแนะนำเพิ่มเติมสำหรับเพลงนี้',
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.radio_rounded, size: 18),
                label: const Text('Radio'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showSpeedSheet(context, snap, engine),
                icon: const Icon(Icons.speed_rounded, size: 18),
                label: Text('${snap.playbackSpeed.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}x'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showSleepTimerSheet(context, snap, engine),
                icon: Icon(
                  Icons.bedtime_outlined,
                  size: 18,
                  color: (snap.sleepTimerRemaining != null ||
                          snap.sleepAfterCurrentTrack)
                      ? const Color(0xFF34D399)
                      : null,
                ),
                label: Text(_sleepLabel(snap)),
              ),
            ],
          ),
        ],
            ),
          ),
        );
      },
    );
  }

  String _sleepLabel(PlaybackSnapshot snap) {
    if (snap.sleepAfterCurrentTrack) return 'จบเพลงนี้';
    final rem = snap.sleepTimerRemaining;
    if (rem == null) return 'ตั้งเวลา';
    return formatDuration(rem);
  }

  void _showLyricsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141418),
      builder: (_) => const _SyncedLyricsSheet(),
    );
  }

  void _showQueueSheet(BuildContext context, DualDeckAudioEngine engine) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF18181C),
      builder: (_) => _QueueSheet(engine: engine),
    );
  }

  void _showSpeedSheet(
    BuildContext context,
    PlaybackSnapshot snap,
    DualDeckAudioEngine engine,
  ) {
    const speeds = <double>[0.75, 0.9, 1.0, 1.15, 1.25, 1.5];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF18181C),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'ความเร็วในการเล่น',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            ...speeds.map(
              (s) => ListTile(
                title: Text('${s}x${s == 1.0 ? ' (ปกติ)' : ''}'),
                trailing: (snap.playbackSpeed - s).abs() < 0.01
                    ? const Icon(Icons.check_rounded, color: Color(0xFF34D399))
                    : null,
                onTap: () {
                  engine.setPlaybackSpeed(s);
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showSleepTimerSheet(
    BuildContext context,
    PlaybackSnapshot snap,
    DualDeckAudioEngine engine,
  ) {
    const presets = <int>[15, 30, 45, 60];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF18181C),
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'ตั้งเวลาปิดเพลง (Sleep Timer)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            ...presets.map(
              (mins) => ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text('$mins นาที'),
                onTap: () {
                  engine.setSleepTimer(Duration(minutes: mins));
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.music_off_outlined),
              title: const Text('หยุดเมื่อจบเพลงนี้'),
              onTap: () {
                engine.setSleepTimerEndOfTrack();
                Navigator.of(sheetCtx).pop();
              },
            ),
            if (snap.sleepTimerRemaining != null || snap.sleepAfterCurrentTrack)
              ListTile(
                leading: const Icon(Icons.close_rounded, color: Color(0xFFFF6B6B)),
                title: const Text(
                  'ปิดตัวตั้งเวลา',
                  style: TextStyle(color: Color(0xFFFF6B6B)),
                ),
                onTap: () {
                  engine.setSleepTimer(null);
                  Navigator.of(sheetCtx).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _SyncedLyricsSheet extends ConsumerWidget {
  const _SyncedLyricsSheet();

  int _activeLineIndex(List<LyricLine> lines, Duration pos) {
    var active = -1;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].timestamp <= pos) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap =
        ref.watch(playbackSnapshotProvider).asData?.value ?? PlaybackSnapshot.initial();
    final engine = ref.read(dualDeckEngineProvider);
    final lyrics = snap.currentCues?.lyrics ?? const <LyricLine>[];
    final activeIdx = _activeLineIndex(lyrics, snap.position);

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.68,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'เนื้อเพลงซิงค์เวลา (LRCLIB)',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (snap.currentTrack != null)
                        Text(
                          snap.currentTrack!.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white60,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: lyrics.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'ไม่พบเนื้อเพลงซิงค์เวลาสำหรับเพลงนี้ใน LRCLIB',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white60),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    itemCount: lyrics.length,
                    itemBuilder: (_, i) {
                      final line = lyrics[i];
                      final isCurrent = i == activeIdx;
                      return InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => engine.seek(line.timestamp),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 4,
                          ),
                          child: Text(
                            line.text,
                            style: TextStyle(
                              fontSize: isCurrent ? 20 : 16,
                              fontWeight: isCurrent
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                              color: isCurrent
                                  ? const Color(0xFF34D399)
                                  : Colors.white54,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _QueueSheet extends ConsumerWidget {
  const _QueueSheet({required this.engine});

  final DualDeckAudioEngine engine;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap =
        ref.watch(playbackSnapshotProvider).asData?.value ?? PlaybackSnapshot.initial();

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.62,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'คิวเพลง (${snap.queue.length}) • ลากเพื่อสลับลำดับ',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: snap.queue.isEmpty
                ? const Center(child: Text('คิวเพลงว่าง'))
                : ReorderableListView.builder(
                    itemCount: snap.queue.length,
                    onReorderItem: engine.moveQueueItem,
                    itemBuilder: (ctx, i) {
                      final item = snap.queue[i];
                      final isCurrent = i == snap.currentIndex;
                      return ListTile(
                        key: ValueKey<String>('${item.videoId}_$i'),
                        leading: Icon(
                          isCurrent
                              ? Icons.graphic_eq_rounded
                              : Icons.drag_handle_rounded,
                          color: isCurrent
                              ? const Color(0xFF34D399)
                              : Colors.white54,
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
                        trailing: isCurrent
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () => engine.removeFromQueue(i),
                              ),
                        onTap: () {
                          Navigator.of(context).pop();
                          engine.playQueue(snap.queue, startIndex: i);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _DeckAndAutoMixBar extends StatelessWidget {
  const _DeckAndAutoMixBar({required this.snapshot});

  final PlaybackSnapshot snapshot;

  String? _formatQualityBadge() {
    final info = snapshot.currentStreamInfo;
    if (info == null) return null;
    final codecRaw = info.codec.toLowerCase();
    final codec = codecRaw.contains('mp4a') || codecRaw.contains('aac')
        ? 'AAC'
        : codecRaw.contains('opus')
            ? 'OPUS'
            : info.container.toUpperCase();
    final kbps = info.bitrateKbps;
    return kbps != null && kbps > 0 ? '$codec ${kbps}k' : codec;
  }

  @override
  Widget build(BuildContext context) {
    final deckLabel = snapshot.activeDeckId == DeckId.deckA ? 'Deck A' : 'Deck B';
    final status = snapshot.automixStatus;
    final qualityBadge = _formatQualityBadge();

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
        if (qualityBadge != null) ...<Widget>[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF222228),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              qualityBadge,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Color(0xFF34D399),
              ),
            ),
          ),
        ],
      ],
    );
  }
}