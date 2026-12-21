import 'dart:async';

import 'package:audio_service/audio_service.dart';

import '../../../audio_source/domain/entities/track.dart';
import '../../domain/entities/deck_state.dart';
import '../../domain/entities/playback_snapshot.dart';
import 'dual_deck_audio_engine.dart';

/// MediaSession เดียวสำหรับ Lock Screen, Notification และปุ่มหูฟัง
/// อัปเดต metadata เป็นเพลง incoming ทันทีเมื่อเริ่ม crossfade
class AutoMixAudioHandler extends BaseAudioHandler with SeekHandler {
  AutoMixAudioHandler({required this.engine}) {
    _sub = engine.snapshotStream.listen(_syncMediaSession);
  }

  final DualDeckAudioEngine engine;
  late final StreamSubscription<PlaybackSnapshot> _sub;
  String? _lastMediaItemId;

  void _syncMediaSession(PlaybackSnapshot snapshot) {
    final track = snapshot.currentTrack;
    if (track != null && track.videoId != _lastMediaItemId) {
      _lastMediaItemId = track.videoId;
      mediaItem.add(_toMediaItem(track, snapshot.duration));
    }

    queue.add(
      snapshot.queue
          .map((t) => _toMediaItem(t, t.duration))
          .toList(growable: false),
    );

    final activeState = snapshot.stateOf(snapshot.activeDeckId);
    final processingState = switch (activeState) {
      DeckState.idle => AudioProcessingState.idle,
      DeckState.loading => AudioProcessingState.loading,
      DeckState.ready ||
      DeckState.active ||
      DeckState.crossfading =>
        AudioProcessingState.ready,
    };

    playbackState.add(
      PlaybackState(
        controls: <MediaControl>[
          MediaControl.skipToPrevious,
          snapshot.isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        systemActions: const <MediaAction>{
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const <int>[0, 1, 2],
        processingState: processingState,
        playing: snapshot.isPlaying,
        updatePosition: snapshot.position,
        speed: snapshot.isPlaying ? 1.0 : 0.0,
        queueIndex: snapshot.currentIndex >= 0 ? snapshot.currentIndex : null,
      ),
    );
  }

  MediaItem _toMediaItem(Track track, Duration resolvedDuration) {
    return MediaItem(
      id: track.videoId,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: resolvedDuration > Duration.zero ? resolvedDuration : track.duration,
      artUri: track.artworkUrl != null ? Uri.tryParse(track.artworkUrl!) : null,
    );
  }

  @override
  Future<void> play() => engine.play();

  @override
  Future<void> pause() => engine.pause();

  @override
  Future<void> seek(Duration position) => engine.seek(position);

  @override
  Future<void> skipToNext() => engine.skipToNext();

  @override
  Future<void> skipToPrevious() => engine.skipToPrevious();

  @override
  Future<void> stop() async {
    await engine.stop();
    await super.stop();
  }

  Future<void> dispose() async {
    await _sub.cancel();
    await engine.dispose();
  }
}