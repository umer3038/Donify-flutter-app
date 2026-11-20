import '../../core/enums.dart';
import '../../core/formatting.dart';
import '../models/schedule.dart';

/// Pure date math for recurring schedules. All times are local.
class ScheduleCalculator {
  const ScheduleCalculator._();

  /// Returns the next run strictly after [after], or null when the schedule
  /// has no remaining occurrences (one-time in the past, or past [endsOn]).
  static DateTime? nextRun({
    required ScheduleRecurrence recurrence,
    required int timeMinutes,
    required DateTime startsOn,
    DateTime? endsOn,
    List<int> daysOfWeek = const <int>[],
    int? dayOfMonth,
    required DateTime after,
  }) {
    final startDay = _dateOnly(startsOn);
    final earliest = after.isAfter(startDay) || after.isAtSameMomentAs(startDay)
        ? after
        : startDay;

    DateTime? candidate;

    switch (recurrence) {
      case ScheduleRecurrence.once:
        final once = _atTime(startDay, timeMinutes);
        if (once.isAfter(after)) candidate = once;
        break;
      case ScheduleRecurrence.daily:
        candidate = _nextDaily(earliest, timeMinutes, startDay);
        break;
      case ScheduleRecurrence.weekly:
        final days = _effectiveDays(daysOfWeek, startsOn);
        candidate = _nextWeekly(earliest, timeMinutes, startDay, days, 7);
        break;
      case ScheduleRecurrence.biweekly:
        final days = _effectiveDays(daysOfWeek, startsOn);
        candidate = _nextWeekly(earliest, timeMinutes, startDay, days, 14);
        break;
      case ScheduleRecurrence.monthly:
        candidate = _nextMonthly(
          earliest,
          timeMinutes,
          startDay,
          dayOfMonth ?? startsOn.day,
        );
        break;
    }

    if (candidate == null) return null;
    if (endsOn != null && candidate.isAfter(_endOfDay(endsOn))) return null;
    return candidate;
  }

  static DateTime? _nextDaily(DateTime after, int minutes, DateTime startDay) {
    var candidate = _atTime(_dateOnly(after), minutes);
    if (!candidate.isAfter(after)) {
      candidate = _atTime(
        _dateOnly(after).add(const Duration(days: 1)),
        minutes,
      );
    }
    if (candidate.isBefore(startDay)) candidate = _atTime(startDay, minutes);
    return candidate;
  }

  static DateTime? _nextWeekly(
    DateTime after,
    int minutes,
    DateTime startDay,
    List<int> weekdays,
    int intervalDays,
  ) {
    final sorted = [...weekdays]..sort();
    final anchor = _dateOnly(startDay);

    for (var offset = 0; offset <= intervalDays * 8; offset++) {
      final day = _dateOnly(after).add(Duration(days: offset));
      if (day.isBefore(anchor)) continue;
      if (!sorted.contains(day.weekday)) continue;
      if (intervalDays > 7) {
        final daysSinceAnchor = day.difference(anchor).inDays;
        if (daysSinceAnchor % intervalDays >= 7) continue;
      }
      final candidate = _atTime(day, minutes);
      if (!candidate.isAfter(after)) continue;
      return candidate;
    }
    return null;
  }

  static DateTime? _nextMonthly(
    DateTime after,
    int minutes,
    DateTime startDay,
    int desiredDay,
  ) {
    for (var offset = 0; offset <= 24; offset++) {
      final month = DateTime(after.year, after.month + offset, 1);
      final lastDay = DateTime(month.year, month.month + 1, 0).day;
      final day = desiredDay.clamp(1, lastDay);
      final candidate = DateTime(
        month.year,
        month.month,
        day,
        minutes ~/ 60,
        minutes % 60,
      );
      if (!candidate.isAfter(after)) continue;
      if (candidate.isBefore(startDay)) continue;
      return candidate;
    }
    return null;
  }

  static DateTime? nextRunFor(DonationSchedule schedule, DateTime after) =>
      nextRun(
        recurrence: schedule.recurrence,
        timeMinutes: schedule.timeMinutes,
        startsOn: schedule.startsOn,
        endsOn: schedule.endsOn,
        daysOfWeek: schedule.daysOfWeek,
        dayOfMonth: schedule.dayOfMonth,
        after: after,
      );

  static DateTime _atTime(DateTime day, int minutes) => DateTime(
    day.year,
    day.month,
    day.day,
    minutes ~/ 60,
    minutes % 60,
  );

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime _endOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day, 23, 59, 59);

  static List<int> _effectiveDays(List<int> days, DateTime startsOn) {
    final valid = days.where((day) => day >= 1 && day <= 7).toList();
    if (valid.isEmpty) return [startsOn.weekday];
    return valid;
  }
}

String describeSchedule(DonationSchedule schedule) {
  final time = formatMinutesOfDay(schedule.timeMinutes);
  switch (schedule.recurrence) {
    case ScheduleRecurrence.once:
      return 'Once on ${formatDate(schedule.startsOn)} at $time';
    case ScheduleRecurrence.daily:
      return 'Every day at $time';
    case ScheduleRecurrence.weekly:
      final days = schedule.daysOfWeek.isEmpty
          ? _weekdayName(schedule.startsOn.weekday)
          : schedule.daysOfWeek.map(_weekdayName).join(', ');
      return 'Every $days at $time';
    case ScheduleRecurrence.biweekly:
      final days = schedule.daysOfWeek.isEmpty
          ? _weekdayName(schedule.startsOn.weekday)
          : schedule.daysOfWeek.map(_weekdayName).join(', ');
      return 'Every 2 weeks on $days at $time';
    case ScheduleRecurrence.monthly:
      final day = schedule.dayOfMonth ?? schedule.startsOn.day;
      return 'Monthly on day $day at $time';
  }
}

String _weekdayName(int weekday) => switch (weekday) {
  DateTime.monday => 'Mon',
  DateTime.tuesday => 'Tue',
  DateTime.wednesday => 'Wed',
  DateTime.thursday => 'Thu',
  DateTime.friday => 'Fri',
  DateTime.saturday => 'Sat',
  DateTime.sunday => 'Sun',
  _ => 'Mon',
};
