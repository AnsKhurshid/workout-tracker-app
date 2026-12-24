/// Formats a rest time: 90 -> "1:30", 45 -> "0:45", 0 -> "No rest".
String formatRest(int seconds) {
  if (seconds <= 0) return 'No rest';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// A workout length in words: "45 min", "1 h 05 min".
String formatDurationShort(Duration d) {
  final minutes = d.inMinutes;
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min';
}
