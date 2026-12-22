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
  bool _loadingPlaylist = false;
  List<Track>? _playlistTracks;
  String? _playlistError;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _looksLikePlaylist(String input) {
    final lower = input.toLowerCase();
    return lower.contains('list=') || lower.contains('/playlist');
  }

  void _clearQuery() {
    _controller.clear();
    setState(() {
      _playlistTracks = null;
      _playlistError = null;
      _loadingPlaylist = false;
    });
    ref.read(searchResultsProvider.notifier).search('');
  }

  Future<void> _submit(String raw) async {
    final query = raw.trim();
    if (query.isEmpty) {
      _clearQuery();
      return;
    }

    await ref.read(historyProvider.notifier).recordSearch(query);

    if (_looksLikePlaylist(query)) {
      setState(() {
        _loadingPlaylist = true;
        _playlistError = null;
        _playlistTracks = null;
      });
      try {
        final tracks =
            await ref.read(audioSourceRepositoryProvider).fetchPlaylistTracks(
                  query,
                );
        if (!mounted) return;
        setState(() {
          _loadingPlaylist = false;
          _playlistTracks = tracks;
          if (tracks.isEmpty) {
            _playlistError = 'ไม่พบเพลงในเพลย์ลิสต์นี้ (อาจเป็นแบบส่วนตัว)';
          }
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _loadingPlaylist = false;
          _playlistError = 'โหลดเพลย์ลิสต์ไม่สำเร็จ: $e';
        });
      }
      return;
    }

    setState(() {
      _playlistTracks = null;
      _playlistError = null;
      _loadingPlaylist = false;
    });
    await ref.read(searchResultsProvider.notifier).search(query);
  }

  @override
  Widget build(BuildContext context) {
    final resultsAsync = ref.watch(searchResultsProvider);
    final history = ref.watch(historyProvider);
    final engine = ref.read(dualDeckEngineProvider);
    final playlistTracks = _playlistTracks;

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onChanged: (value) {
              if (value.trim().isEmpty) {
                setState(() {
                  _playlistTracks = null;
                  _playlistError = null;
                  _loadingPlaylist = false;
                });
                ref.read(searchResultsProvider.notifier).search('');
              } else {
                setState(() {});
              }
            },
            onSubmitted: _submit,
            decoration: InputDecoration(
              hintText: 'ค้นหาเพลง หรือวางลิงก์เพลย์ลิสต์ YouTube...',
              filled: true,
              fillColor: const Color(0xFF18181C),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (_controller.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: _clearQuery,
                    ),
                  IconButton(
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _submit(_controller.text),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_loadingPlaylist)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_playlistError != null)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_playlistError!, textAlign: TextAlign.center),
              ),
            ),
          )
        else if (playlistTracks != null)
          Expanded(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.playlist_play_rounded),
                      label: Text(
                        'เล่นทั้งเพลย์ลิสต์ (${playlistTracks.length} เพลง)',
                      ),
                      onPressed: () {
                        engine.playQueue(playlistTracks);
                        widget.onTrackStarted();
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: _buildTrackList(
                    playlistTracks,
                    engine,
                    isPlaylist: true,
                  ),
                ),
              ],
            ),
          )
        else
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
                  return _buildSearchHistory(history.searchHistory);
                }
                return _buildTrackList(tracks, engine, isPlaylist: false);
              },
            ),
          ),
      ],
    );
  }

  Widget _buildSearchHistory(List<String> queries) {
    if (queries.isEmpty) {
      return const Center(
        child: Text('พิมพ์ชื่อเพลง หรือวางลิงก์เพลย์ลิสต์เพื่อเริ่มฟัง'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'ประวัติการค้นหา',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white70,
                  ),
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(historyProvider.notifier).clearSearchHistory(),
                child: const Text('ล้างทั้งหมด'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: queries.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (ctx, i) {
              final q = queries[i];
              return ListTile(
                leading: const Icon(Icons.history_rounded, color: Colors.white54),
                title: Text(q, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  _controller.text = q;
                  _submit(q);
                },
                trailing: IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () =>
                      ref.read(historyProvider.notifier).removeSearch(q),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTrackList(
    List<Track> tracks,
    dynamic engine, {
    required bool isPlaylist,
  }) {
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
            engine.playQueue(isPlaylist ? tracks.sublist(i) : <Track>[track]);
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
  }
}
