import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_automix/features/audio_source/domain/entities/audio_stream_info.dart';
import 'package:ytm_automix/features/audio_source/domain/entities/track.dart';
import 'package:ytm_automix/features/audio_source/domain/repositories/audio_source_repository.dart';
import 'package:ytm_automix/features/cue_points/domain/entities/cue_points.dart';
import 'package:ytm_automix/features/cue_points/domain/repositories/cue_point_resolver.dart';
import 'package:ytm_automix/features/playback/data/audio/deck_player_adapter.dart';
import 'package:ytm_automix/features/playback/data/audio/dual_deck_audio_engine.dart';
import 'package:ytm_automix/features/playback/domain/entities/deck_state.dart';
import 'package:ytm_automix/features/playback/domain/entities/playback_snapshot.dart';
import 'package:ytm_automix/features/settings/domain/entities/automix_settings.dart';

class _FakeDeckPlayer implements DeckPlayerAdapter {
  final _posCtrl = StreamController<Duration>.broadcast();
  final _durCtrl = StreamController<Duration?>.broadcast();
  final _playCtrl = StreamController<bool>.broadcast();
  final _doneCtrl = StreamController<void>.broadcast();

  Duration _position = Duration.zero;
  Duration? _duration = const Duration(seconds: 100);
  bool _playing = false;
  double _volume = 1.0;
  double _speed = 1.0;

  @override
  Stream<Duration> get positionStream => _posCtrl.stream;
  @override
  Stream<Duration?> get durationStream => _durCtrl.stream;
  @override
  Stream<bool> get playingStream => _playCtrl.stream;
  @override
  Stream<void> get completedStream => _doneCtrl.stream;

  @override
  Duration get position => _position;
  @override
  Duration? get duration => _duration;
  @override
  bool get playing => _playing;
  @override
  double get volume => _volume;
  @override
  double get speed => _speed;

  void emitPosition(Duration pos) {
    _position = pos;
    _posCtrl.add(pos);
  }

  @override
  Future<Duration?> setUrl(
    Uri url, {
    Map<String, String>? headers,
    Duration? initialPosition,
  }) async {
    _position = initialPosition ?? Duration.zero;
    _duration = const Duration(seconds: 100);
    _durCtrl.add(_duration);
    return _duration;
  }

  @override
  Future<void> seek(Duration position) async {
    _position = position;
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
  }

  @override
  Future<void> setSpeed(double speed) async {
    _speed = speed;
  }

  @override
  Future<void> play() async {
    _playing = true;
    _playCtrl.add(true);
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _playCtrl.add(false);
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _position = Duration.zero;
    _playCtrl.add(false);
  }

  @override
  Future<void> dispose() async {
    await _posCtrl.close();
    await _durCtrl.close();
    await _playCtrl.close();
    await _doneCtrl.close();
  }
}

class _FakeAudioRepo implements AudioSourceRepository {
  bool failNext = false;
  AudioQuality? lastRequestedQuality;

  @override
  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  }) async {
    lastRequestedQuality = quality;
    if (failNext) {
      failNext = false;
      throw Exception('stream error');
    }
    return AudioStreamInfo(
      url: Uri.parse('https://example.com/$videoId.m4a'),
      container: 'mp4',
      codec: 'aac',
    );
  }

  @override
  Future<List<Track>> searchTracks(String query) async => const <Track>[];

  @override
  Future<List<Track>> fetchPlaylistTracks(String playlistUrlOrId) async =>
      const <Track>[];

  @override
  Future<List<Track>> fetchRelatedTracks(String videoId) async =>
      const <Track>[];
}

class _FakeCueResolver implements CuePointResolver {
  @override
  void clearCache() {}

  @override
  Future<CuePoints> resolve(CueResolveRequest request) async {
    return const CuePoints(
      vocalStart: Duration(seconds: 18),
      vocalEnd: Duration(seconds: 87),
      outroStart: Duration(seconds: 90),
      source: CueSource.lrclib,
    );
  }
}

