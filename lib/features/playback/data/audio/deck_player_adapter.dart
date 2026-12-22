import 'dart:async';

import 'package:just_audio/just_audio.dart';

abstract interface class DeckPlayerAdapter {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<bool> get playingStream;
  Stream<void> get completedStream;

  Duration get position;
  Duration? get duration;
  bool get playing;
  double get volume;
  double get speed;

  Future<Duration?> setUrl(
    Uri url, {
    Map<String, String>? headers,
    Duration? initialPosition,
  });

  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioDeckAdapter implements DeckPlayerAdapter {
  JustAudioDeckAdapter()
      : _player = AudioPlayer(
          handleInterruptions: false,
          androidApplyAudioAttributes: false,
          handleAudioSessionActivation: false,
          useProxyForRequestHeaders: false,
        ) {
    _completedSub = _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _completedController.add(null);
      }
    });
  }

  final AudioPlayer _player;
  final StreamController<void> _completedController =
      StreamController<void>.broadcast();
  late final StreamSubscription<ProcessingState> _completedSub;

  @override
  Stream<Duration> get positionStream => _player.positionStream;

  @override
  Stream<Duration?> get durationStream => _player.durationStream;

  @override
  Stream<bool> get playingStream => _player.playingStream;

  @override
  Stream<void> get completedStream => _completedController.stream;

  @override
  Duration get position => _player.position;

  @override
  Duration? get duration => _player.duration;

  @override
  bool get playing => _player.playing;

  @override
  double get volume => _player.volume;

  @override
  double get speed => _player.speed;

  @override
  Future<Duration?> setUrl(
    Uri url, {
    Map<String, String>? headers,
    Duration? initialPosition,
  }) {
    final source = url.isScheme('file')
        ? AudioSource.file(url.toFilePath())
        : AudioSource.uri(
            url,
            headers: (headers == null || headers.isEmpty) ? null : headers,
          );
    return _player.setAudioSource(source, initialPosition: initialPosition);
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) =>
      _player.setVolume(volume.clamp(0.0, 1.0));

  @override
  Future<void> setSpeed(double speed) =>
      _player.setSpeed(speed.clamp(0.5, 2.0));

  @override
  Future<void> play() async {
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    await _completedSub.cancel();
    await _completedController.close();
    await _player.dispose();
  }
}