import 'package:flutter_application_1/core/enums.dart';
import 'package:flutter_application_1/domain/scheduling/schedule_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ScheduleCalculator.nextRun', () {
    test('weekly schedule rolls forward to the next selected weekday', () {
      final wednesday = DateTime(2026, 11, 18, 12);
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.weekly,
        timeMinutes: 9 * 60,
        startsOn: DateTime(2026, 11, 1),
        daysOfWeek: const [DateTime.monday],
        after: wednesday,
      );

      expect(next, DateTime(2026, 11, 23, 9));
    });

    test('same-day runs later than "after" are kept', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.daily,
        timeMinutes: 18 * 60,
        startsOn: DateTime(2026, 11, 1),
        after: DateTime(2026, 11, 20, 8),
      );

      expect(next, DateTime(2026, 11, 20, 18));
    });

    test('daily schedule skips to tomorrow once the time has passed', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.daily,
        timeMinutes: 9 * 60,
        startsOn: DateTime(2026, 11, 1),
        after: DateTime(2026, 11, 20, 10),
      );

      expect(next, DateTime(2026, 11, 21, 9));
    });

    test('one-time schedules in the past have no next run', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.once,
        timeMinutes: 9 * 60,
        startsOn: DateTime(2026, 11, 10),
        after: DateTime(2026, 11, 20),
      );

      expect(next, isNull);
    });

    test('monthly schedules clamp to the last day of short months', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.monthly,
        timeMinutes: 8 * 60,
        startsOn: DateTime(2026, 1, 31),
        dayOfMonth: 31,
        after: DateTime(2026, 2, 1),
      );

      expect(next, DateTime(2026, 2, 28, 8));
    });

    test('endsOn stops schedules that have run their course', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.daily,
        timeMinutes: 9 * 60,
        startsOn: DateTime(2026, 11, 1),
        endsOn: DateTime(2026, 11, 5),
        after: DateTime(2026, 11, 8),
      );

      expect(next, isNull);
    });

    test('biweekly keeps the two-week cadence', () {
      final next = ScheduleCalculator.nextRun(
        recurrence: ScheduleRecurrence.biweekly,
        timeMinutes: 9 * 60,
        startsOn: DateTime(2026, 11, 2),
        daysOfWeek: const [DateTime.monday],
        after: DateTime(2026, 11, 9),
      );

      expect(next, DateTime(2026, 11, 16, 9));
    });
  });
}
