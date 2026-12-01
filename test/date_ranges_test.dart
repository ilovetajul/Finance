import 'package:flutter_test/flutter_test.dart';
import 'package:financeflow/core/date_ranges.dart';

void main() {
  group('DateRanges.contains', () {
    final from = DateTime(2026, 11, 1, 18);
    final to = DateTime(2026, 11, 30, 9);

    test('includes the complete selected start and end calendar days', () {
      expect(DateRanges.contains(DateTime(2026, 11, 1), from: from, to: to), true);
      expect(DateRanges.contains(DateTime(2026, 11, 30, 23, 59, 59), from: from, to: to), true);
    });

    test('excludes midnight immediately after the selected end date', () {
      expect(DateRanges.contains(DateTime(2026, 12, 1), from: from, to: to), false);
    });

    test('supports an open start or end', () {
      expect(DateRanges.contains(DateTime(2026, 10, 31), to: to), true);
      expect(DateRanges.contains(DateTime(2026, 11, 1), from: from), true);
    });
  });

  test('week starts Monday at local midnight and includes today', () {
    final now = DateTime(2026, 12, 2, 15, 30); // Wednesday
    expect(DateRanges.startOfWeek(now), DateTime(2026, 11, 30));
    expect(DateRanges.endOfTodayExclusive(now), DateTime(2026, 12, 3));
  });
}
