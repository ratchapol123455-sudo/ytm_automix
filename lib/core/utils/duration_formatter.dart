String formatDuration(Duration? duration) {
  if (duration == null || duration < Duration.zero) return '0:00';
  final totalSeconds = duration.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}