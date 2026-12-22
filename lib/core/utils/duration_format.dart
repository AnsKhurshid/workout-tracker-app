/// Formats a rest time: 90 -> "1:30", 45 -> "0:45", 0 -> "No rest".
String formatRest(int seconds) {
  if (seconds <= 0) return 'No rest';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
