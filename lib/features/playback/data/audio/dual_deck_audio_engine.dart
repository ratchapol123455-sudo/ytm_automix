import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';

import '../../../audio_source/domain/entities/audio_stream_info.dart';
import '../../../audio_source/domain/entities/track.dart';
import '../../../audio_source/domain/repositories/audio_source_repository.dart';
import '../../../cue_points/domain/entities/cue_points.dart';
import '../../../cue_points/domain/repositories/cue_point_resolver.dart';
import '../../../settings/domain/entities/automix_settings.dart';
import '../../domain/entities/deck_state.dart';
import '../../domain/entities/playback_snapshot.dart';
import '../../domain/services/crossfade_math.dart';
import 'deck_player_adapter.dart';

class _DeckSlot {
  _DeckSlot({required this.id, required this.player});

  final DeckId id;
  final DeckPlayerAdapter player;
  DeckState state = DeckState.idle;
  Track? track;
  CuePoints? cues;
  AudioStreamInfo? streamInfo;
  Duration seekPoint = Duration.zero;
  CrossfadePlan? plan;
}

class DualDeckAudioEngine {
  DualDeckAudioEngine({
    required DeckPlayerAdapter deckA,
    required DeckPlayerAdapter deckB,
    required this.audioSourceRepository,
    required this.cuePointResolver,
    required this.requireIosCompatibleCodec,
    this.audioSession,
    AutoMixSettings initialSettings = const AutoMixSettings(),
    this.rampTickInterval = const Duration(milliseconds: 30),
    this.maxStreamResolveRetries = 1,
  })  : _settings = initialSettings,
        _slots = <DeckId, _DeckSlot>{
          DeckId.deckA: _DeckSlot(id: DeckId.deckA, player: deckA),
          DeckId.deckB: _DeckSlot(id: DeckId.deckB, player: deckB),
        };

  final AudioSourceRepository audioSourceRepository;
  final CuePointResolver cuePointResolver;
  final bool requireIosCompatibleCodec;
  final AudioSession? audioSession;
  final Duration rampTickInterval;
  final int maxStreamResolveRetries;

  final Map<DeckId, _DeckSlot> _slots;
  final List<Track> _queue = <Track>[];
  final List<Track> _originalQueue = <Track>[];
  final StreamController<PlaybackSnapshot> _snapshotController =
      StreamController<PlaybackSnapshot>.broadcast();

  DeckId _activeDeckId = DeckId.deckA;
  int _currentIndex = -1;
  AutoMixSettings _settings;
  bool _shuffleEnabled = false;
  RepeatMode _repeatMode = RepeatMode.off;
  double _playbackSpeed = 1.0;
  DateTime? _sleepTimerDeadline;
  Timer? _sleepTimer;
  bool _sleepAfterCurrentTrack = false;

  bool _isCrossfading = false;
  String? _lastError;
  Object? _lastResolveError;
  bool _pendingManualNext = false;
  bool _resumeAfterInterruption = false;
  bool _preBufferFailedForCurrent = false;
  Duration _activeRampDuration = Duration.zero;
  Duration _incomingSeekPoint = Duration.zero;
  DeckId? _outgoingDeckId;
  DeckId? _incomingDeckId;

