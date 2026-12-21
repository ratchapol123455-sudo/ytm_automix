enum DeckId {
  deckA,
  deckB;

  DeckId get opposite => this == DeckId.deckA ? DeckId.deckB : DeckId.deckA;
}

enum DeckState {
  idle,
  loading,
  ready,
  crossfading,
  active,
}

enum AutoMixPhase {
  off,
  idle,
  loading,
  ready,
  crossfading,
  fallback,
}

class AutoMixStatus {
  const AutoMixStatus({
    required this.phase,
    this.nextVocalStart,
    this.message,
  });

  final AutoMixPhase phase;
  final Duration? nextVocalStart;
  final String? message;
}