void main() {
  late _FakeDeckPlayer deckA;
  late _FakeDeckPlayer deckB;
  late _FakeAudioRepo repo;
  late DualDeckAudioEngine engine;

  const t1 = Track(
    videoId: 't1',
    title: 'Track 1',
    artist: 'A1',
    duration: Duration(seconds: 100),
  );
  const t2 = Track(
    videoId: 't2',
    title: 'Track 2',
    artist: 'A2',
    duration: Duration(seconds: 100),
  );

  setUp(() {
    deckA = _FakeDeckPlayer();
    deckB = _FakeDeckPlayer();
    repo = _FakeAudioRepo();
    engine = DualDeckAudioEngine(
      deckA: deckA,
      deckB: deckB,
      audioSourceRepository: repo,
      cuePointResolver: _FakeCueResolver(),
      requireIosCompatibleCodec: true,
      initialSettings: const AutoMixSettings(
        enabled: true,
        crossfadeSeconds: 8.0,
        leadInSeconds: 1.5,
        outroTrimEnabled: true,
      ),
    );
  });

  tearDown(() => engine.dispose());

  test('FSM full cycle: active -> pre-buffer ready -> crossfade -> swap active -> old idle', () async {
    await engine.playQueue(const <Track>[t1, t2]);

    expect(engine.currentSnapshot.activeDeckId, DeckId.deckA);
    expect(engine.currentSnapshot.deckAState, DeckState.active);
    expect(engine.currentSnapshot.deckBState, DeckState.idle);

    // outroStart = 90s -> preBuffer at 70s
    deckA.emitPosition(const Duration(seconds: 70));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(engine.currentSnapshot.deckBState, DeckState.ready);
    // seekPoint = 18s - 1.5s = 16.5s
    expect(deckB.position, const Duration(milliseconds: 16500));

    // Trigger at 90s -> start crossfade
    deckA.emitPosition(const Duration(seconds: 90));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(engine.currentSnapshot.isCrossfading, isTrue);
    expect(engine.currentSnapshot.deckAState, DeckState.crossfading);
    expect(engine.currentSnapshot.deckBState, DeckState.crossfading);
    // Metadata อัปเดตเป็นเพลง incoming ทันทีเมื่อเริ่ม transition
    expect(engine.currentSnapshot.currentTrack?.videoId, 't2');

    // กึ่งกลาง ramp (t = 4s จาก seekPoint 16.5s -> 20.5s)
    deckB.emitPosition(const Duration(milliseconds: 20500));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(deckA.volume, closeTo(0.7071, 0.01));
    expect(deckB.volume, closeTo(0.7071, 0.01));

    // จบ ramp (t = 8s -> 24.5s): Deck A stop/idle, Deck B เป็น Active
    deckB.emitPosition(const Duration(milliseconds: 24500));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(engine.currentSnapshot.isCrossfading, isFalse);
    expect(engine.currentSnapshot.activeDeckId, DeckId.deckB);
    expect(engine.currentSnapshot.deckAState, DeckState.idle);
    expect(engine.currentSnapshot.deckBState, DeckState.active);
    expect(deckB.volume, 1.0);
  });

  test('pause and seek during crossfade abort/pause safely', () async {
    await engine.playQueue(const <Track>[t1, t2]);
    deckA.emitPosition(const Duration(seconds: 70));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    deckA.emitPosition(const Duration(seconds: 90));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await engine.pause();
    expect(deckA.playing, isFalse);
    expect(deckB.playing, isFalse);

    await engine.seek(const Duration(seconds: 40));
    expect(engine.currentSnapshot.isCrossfading, isFalse);
    expect(engine.currentSnapshot.activeDeckId, DeckId.deckA);
    expect(engine.currentSnapshot.deckBState, DeckState.idle);
    expect(deckA.volume, 1.0);
  });

  test('manual next triggers quick 1.5s crossfade once standby is ready', () async {
    await engine.playQueue(const <Track>[t1, t2]);
    await engine.skipToNext();
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(engine.currentSnapshot.isCrossfading, isTrue);
    expect(engine.currentSnapshot.currentTrack?.videoId, 't2');

    // ครบ 1.5s จาก 16.5s -> 18.0s
    deckB.emitPosition(const Duration(seconds: 18));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(engine.currentSnapshot.isCrossfading, isFalse);
    expect(engine.currentSnapshot.activeDeckId, DeckId.deckB);
  });

  test('empty queue does not throw', () async {
    await engine.playQueue(const <Track>[]);
    expect(engine.currentSnapshot.currentTrack, isNull);
    await engine.skipToNext();
    expect(engine.currentSnapshot.deckAState, DeckState.idle);
  });

  test('surfaces errorMessage when stream resolve fails and ignores play during loading', () async {
    final slowRepo = _AlwaysFailAudioRepo();
    final failEngine = DualDeckAudioEngine(
      deckA: _FakeDeckPlayer(),
      deckB: _FakeDeckPlayer(),
      audioSourceRepository: slowRepo,
      cuePointResolver: _FakeCueResolver(),
      requireIosCompatibleCodec: true,
      maxStreamResolveRetries: 0,
    );
    await failEngine.playQueue(const <Track>[t1]);
    expect(failEngine.currentSnapshot.deckAState, DeckState.idle);
    expect(failEngine.currentSnapshot.isPlaying, isFalse);
    expect(failEngine.currentSnapshot.errorMessage, contains('403'));
    await failEngine.dispose();
  });

  test('supports AudioQuality forwarding, RepeatMode, playbackSpeed, and queue removal', () async {
    final deckA = _FakeDeckPlayer();
    final deckB = _FakeDeckPlayer();
    final repo = _FakeAudioRepo();
    final engine = DualDeckAudioEngine(
      deckA: deckA,
      deckB: deckB,
      audioSourceRepository: repo,
      cuePointResolver: _FakeCueResolver(),
      requireIosCompatibleCodec: true,
      initialSettings: const AutoMixSettings(audioQuality: AudioQuality.normal),
    );

    final tracks = <Track>[
      const Track(
        videoId: 't1',
        title: 'One',
        artist: 'A',
        duration: Duration(seconds: 100),
      ),
      const Track(
        videoId: 't2',
        title: 'Two',
        artist: 'B',
        duration: Duration(seconds: 100),
      ),
      const Track(
        videoId: 't3',
        title: 'Three',
        artist: 'C',
        duration: Duration(seconds: 100),
      ),
    ];

    await engine.playQueue(tracks);
    expect(repo.lastRequestedQuality, AudioQuality.normal);

    await engine.setPlaybackSpeed(1.25);
    expect(engine.currentSnapshot.playbackSpeed, 1.25);
    expect(deckA.speed, 1.25);

    engine.setRepeatMode(RepeatMode.one);
    expect(engine.currentSnapshot.repeatMode, RepeatMode.one);
    expect(engine.currentSnapshot.nextTrack, isNull);

    engine.setRepeatMode(RepeatMode.all);
    expect(engine.currentSnapshot.repeatMode, RepeatMode.all);
    expect(engine.currentSnapshot.nextTrack?.videoId, 't2');

    engine.removeFromQueue(1);
    expect(engine.currentSnapshot.queue.length, 2);
    expect(engine.currentSnapshot.nextTrack?.videoId, 't3');

    await engine.dispose();
  });
}

class _AlwaysFailAudioRepo implements AudioSourceRepository {
  @override
  Future<AudioStreamInfo> resolveAudioStream(
    String videoId, {
    required bool requireIosCompatibleCodec,
    AudioQuality quality = AudioQuality.highest,
  }) async {
    throw StateError('HTTP 403 Forbidden');
  }

  @override
  Future<List<Track>> searchTracks(String query) async => const <Track>[];

  @override
  Future<List<Track>> fetchPlaylistTracks(String playlistUrlOrId) async =>
      const <Track>[];

  @override
  Future<List<Track>> fetchRelatedTracks(String videoId) async =>
      const <Track>[];
}