  Timer? _rampTimer;
  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];
  bool _initialized = false;
  bool _disposed = false;

  PlaybackSnapshot _lastSnapshot = PlaybackSnapshot.initial();

  PlaybackSnapshot get currentSnapshot => _lastSnapshot;
  Stream<PlaybackSnapshot> get snapshotStream => _snapshotController.stream;
  AutoMixSettings get settings => _settings;

  _DeckSlot get _activeSlot => _slots[_activeDeckId]!;
  _DeckSlot get _standbySlot => _slots[_activeDeckId.opposite]!;

  int? get _nextIndex {
    if (_queue.isEmpty || _currentIndex < 0) return null;
    if (_repeatMode == RepeatMode.one) return null;
    if (_currentIndex + 1 < _queue.length) return _currentIndex + 1;
    if (_repeatMode == RepeatMode.all && _queue.length > 1) return 0;
    return null;
  }

  Track? get _nextTrack {
    final idx = _nextIndex;
    return idx != null ? _queue[idx] : null;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    final session = audioSession;
    if (session != null) {
      await session.configure(const AudioSessionConfiguration.music());
      _subs.add(session.interruptionEventStream.listen(_handleInterruption));
      _subs.add(session.becomingNoisyEventStream.listen((_) => pause()));
    }

    for (final slot in _slots.values) {
      _subs.add(slot.player.positionStream.listen((pos) {
        _onPositionUpdate(slot.id, pos);
      }));
      _subs.add(slot.player.playingStream.listen((_) => _emitSnapshot()));
      _subs.add(slot.player.completedStream.listen((_) {
        _onDeckCompleted(slot.id);
      }));
    }
    _emitSnapshot();
  }

  void updateSettings(AutoMixSettings newSettings) {
    _settings = newSettings;
    _recomputeActivePlan();
    if (_standbySlot.state == DeckState.ready && _standbySlot.cues != null) {
      final updatedSeek = CrossfadeMath.computeSeekPoint(
        vocalStart: _standbySlot.cues!.vocalStart,
        leadIn: _settings.leadInDuration,
      );
      _standbySlot.seekPoint = updatedSeek;
      unawaited(_standbySlot.player.seek(updatedSeek));
    }
    _emitSnapshot();
  }

  Future<void> playQueue(List<Track> tracks, {int startIndex = 0}) async {
    await init();
    await _cancelCrossfadeAndResetStandby();
    _originalQueue
      ..clear()
      ..addAll(tracks);
    _shuffleEnabled = false;
    _queue
      ..clear()
      ..addAll(tracks);
    if (_queue.isEmpty) {
      await stop();
      return;
    }
    final clampedIndex = startIndex.clamp(0, _queue.length - 1);
    await _loadAndPlayOnActive(clampedIndex);
  }

  void addToQueue(Track track) {
    _queue.add(track);
    _emitSnapshot();
  }

  void playNextInQueue(Track track) {
    if (_queue.isEmpty || _currentIndex < 0) {
      unawaited(playQueue(<Track>[track]));
      return;
    }
    final insertAt = _currentIndex + 1;
    _queue.insert(insertAt, track);
    if (_standbySlot.state == DeckState.ready ||
        _standbySlot.state == DeckState.loading) {
      unawaited(_resetSlot(_standbySlot));
    }
    _preBufferFailedForCurrent = false;
    _emitSnapshot();
  }

  void toggleShuffle() {
    if (_queue.length <= 1 || _currentIndex < 0) {
      _shuffleEnabled = !_shuffleEnabled;
      _emitSnapshot();
      return;
    }
    final currentTrack = _queue[_currentIndex];
    if (!_shuffleEnabled) {
      _originalQueue
        ..clear()
        ..addAll(_queue);
      final upcoming = _queue.sublist(_currentIndex + 1)..shuffle(math.Random());
      final previous = _queue.sublist(0, _currentIndex);
      _queue
        ..clear()
        ..addAll(previous)
        ..add(currentTrack)
        ..addAll(upcoming);
      _shuffleEnabled = true;
    } else {
      final restored = List<Track>.from(_originalQueue);
      final restoredIdx =
          restored.indexWhere((t) => t.videoId == currentTrack.videoId);
      if (restored.isNotEmpty) {
        _queue
          ..clear()
          ..addAll(restored);
        _currentIndex = restoredIdx >= 0 ? restoredIdx : 0;
      }
      _shuffleEnabled = false;
    }
    if (_standbySlot.state == DeckState.ready ||
        _standbySlot.state == DeckState.loading) {
      unawaited(_resetSlot(_standbySlot));
    }
    _preBufferFailedForCurrent = false;
    _emitSnapshot();
  }

  void cycleRepeatMode() {
    final next = switch (_repeatMode) {
      RepeatMode.off => RepeatMode.all,
      RepeatMode.all => RepeatMode.one,
      RepeatMode.one => RepeatMode.off,
    };
    setRepeatMode(next);
  }

  void setRepeatMode(RepeatMode mode) {
    _repeatMode = mode;
    if (mode == RepeatMode.one &&
        (_standbySlot.state == DeckState.ready ||
            _standbySlot.state == DeckState.loading)) {
      unawaited(_resetSlot(_standbySlot));
    }
    _preBufferFailedForCurrent = false;
    _emitSnapshot();
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0);
    await _slots[DeckId.deckA]!.player.setSpeed(_playbackSpeed);
    await _slots[DeckId.deckB]!.player.setSpeed(_playbackSpeed);
    _emitSnapshot();
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAfterCurrentTrack = false;
    if (duration == null || duration <= Duration.zero) {
      _sleepTimerDeadline = null;
      _emitSnapshot();
      return;
    }
    _sleepTimerDeadline = DateTime.now().add(duration);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final deadline = _sleepTimerDeadline;
      if (deadline == null || _disposed) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        return;
      }
      if (!DateTime.now().isBefore(deadline)) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _sleepTimerDeadline = null;
        unawaited(pause());
      } else {
        _emitSnapshot();
      }
    });
    _emitSnapshot();
  }

  void setSleepTimerEndOfTrack() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepTimerDeadline = null;
    _sleepAfterCurrentTrack = true;
    _emitSnapshot();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= _queue.length || index == _currentIndex) return;
    final removedNext = index == _nextIndex;
    _queue.removeAt(index);
    if (index < _currentIndex) {
      _currentIndex--;
    }
    if (removedNext &&
        (_standbySlot.state == DeckState.ready ||
            _standbySlot.state == DeckState.loading)) {
      unawaited(_resetSlot(_standbySlot));
    }
    _preBufferFailedForCurrent = false;
    _emitSnapshot();
  }

  void moveQueueItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    final target = newIndex;
    if (target < 0 || target >= _queue.length || oldIndex == target) return;

    final item = _queue.removeAt(oldIndex);
    _queue.insert(target, item);

    if (oldIndex == _currentIndex) {
      _currentIndex = target;
    } else if (oldIndex < _currentIndex && target >= _currentIndex) {
      _currentIndex--;
    } else if (oldIndex > _currentIndex && target <= _currentIndex) {
      _currentIndex++;
    }

    if (_standbySlot.state == DeckState.ready ||
        _standbySlot.state == DeckState.loading) {
      unawaited(_resetSlot(_standbySlot));
    }
    _preBufferFailedForCurrent = false;
    _emitSnapshot();
  }

  Future<void> play() async {
    await init();
    final session = audioSession;
    if (session != null) {
      final granted = await session.setActive(true);
      if (!granted) return;
    }
    if (_isCrossfading && _outgoingDeckId != null && _incomingDeckId != null) {
      await _slots[_outgoingDeckId!]!.player.play();
      await _slots[_incomingDeckId!]!.player.play();
      _startRampTimer();
    } else if (_activeSlot.state == DeckState.loading) {
      return;
    } else if (_activeSlot.state == DeckState.idle &&
        _activeSlot.track != null &&
        _currentIndex >= 0) {
      await _loadAndPlayOnActive(_currentIndex);
      return;
    } else if (_activeSlot.track != null) {
      await _activeSlot.player.play();
    }
    _emitSnapshot();
  }

  Future<void> pause() async {
    _rampTimer?.cancel();
    _rampTimer = null;
    if (_isCrossfading && _outgoingDeckId != null && _incomingDeckId != null) {
      await _slots[_outgoingDeckId!]!.player.pause();
      await _slots[_incomingDeckId!]!.player.pause();
    } else {
      await _activeSlot.player.pause();
    }
    _emitSnapshot();
  }

  Future<void> seek(Duration position) async {
    if (_isCrossfading) {
      await _abortCrossfadeKeepingOutgoing();
    }
    final maxDur = _activeSlot.player.duration ?? _activeSlot.track?.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (maxDur != null && target > maxDur) target = maxDur;
    await _activeSlot.player.seek(target);
    _emitSnapshot();
  }

  Future<void> skipToNext() async {
    if (_queue.isEmpty) return;

    if (_isCrossfading) {
      await _finishCrossfadeNow();
      if (_nextTrack != null) {
        await skipToNext();
      }
      return;
    }

    final nextIdx = _nextIndex;
    final next = _nextTrack;
    if (next == null || nextIdx == null) return;

    if (!_settings.enabled) {
      await _loadAndPlayOnActive(nextIdx);
      return;
    }

    if (_standbySlot.state == DeckState.ready &&
        _standbySlot.track?.videoId == next.videoId) {
      await _startCrossfade(rampDuration: CrossfadeMath.manualNextFadeDuration);
      return;
    }

    // ถ้า Standby ยังไม่ ready ให้เล่นเพลงเดิมต่อจนกว่าจะ ready แล้วค่อย quick crossfade
    _pendingManualNext = true;
    if (_standbySlot.state == DeckState.idle) {
      _preBufferFailedForCurrent = false;
      unawaited(_preBufferNextTrack());
    }
    _emitSnapshot();
  }

  Future<void> skipToPrevious() async {
    if (_queue.isEmpty || _currentIndex < 0) return;
    if (_activeSlot.player.position > const Duration(seconds: 3) ||
        _currentIndex == 0) {
      await seek(Duration.zero);
      return;
    }
    await _cancelCrossfadeAndResetStandby();
    await _loadAndPlayOnActive(_currentIndex - 1);
  }

  Future<void> stop() async {
    _rampTimer?.cancel();
    _rampTimer = null;
    _isCrossfading = false;
    _pendingManualNext = false;
    _outgoingDeckId = null;
    _incomingDeckId = null;
    await _resetSlot(_slots[DeckId.deckA]!);
    await _resetSlot(_slots[DeckId.deckB]!);
    await audioSession?.setActive(false);
    _emitSnapshot();
  }

  Future<void> dispose() async {
    _disposed = true;
    _rampTimer?.cancel();
    _sleepTimer?.cancel();
    for (final sub in _subs) {
      await sub.cancel();
    }
    await _slots[DeckId.deckA]!.player.dispose();
    await _slots[DeckId.deckB]!.player.dispose();
    await _snapshotController.close();
  }

  Future<void> _loadAndPlayOnActive(int index) async {
    _currentIndex = index;
    _pendingManualNext = false;
    _preBufferFailedForCurrent = false;

    final track = _queue[index];
    final slot = _activeSlot;
    _lastError = null;
    _lastResolveError = null;
    await slot.player.stop();
    slot.track = track;
    slot.state = DeckState.loading;
    _emitSnapshot();

    final cuesFuture = cuePointResolver.resolve(
      CueResolveRequest(
        videoId: track.videoId,
        title: track.title,
        artist: track.artist,
        duration: track.duration,
        album: track.album,
      ),
    );

    final streamInfo = await _resolveStreamWithRetry(track.videoId);
    CuePoints cues;
    try {
      cues = await cuesFuture;
    } catch (_) {
      cues = const CuePoints(
        vocalStart: Duration.zero,
        source: CueSource.fallback,
      );
    }

    if (slot.track?.videoId != track.videoId) {
      return;
    }
    if (streamInfo == null) {
      _lastError = _lastResolveError != null
          ? 'โหลดเสียงไม่สำเร็จ: $_lastResolveError'
          : 'โหลดเสียงไม่สำเร็จ (YouTube บล็อกหรือไม่พบสตรีม)';
      slot.state = DeckState.idle;
      _emitSnapshot();
      return;
    }

    slot.streamInfo = streamInfo;
    slot.cues = cues;
    slot.seekPoint = Duration.zero;
    try {
      await slot.player.setUrl(streamInfo.url, headers: streamInfo.headers);
      if (slot.track?.videoId != track.videoId) {
        return;
      }
      await slot.player.setVolume(1.0);
      await slot.player.setSpeed(_playbackSpeed);
    } catch (e) {
      if (slot.track?.videoId == track.videoId) {
        _lastError = 'เล่นเสียงไม่สำเร็จ: $e';
        slot.state = DeckState.idle;
        _emitSnapshot();
      }
      return;
    }
    _lastError = null;
    slot.state = DeckState.ready;
    _recomputeActivePlan();

    final session = audioSession;
    if (session != null) {
      await session.setActive(true);
    }
    await slot.player.play();
    slot.state = DeckState.active;
    _emitSnapshot();
  }

  Future<void> _preBufferNextTrack() async {
    final next = _nextTrack;
    if (next == null || _isCrossfading) return;

    final standby = _standbySlot;
    if (standby.state == DeckState.loading ||
        (standby.state == DeckState.ready &&
            standby.track?.videoId == next.videoId)) {
      return;
    }

    standby.track = next;
    standby.state = DeckState.loading;
    _emitSnapshot();

    try {
      final cuesFuture = cuePointResolver.resolve(
        CueResolveRequest(
          videoId: next.videoId,
          title: next.title,
          artist: next.artist,
          duration: next.duration,
          album: next.album,
        ),
      );

      var streamInfo = standby.streamInfo;
      if (streamInfo == null ||
          standby.track?.videoId != next.videoId ||
          streamInfo.isExpired()) {
        streamInfo = await _resolveStreamWithRetry(next.videoId);
      }

      final cues = await cuesFuture;
      if (streamInfo == null || _nextTrack?.videoId != next.videoId) {
        await _resetSlot(standby);
        _preBufferFailedForCurrent = true;
        _pendingManualNext = false;
        _emitSnapshot();
        return;
      }

      final seekPoint = CrossfadeMath.computeSeekPoint(
        vocalStart: cues.vocalStart,
        leadIn: _settings.leadInDuration,
      );

      standby.streamInfo = streamInfo;
      standby.cues = cues;
      standby.seekPoint = seekPoint;

      await standby.player.setUrl(
        streamInfo.url,
        headers: streamInfo.headers,
        initialPosition: seekPoint,
      );
      await standby.player.seek(seekPoint);
      await standby.player.setVolume(0.0);
      await standby.player.setSpeed(_playbackSpeed);
      standby.state = DeckState.ready;
      _emitSnapshot();

      if (_pendingManualNext && !_isCrossfading) {
        _pendingManualNext = false;
        await _startCrossfade(
          rampDuration: CrossfadeMath.manualNextFadeDuration,
        );
      }
    } catch (_) {
      await _resetSlot(standby);
      _preBufferFailedForCurrent = true;
      _pendingManualNext = false;
      _emitSnapshot();
    }
  }

  void _onPositionUpdate(DeckId deckId, Duration position) {
    if (_disposed) return;

    if (_isCrossfading && deckId == _incomingDeckId) {
      _applyEqualPowerStep(position);
      _emitSnapshot();
      return;
    }

    if (deckId != _activeDeckId) return;

    final active = _activeSlot;
    final plan = active.plan;
    if (_settings.enabled &&
        !_sleepAfterCurrentTrack &&
        active.state == DeckState.active &&
        plan != null &&
        _nextTrack != null &&
        !_isCrossfading) {
      if (position >= plan.preBufferPoint &&
          _standbySlot.state == DeckState.idle &&
          !_preBufferFailedForCurrent) {
        unawaited(_preBufferNextTrack());
      }

      if (position >= plan.triggerPoint &&
          _standbySlot.state == DeckState.ready) {
        unawaited(_startCrossfade(rampDuration: plan.rampDuration));
      }
    }

    _emitSnapshot();
  }

  Future<void> _startCrossfade({required Duration rampDuration}) async {
    if (_isCrossfading) return;
    final outgoing = _activeSlot;
    final incoming = _standbySlot;
    if (incoming.state != DeckState.ready || incoming.track == null) return;

    _isCrossfading = true;
    _outgoingDeckId = outgoing.id;
    _incomingDeckId = incoming.id;
    _incomingSeekPoint = incoming.seekPoint;
    _activeRampDuration = rampDuration;

    outgoing.state = DeckState.crossfading;
    incoming.state = DeckState.crossfading;

    // อัปเดตดัชนีเพลงปัจจุบันเป็นเพลง incoming ทันทีเมื่อเริ่ม transition
    final nextIdx = _nextIndex;
    if (nextIdx != null) {
      _currentIndex = nextIdx;
    }

    await incoming.player.setVolume(0.0);
    await incoming.player.play();

    if (_activeRampDuration <= Duration.zero) {
      await _finishCrossfadeNow();
      return;
    }

    _startRampTimer();
    _emitSnapshot();
  }

  void _startRampTimer() {
    _rampTimer?.cancel();
    _rampTimer = Timer.periodic(rampTickInterval, (_) {
      if (!_isCrossfading || _incomingDeckId == null) return;
      final incomingPos = _slots[_incomingDeckId!]!.player.position;
      _applyEqualPowerStep(incomingPos);
    });
  }

  void _applyEqualPowerStep(Duration incomingPosition) {
    if (!_isCrossfading || _outgoingDeckId == null || _incomingDeckId == null) {
      return;
    }

    final elapsed = incomingPosition - _incomingSeekPoint;
    final gain = CrossfadeMath.computeEqualPowerGain(
      elapsed: elapsed < Duration.zero ? Duration.zero : elapsed,
      rampDuration: _activeRampDuration,
    );

    unawaited(_slots[_outgoingDeckId!]!.player.setVolume(gain.gainOut));
    unawaited(_slots[_incomingDeckId!]!.player.setVolume(gain.gainIn));

    if (gain.progress >= 1.0) {
      unawaited(_finishCrossfadeNow());
    }
  }

  Future<void> _finishCrossfadeNow() async {
    if (!_isCrossfading || _outgoingDeckId == null || _incomingDeckId == null) {
      return;
    }
    _rampTimer?.cancel();
    _rampTimer = null;

    final outgoing = _slots[_outgoingDeckId!]!;
    final incoming = _slots[_incomingDeckId!]!;

    _isCrossfading = false;
    _outgoingDeckId = null;
    _incomingDeckId = null;
    _preBufferFailedForCurrent = false;

    await incoming.player.setVolume(1.0);
    await _resetSlot(outgoing);

    _activeDeckId = incoming.id;
    incoming.state = DeckState.active;
    _recomputeActivePlan();
    _emitSnapshot();
  }

  Future<void> _abortCrossfadeKeepingOutgoing() async {
    if (!_isCrossfading || _outgoingDeckId == null || _incomingDeckId == null) {
      return;
    }
    _rampTimer?.cancel();
    _rampTimer = null;

    final outgoing = _slots[_outgoingDeckId!]!;
    final incoming = _slots[_incomingDeckId!]!;

    _isCrossfading = false;
    _outgoingDeckId = null;
    _incomingDeckId = null;

    if (_currentIndex > 0) {
      _currentIndex--;
    }

    await outgoing.player.setVolume(1.0);
    outgoing.state = DeckState.active;
    await _resetSlot(incoming);
    _recomputeActivePlan();
  }

  Future<void> _cancelCrossfadeAndResetStandby() async {
    _rampTimer?.cancel();
    _rampTimer = null;
    _isCrossfading = false;
    _pendingManualNext = false;
    _outgoingDeckId = null;
    _incomingDeckId = null;
    await _resetSlot(_standbySlot);
  }

  Future<void> _onDeckCompleted(DeckId deckId) async {
    if (_isCrossfading && deckId == _outgoingDeckId) {
      await _finishCrossfadeNow();
      return;
    }
    if (deckId != _activeDeckId) return;

    if (_sleepAfterCurrentTrack) {
      _sleepAfterCurrentTrack = false;
      await _activeSlot.player.pause();
      _emitSnapshot();
      return;
    }
    if (_repeatMode == RepeatMode.one) {
      await _activeSlot.player.seek(Duration.zero);
      await _activeSlot.player.play();
      _emitSnapshot();
      return;
    }
    final nextIdx = _nextIndex;
    if (nextIdx != null) {
      await _loadAndPlayOnActive(nextIdx);
    } else {
      await _activeSlot.player.pause();
      _emitSnapshot();
    }
  }

  void _handleInterruption(AudioInterruptionEvent event) {
    if (event.begin) {
      _resumeAfterInterruption = _lastSnapshot.isPlaying;
      unawaited(pause());
    } else if (_resumeAfterInterruption &&
        event.type == AudioInterruptionType.pause) {
      _resumeAfterInterruption = false;
      unawaited(play());
    } else {
      _resumeAfterInterruption = false;
    }
  }

  Future<AudioStreamInfo?> _resolveStreamWithRetry(String videoId) async {
    for (var attempt = 0; attempt <= maxStreamResolveRetries; attempt++) {
      try {
        final info = await audioSourceRepository.resolveAudioStream(
          videoId,
          requireIosCompatibleCodec: requireIosCompatibleCodec,
          quality: _settings.audioQuality,
        );
        if (!info.isExpired()) return info;
      } catch (e) {
        _lastResolveError = e;
        if (attempt == maxStreamResolveRetries) return null;
      }
    }
    return null;
  }

  void _recomputeActivePlan() {
    final slot = _activeSlot;
    final track = slot.track;
    if (track == null) {
      slot.plan = null;
      return;
    }
    final dur = slot.player.duration ?? track.duration;
    final cues = slot.cues;
    slot.plan = CrossfadeMath.computePlan(
      duration: dur,
      fadeDuration: _settings.fadeDuration,
      outroTrimEnabled: _settings.outroTrimEnabled,
      hasCueData: cues != null && cues.hasSyncedVocalCue,
      outroStart: cues?.outroStart,
    );
  }

  Future<void> _resetSlot(_DeckSlot slot) async {
    await slot.player.stop();
    await slot.player.setVolume(1.0);
    slot.state = DeckState.idle;
    slot.track = null;
    slot.cues = null;
    slot.streamInfo = null;
    slot.seekPoint = Duration.zero;
    slot.plan = null;
  }

  AutoMixStatus _computeAutoMixStatus() {
    if (!_settings.enabled) {
      return const AutoMixStatus(phase: AutoMixPhase.off, message: 'AutoMix Off');
    }
    if (_isCrossfading) {
      return AutoMixStatus(
        phase: AutoMixPhase.crossfading,
        nextVocalStart: _incomingDeckId != null
            ? _slots[_incomingDeckId!]!.cues?.vocalStart
            : null,
        message: 'AutoMix Crossfading',
      );
    }
    if (_nextTrack == null) {
      return const AutoMixStatus(phase: AutoMixPhase.idle);
    }
    if (_standbySlot.state == DeckState.loading) {
      return const AutoMixStatus(
        phase: AutoMixPhase.loading,
        message: 'AutoMix Loading...',
      );
    }
    if (_standbySlot.state == DeckState.ready) {
      final cues = _standbySlot.cues;
      if (cues != null && cues.hasSyncedVocalCue && cues.vocalStart != null) {
        return AutoMixStatus(
          phase: AutoMixPhase.ready,
          nextVocalStart: cues.vocalStart,
        );
      }
      return AutoMixStatus(
        phase: AutoMixPhase.fallback,
        nextVocalStart: cues?.vocalStart ?? Duration.zero,
        message: 'AutoMix Fallback (-8s)',
      );
    }
    if (_preBufferFailedForCurrent) {
      return const AutoMixStatus(
        phase: AutoMixPhase.fallback,
        message: 'Pre-buffer failed',
      );
    }
    return const AutoMixStatus(phase: AutoMixPhase.idle);
  }

  void _emitSnapshot() {
    if (_disposed) return;

    final displaySlot = (_isCrossfading && _incomingDeckId != null)
        ? _slots[_incomingDeckId!]!
        : _activeSlot;

    final snap = PlaybackSnapshot(
      activeDeckId: _activeDeckId,
      deckAState: _slots[DeckId.deckA]!.state,
      deckBState: _slots[DeckId.deckB]!.state,
      isPlaying: displaySlot.player.playing,
      isCrossfading: _isCrossfading,
      position: displaySlot.player.position,
      duration: displaySlot.player.duration ??
          displaySlot.track?.duration ??
          Duration.zero,
      queue: List<Track>.unmodifiable(_queue),
      currentIndex: _currentIndex,
      automixStatus: _computeAutoMixStatus(),
      currentTrack: displaySlot.track,
      nextTrack: _nextTrack,
      currentCues: displaySlot.cues,
      nextCues: _standbySlot.cues,
      outroTriggerPoint: _activeSlot.plan?.triggerPoint,
      errorMessage: _lastError,
      shuffleEnabled: _shuffleEnabled,
      repeatMode: _repeatMode,
      playbackSpeed: _playbackSpeed,
      sleepTimerRemaining: _sleepTimerDeadline == null
          ? null
          : () {
              final rem = _sleepTimerDeadline!.difference(DateTime.now());
              return rem.isNegative ? Duration.zero : rem;
            }(),
      sleepAfterCurrentTrack: _sleepAfterCurrentTrack,
      currentStreamInfo: displaySlot.streamInfo,
    );

    _lastSnapshot = snap;
    _snapshotController.add(snap);
  }
}