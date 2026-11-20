import 'package:intl/intl.dart';

/// Dates are stored as UTC ISO-8601 strings and always surfaced in local time.
String? serializeDate(DateTime? value) => value?.toUtc().toIso8601String();

DateTime? parseDate(Object? value) {
  if (value == null) return null;
  final raw = value.toString();
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.toLocal();
}

String formatDate(DateTime? value, {String fallback = 'Not set'}) {
  if (value == null) return fallback;
  return DateFormat('d MMM yyyy').format(value);
}

String formatDateTime(DateTime? value, {String fallback = 'Not set'}) {
  if (value == null) return fallback;
  return DateFormat('d MMM yyyy · h:mm a').format(value);
}

String formatTime(DateTime value) => DateFormat('h:mm a').format(value);

/// Renders minutes-since-midnight as a friendly 12-hour time.
String formatMinutesOfDay(int minutes) {
  final date = DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60);
  return DateFormat('h:mm a').format(date);
}

String formatRelative(DateTime? value) {
  if (value == null) return 'Anytime';
  final now = DateTime.now();
  final diff = value.difference(now);
  if (diff.isNegative) {
    final past = now.difference(value);
    if (past.inMinutes < 1) return 'Just now';
    if (past.inHours < 1) return '${past.inMinutes}m ago';
    if (past.inDays < 1) return '${past.inHours}h ago';
    return '${past.inDays}d ago';
  }
  if (diff.inMinutes < 60) return 'in ${diff.inMinutes}m';
  if (diff.inHours < 24) return 'in ${diff.inHours}h';
  if (diff.inDays < 7) return 'in ${diff.inDays}d';
  return formatDate(value);
}

String formatCountdown(DateTime? deadline) {
  if (deadline == null) return '--:--';
  final remaining = deadline.difference(DateTime.now());
  if (remaining.isNegative) return '00:00';
  final hours = remaining.inHours.toString().padLeft(2, '0');
  final minutes = (remaining.inMinutes % 60).toString().padLeft(2, '0');
  return '$hours:$minutes';
}

String quantityLabel(int quantity, String unit) {
  final suffix = unit.trim().isEmpty ? '' : ' ${unit.trim()}';
  return '$quantity$suffix';
}

String percentageLabel(double value) => '${(value * 100).round()}%';
