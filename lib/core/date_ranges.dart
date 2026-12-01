/// Local-calendar date range helpers shared by reports, search and dashboard.
class DateRanges {
  DateRanges._();

  static DateTime startOfDay(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// Exclusive upper bound for a selected calendar date.
  static DateTime endExclusive(DateTime value) =>
      startOfDay(value).add(const Duration(days: 1));

  /// Whether [value] falls within inclusive calendar dates [from] and [to].
  static bool contains(DateTime value, {DateTime? from, DateTime? to}) {
    final lower = from == null ? null : startOfDay(from);
    final upper = to == null ? null : endExclusive(to);
    return (lower == null || !value.isBefore(lower)) &&
        (upper == null || value.isBefore(upper));
  }

  /// Monday at 00:00 local time for the week containing [now].
  static DateTime startOfWeek(DateTime now) {
    final today = startOfDay(now);
    return today.subtract(Duration(days: today.weekday - DateTime.monday));
  }

  /// Exclusive upper bound including all transactions dated today.
  static DateTime endOfTodayExclusive(DateTime now) => endExclusive(now);
}
