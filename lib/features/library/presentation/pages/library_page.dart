import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/di/providers.dart';
import '../../../../core/utils/duration_formatter.dart';
import '../../../audio_source/domain/entities/track.dart';
import '../../domain/entities/user_playlist.dart';
import '../../domain/entities/youtube_auth_state.dart';

class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({super.key, required this.onTrackStarted});

  final VoidCallback onTrackStarted;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  final TextEditingController _clientIdCtrl = TextEditingController();
  final TextEditingController _clientSecretCtrl = TextEditingController();
  final TextEditingController _tokenCtrl = TextEditingController();

  bool _useManualToken = false;
  bool _busy = false;
  String? _error;
  DeviceAuthChallenge? _challenge;

  List<UserPlaylist>? _playlists;
  UserPlaylist? _selectedPlaylist;
  List<Track>? _playlistTracks;
  bool _loadingTracks = false;

  @override
  void initState() {
    super.initState();
    final auth = ref.read(youtubeAuthProvider);
    if (auth.clientId != null) _clientIdCtrl.text = auth.clientId!;
    if (auth.clientSecret != null) _clientSecretCtrl.text = auth.clientSecret!;
    if (auth.isSignedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadPlaylists());
    }
  }

  @override
  void dispose() {
    _clientIdCtrl.dispose();
    _clientSecretCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<String> _ensureValidToken() async {
    final notifier = ref.read(youtubeAuthProvider.notifier);
    return notifier.getValidAccessToken();
  }

  Future<void> _startDeviceFlow() async {
    final clientId = _clientIdCtrl.text.trim();
    final clientSecret = _clientSecretCtrl.text.trim();
    if (clientId.isEmpty || clientSecret.isEmpty) {
      setState(() {
        _error = 'กรุณากรอก Client ID และ Client Secret (ประเภท TV / Limited Input)';
      });
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _challenge = null;
    });
    try {
      final challenge = await ref
          .read(youtubeLibraryRepositoryProvider)
          .startDeviceAuth(clientId: clientId);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _challenge = challenge;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _completeDeviceFlow() async {
    final challenge = _challenge;
    if (challenge == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(youtubeLibraryRepositoryProvider);
      final authState = await repo.pollDeviceToken(
        clientId: _clientIdCtrl.text.trim(),
        clientSecret: _clientSecretCtrl.text.trim(),
        deviceCode: challenge.deviceCode,
      );
      if (!mounted) return;
      if (authState == null) {
        setState(() {
          _busy = false;
          _error = 'ยังไม่ได้กดยืนยันบนเว็บ กรุณากรอกรหัส ${challenge.userCode} ที่ ${challenge.verificationUrl} แล้วลองกดอีกครั้ง';
        });
        return;
      }

      await ref.read(youtubeAuthProvider.notifier).signInWithState(authState);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _challenge = null;
      });
      await _loadPlaylists();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _signInWithManualToken() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _error = 'กรุณาวาง OAuth Access Token ก่อน');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(youtubeAuthProvider.notifier).signInWithAccessToken(token);
      if (!mounted) return;
      _tokenCtrl.clear();
      setState(() => _busy = false);
      await _loadPlaylists();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadPlaylists() async {
    setState(() {
      _busy = true;
      _error = null;
      _selectedPlaylist = null;
      _playlistTracks = null;
    });
    try {
      final token = await _ensureValidToken();
      final list = await ref
          .read(youtubeLibraryRepositoryProvider)
          .fetchMyPlaylists(token);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _playlists = list;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$e';
      });
    }
  }

  Future<void> _openPlaylist(UserPlaylist playlist) async {
    setState(() {
      _selectedPlaylist = playlist;
      _playlistTracks = null;
      _loadingTracks = true;
      _error = null;
    });
    try {
      final token = await _ensureValidToken();
      final tracks = await ref
          .read(youtubeLibraryRepositoryProvider)
          .fetchPlaylistTracks(accessToken: token, playlistId: playlist.id);
      if (!mounted) return;
      setState(() {
        _loadingTracks = false;
        _playlistTracks = tracks;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingTracks = false;
        _error = '$e';
      });
    }
  }

  Future<void> _signOut() async {
    await ref.read(youtubeAuthProvider.notifier).signOut();
    if (!mounted) return;
    setState(() {
      _playlists = null;
      _selectedPlaylist = null;
      _playlistTracks = null;
      _challenge = null;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(youtubeAuthProvider);
    if (!auth.isSignedIn) {
      return _buildSignInView(context);
    }
    if (_selectedPlaylist != null) {
      return _buildPlaylistDetailView(context, _selectedPlaylist!);
    }
    return _buildPlaylistsView(context, auth);
  }

  Widget _buildSignInView(BuildContext context) {
    final challenge = _challenge;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        const Icon(
          Icons.account_circle_rounded,
          size: 56,
          color: Color(0xFF34D399),
        ),
        const SizedBox(height: 12),
        Text(
          'เชื่อมบัญชี Google / YouTube',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        const Text(
          'ดึงเพลงที่ถูกใจ (Liked Songs) และเพลย์ลิสต์ส่วนตัวของคุณเข้ามาเล่น AutoMix ได้โดยตรง',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white60, fontSize: 13),
        ),
        const SizedBox(height: 20),
        SegmentedButton<bool>(
          segments: const <ButtonSegment<bool>>[
            ButtonSegment<bool>(
              value: false,
              label: Text('ล็อกอิน Google'),
              icon: Icon(Icons.login_rounded),
            ),
            ButtonSegment<bool>(
              value: true,
              label: Text('วาง Token ด่วน'),
              icon: Icon(Icons.key_rounded),
            ),
          ],
          selected: <bool>{_useManualToken},
          onSelectionChanged: (s) {
            setState(() {
              _useManualToken = s.first;
              _error = null;
            });
          },
        ),
        const SizedBox(height: 20),
        if (_useManualToken) ...<Widget>[
          const Text(
            'วาง Access Token จาก Google OAuth Playground (เลือกสิทธิ์ youtube.readonly)',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _tokenCtrl,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'ya29.a0...',
              filled: true,
              fillColor: const Color(0xFF18181C),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _signInWithManualToken,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_circle_outline_rounded),
            label: const Text('เชื่อมต่อบัญชี YouTube'),
          ),
        ] else ...<Widget>[
          const Text(
            'ใช้ Google OAuth Client ประเภท "TVs and Limited Input devices" จาก Google Cloud Console (ใช้ได้กับ iPad Sideloadly โดยไม่ติด Bundle ID)',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _clientIdCtrl,
            decoration: InputDecoration(
              labelText: 'Google OAuth Client ID',
              filled: true,
              fillColor: const Color(0xFF18181C),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _clientSecretCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'Google OAuth Client Secret',
              filled: true,
              fillColor: const Color(0xFF18181C),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _startDeviceFlow,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.qr_code_rounded),
            label: const Text('ขอรหัสยืนยันจาก Google'),
          ),
          if (challenge != null) ...<Widget>[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF18181C),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF34D399)),
              ),
              child: Column(
                children: <Widget>[
                  Text(
                    '1. เปิดเว็บ ${challenge.verificationUrl}',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '2. กรอกรหัสนี้และกดอนุญาตด้วยอีเมลของคุณ:',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    challenge.userCode,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 3,
                      color: Color(0xFF34D399),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: challenge.userCode),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('คัดลอกรหัสแล้ว')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('คัดลอกรหัส'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _busy ? null : _completeDeviceFlow,
                        child: const Text('ยืนยันเสร็จแล้ว'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
        if (_error != null) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12),
          ),
        ],
      ],
    );
  }

  Widget _buildPlaylistsView(BuildContext context, YouTubeAuthState auth) {
    final playlists = _playlists ?? const <UserPlaylist>[];
    return Column(
      children: <Widget>[
        ListTile(
          leading: CircleAvatar(
            backgroundColor: const Color(0xFF222228),
            backgroundImage: auth.channelAvatarUrl != null
                ? CachedNetworkImageProvider(auth.channelAvatarUrl!)
                : null,
            child: auth.channelAvatarUrl == null
                ? const Icon(Icons.person_rounded)
                : null,
          ),
          title: Text(
            auth.channelTitle ?? 'บัญชี YouTube ของฉัน',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: const Text(
            'เชื่อมต่อแล้ว • YouTube Data API v3',
            style: TextStyle(color: Color(0xFF34D399), fontSize: 12),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              IconButton(
                tooltip: 'รีเฟรช',
                onPressed: _busy ? null : _loadPlaylists,
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: 'ออกจากระบบ',
                onPressed: _signOut,
                icon: const Icon(Icons.logout_rounded),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        if (_busy)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(
            child: ListView.separated(
              itemCount: playlists.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final pl = playlists[i];
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: pl.isLikedSongs
                          ? const ColoredBox(
                              color: Color(0xFF34D399),
                              child: Icon(
                                Icons.favorite_rounded,
                                color: Colors.black,
                              ),
                            )
                          : pl.thumbnailUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: pl.thumbnailUrl!,
                                  fit: BoxFit.cover,
                                )
                              : const ColoredBox(
                                  color: Color(0xFF222228),
                                  child: Icon(Icons.playlist_play_rounded),
                                ),
                    ),
                  ),
                  title: Text(
                    pl.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    pl.isLikedSongs
                        ? 'เพลงที่กดถูกใจทั้งหมด'
                        : '${pl.itemCount} เพลง',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _openPlaylist(pl),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildPlaylistDetailView(
    BuildContext context,
    UserPlaylist playlist,
  ) {
    final engine = ref.read(dualDeckEngineProvider);
    final tracks = _playlistTracks ?? const <Track>[];

    return Column(
      children: <Widget>[
        ListTile(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => setState(() {
              _selectedPlaylist = null;
              _playlistTracks = null;
              _error = null;
            }),
          ),
          title: Text(
            playlist.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            _loadingTracks ? 'กำลังโหลดรายการเพลง...' : '${tracks.length} เพลง',
          ),
        ),
        if (!_loadingTracks && tracks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text('เล่นทั้งเพลย์ลิสต์ (${tracks.length} เพลง)'),
                onPressed: () {
                  engine.playQueue(tracks);
                  widget.onTrackStarted();
                },
              ),
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFFF6B6B), fontSize: 12),
              textAlign: TextAlign.center,
            ),
          ),
        if (_loadingTracks)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (tracks.isEmpty)
          const Expanded(
            child: Center(child: Text('ไม่พบเพลงในเพลย์ลิสต์นี้')),
          )
        else
          Expanded(
            child: ListView.separated(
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
                    engine.playQueue(tracks, startIndex: i);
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
            ),
          ),
      ],
    );
  }
}
