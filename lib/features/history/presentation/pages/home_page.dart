import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../audio_source/domain/entities/track.dart';
import '../../domain/entities/history_entry.dart';
import '../../domain/services/recommendation_scorer.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({
    super.key,
    required this.onTrackStarted,
    required this.onOpenSearch,
  });

  final VoidCallback onTrackStarted;
  final VoidCallback onOpenSearch;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const RecommendationScorer _scorer = RecommendationScorer();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(recommendationsProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<HistoryState>(historyProvider, (prev, next) {
      final wasEmpty = prev == null || prev.playHistory.isEmpty;
      final isNowNonEmpty = next.playHistory.isNotEmpty;
      final becameEmpty = prev != null &&
          prev.playHistory.isNotEmpty &&
          next.playHistory.isEmpty;
      if ((wasEmpty && isNowNonEmpty) || becameEmpty) {
        ref.read(recommendationsProvider.notifier).refresh();
      }
    });

    final history = ref.watch(historyProvider);
    final recsAsync = ref.watch(recommendationsProvider);
    final engine = ref.read(dualDeckEngineProvider);

    final recent = history.playHistory.take(15).toList(growable: false);
    final mostPlayed = _scorer.rankMostPlayed(history.playHistory, limit: 10);

    if (recent.isEmpty && history.likedTracks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.auto_awesome_rounded,
                size: 56,
                color: Color(0xFF34D399),
              ),
              const SizedBox(height: 16),
              Text(
                'ยินดีต้อนรับสู่ YTM AutoMix',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'เริ่มฟังเพลงแรกของคุณ แล้วหน้าแรกจะเก็บประวัติการฟัง เพลงที่ฟังบ่อย และจัดเพลงแนะนำสไตล์ YouTube Music ให้อัตโนมัติ',
                style: TextStyle(color: Colors.white60, fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: widget.onOpenSearch,
                icon: const Icon(Icons.search_rounded),
                label: const Text('ไปค้นหาเพลงแรก'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(recommendationsProvider.notifier).refresh(),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Autoplay Radio อัตโนมัติ'),
              subtitle: const Text(
                'เติมเพลงแนะนำจาก YouTube ต่อท้ายคิวให้มิกซ์ต่อเนื่องเมื่อเพลงใกล้หมด',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              value: history.autoplayRadioEnabled,
              onChanged: (v) =>
                  ref.read(historyProvider.notifier).setAutoplayRadio(v),
            ),
          ),
          const Divider(height: 16),
          if (history.likedTracks.isNotEmpty) ...<Widget>[
            _SectionHeader(
              title: 'เพลงที่ถูกใจ (${history.likedTracks.length})',
              actionLabel: 'เล่นทั้งหมด',
              onAction: () {
                engine.playQueue(history.likedTracks);
                widget.onTrackStarted();
              },
            ),
            SizedBox(
              height: 168,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: history.likedTracks.take(15).length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) {
                  final track = history.likedTracks[i];
                  return _HorizontalTrackCard(
                    entry: PlayHistoryEntry(
                      track: track,
                      playCount: 1,
                      lastPlayedAt: DateTime.now().toUtc(),
                    ),
                    onTap: () {
                      engine.playQueue(history.likedTracks, startIndex: i);
                      widget.onTrackStarted();
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (recent.isNotEmpty) ...<Widget>[
          _SectionHeader(
            title: 'ฟังอีกครั้ง (ประวัติการฟัง)',
            actionLabel: 'ล้างประวัติ',
            onAction: () =>
                ref.read(historyProvider.notifier).clearPlayHistory(),
          ),
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: recent.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (ctx, i) {
                final entry = recent[i];
                return _HorizontalTrackCard(
                  entry: entry,
                  onTap: () {
                    engine.playQueue(
                      recent.map((e) => e.track).toList(growable: false),
                      startIndex: i,
                    );
                    widget.onTrackStarted();
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          ],
          _SectionHeader(
            title: 'เพลงที่ฟังบ่อย',
            actionLabel: 'เล่นมิกซ์ทั้งหมด',
            onAction: mostPlayed.isEmpty
                ? null
                : () {
                    engine.playQueue(
                      mostPlayed.map((e) => e.track).toList(growable: false),
                    );
                    widget.onTrackStarted();
                  },
          ),
          ...mostPlayed.take(6).map(
                (entry) => ListTile(
                  leading: _TrackThumb(url: entry.track.artworkUrl),
                  title: Text(
                    entry.track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${entry.track.artist} • เล่น ${entry.playCount} ครั้ง',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.play_arrow_rounded),
                    onPressed: () {
                      engine.playQueue(<Track>[entry.track]);
                      widget.onTrackStarted();
                    },
                  ),
                  onTap: () {
                    engine.playQueue(<Track>[entry.track]);
                    widget.onTrackStarted();
                  },
                ),
              ),
          const SizedBox(height: 16),
          _SectionHeader(
            title: 'แนะนำสำหรับคุณ (YouTube Up Next)',
            actionLabel: 'รีเฟรช',
            onAction: () =>
                ref.read(recommendationsProvider.notifier).refresh(),
          ),
          recsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                'โหลดเพลงแนะนำไม่สำเร็จ: $err',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
            data: (tracks) {
              if (tracks.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text(
                    'ยังไม่มีเพลงแนะนำ ลองกดรีเฟรชหรือฟังเพิ่มอีกสักเพลงครับ',
                    style: TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                );
              }
              return Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.radio_rounded),
                        label: Text(
                          'เล่น Radio แนะนำ (${tracks.length} เพลง)',
                        ),
                        onPressed: () {
                          engine.playQueue(tracks);
                          widget.onTrackStarted();
                        },
                      ),
                    ),
                  ),
                  ...tracks.asMap().entries.map(
                        (item) => ListTile(
                          leading: _TrackThumb(url: item.value.artworkUrl),
                          title: Text(
                            item.value.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${item.value.artist} • ${formatDuration(item.value.duration)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () {
                            engine.playQueue(tracks, startIndex: item.key);
                            widget.onTrackStarted();
                          },
                          trailing: IconButton(
                            tooltip: 'Add to Queue',
                            icon: const Icon(Icons.playlist_add_rounded),
                            onPressed: () => engine.addToQueue(item.value),
                          ),
                        ),
                      ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

class _HorizontalTrackCard extends StatelessWidget {
  const _HorizontalTrackCard({required this.entry, required this.onTap});

  final PlayHistoryEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 118,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 118,
                height: 118,
                child: entry.track.artworkUrl != null
                    ? CachedNetworkImage(
                        imageUrl: entry.track.artworkUrl!,
                        fit: BoxFit.cover,
                        placeholder: (_, _) => const ColoredBox(
                          color: Color(0xFF222228),
                          child: Icon(Icons.music_note, size: 36),
                        ),
                        errorWidget: (_, _, _) => const ColoredBox(
                          color: Color(0xFF222228),
                          child: Icon(Icons.music_note, size: 36),
                        ),
                      )
                    : const ColoredBox(
                        color: Color(0xFF222228),
                        child: Icon(Icons.music_note, size: 36),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              entry.track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            Text(
              entry.track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackThumb extends StatelessWidget {
  const _TrackThumb({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: 48,
        height: 48,
        child: url != null
            ? CachedNetworkImage(
                imageUrl: url!,
                fit: BoxFit.cover,
                placeholder: (_, _) => const ColoredBox(
                  color: Color(0xFF222228),
                  child: Icon(Icons.music_note),
                ),
                errorWidget: (_, _, _) => const ColoredBox(
                  color: Color(0xFF222228),
                  child: Icon(Icons.music_note),
                ),
              )
            : const ColoredBox(
                color: Color(0xFF222228),
                child: Icon(Icons.music_note),
              ),
      ),
    );
  }
}
