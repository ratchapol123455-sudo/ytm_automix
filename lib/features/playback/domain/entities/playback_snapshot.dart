import '../../../audio_source/domain/entities/track.dart';
import '../../../cue_points/domain/entities/cue_points.dart';
import 'deck_state.dart';

class PlaybackSnapshot {
  const PlaybackSnapshot({
    required this.activeDeckId,
    required this.deckAState,
    required this.deckBState,
    required this.isPlaying,
    required this.isCrossfading,
    required this.position,
    required this.duration,
    required this.queue,
    required this.currentIndex,
    required this.automixStatus,
    this.currentTrack,
    this.nextTrack,
    this.currentCues,
    this.nextCues,
    this.outroTriggerPoint,
    this.errorMessage,
  });

  factory PlaybackSnapshot.initial() {
    return const PlaybackSnapshot(
      activeDeckId: DeckId.deckA,
      deckAState: DeckState.idle,
      deckBState: DeckState.idle,
      isPlaying: false,
      isCrossfading: false,
      position: Duration.zero,
      duration: Duration.zero,
      queue: <Track>[],
      currentIndex: -1,
      automixStatus: AutoMixStatus(phase: AutoMixPhase.idle),
    );
  }

  final DeckId activeDeckId;
  final DeckState deckAState;
  final DeckState deckBState;
  final bool isPlaying;
  final bool isCrossfading;
  final Duration position;
  final Duration duration;
  final List<Track> queue;
  final int currentIndex;
  final AutoMixStatus automixStatus;
  final Track? currentTrack;
  final Track? nextTrack;
  final CuePoints? currentCues;
  final CuePoints? nextCues;
  final Duration? outroTriggerPoint;
  final String? errorMessage;

  DeckId get standbyDeckId => activeDeckId.opposite;

  DeckState stateOf(DeckId id) =>
      id == DeckId.deckA ? deckAState : deckBState;
}