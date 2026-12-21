import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../audio_source/domain/entities/track.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, required this.onTrackStarted});

  final VoidCallback onTrackStarted;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resultsAsync = ref.watch(searchResultsProvider);
    final engine = ref.read(dualDeckEngineProvider);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (q) =>
                ref.read(searchResultsProvider.notifier).search(q),
            decoration: InputDecoration(
              hintText: 'ค้นหาเพลง YouTube / YouTube Music...',
              filled: true,
              fillColor: const Color(0xFF18181C),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: IconButton(
                icon: const Icon(Icons.search_rounded),
                onPressed: () => ref
                    .read(searchResultsProvider.notifier)
                    .search(_controller.text),
              ),
            ),
          ),
        ),
        Expanded(
          child: resultsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('ค้นหาไม่สำเร็จ: $err'),
              ),
            ),
            data: (tracks) {
              if (tracks.isEmpty) {
                return const Center(
                  child: Text('พิมพ์ชื่อเพลงหรือศิลปินเพื่อเริ่มค้นหา'),
                );
              }
              return ListView.separated(
                itemCount: tracks.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (ctx, i) {
                  final track = tracks[i];
                  return ListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: track.artworkUrl != null
                            ? CachedNetworkImage(
                                imageUrl: track.artworkUrl!,
                                fit: BoxFit.cover,
                              )
                            : const ColoredBox(
                                color: Color(0xFF222228),
                                child: Icon(Icons.music_note),
                              ),
                      ),
                    ),
                    title: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${track.artist} • ${formatDuration(track.duration)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      engine.playQueue(<Track>[track]);
                      widget.onTrackStarted();
                    },
                    trailing: PopupMenuButton<String>(
                      onSelected: (action) {
                        if (action == 'next') {
                          engine.playNextInQueue(track);
                        } else if (action == 'queue') {
                          engine.addToQueue(track);
                        }
                      },
                      itemBuilder: (_) => const <PopupMenuEntry<String>>[
                        PopupMenuItem<String>(
                          value: 'next',
                          child: Text('Play Next'),
                        ),
                        PopupMenuItem<String>(
                          value: 'queue',
                          child: Text('Add to Queue'),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}