import 'package:intl/intl.dart';

/// Shared date and calendar-month formatting helpers for FinLedger.
class DateFormatters {
  DateFormatters._();

  static final DateFormat _monthYear = DateFormat('MMMM yyyy');
  static final DateFormat _shortMonth = DateFormat('MMM');
  static final DateFormat _dayHeader = DateFormat('EEEE, d MMM');
  static final DateFormat _dateTimeChip = DateFormat('d MMM yyyy, HH:mm');
  static final DateFormat _shortDate = DateFormat('d MMM yyyy');

  static String monthYear(int year, int month) =>
      _monthYear.format(DateTime(year, month, 1));

  static String shortMonth(int year, int month) =>
      _shortMonth.format(DateTime(year, month, 1));

  static String dayHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(target).inDays;

    if (diffDays == 0) {
      return 'Today • ${_dayHeader.format(target)}';
    }
    if (diffDays == 1) {
      return 'Yesterday • ${_dayHeader.format(target)}';
    }
    return _dayHeader.format(target);
  }

  static String dateTimeChip(DateTime dt) =>
      _dateTimeChip.format(dt.toLocal());

  static String shortDate(DateTime dt) => _shortDate.format(dt.toLocal());

  static String yearMonthKey(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  static ({int year, int month}) previousMonth(int year, int month) {
    if (month == 1) {
      return (year: year - 1, month: 12);
    }
    return (year: year, month: month - 1);
  }

  static ({int year, int month}) nextMonth(int year, int month) {
    if (month == 12) {
      return (year: year + 1, month: 1);
    }
    return (year: year, month: month + 1);
  }

  /// Returns chronological `(year, month)` tuples for the trailing [count]
  /// months ending at `(endYear, endMonth)` inclusive.
  static List<({int year, int month})> trailingMonths(
    int endYear,
    int endMonth, {
    int count = 6,
  }) {
    final list = <({int year, int month})>[];
    var cursor = (year: endYear, month: endMonth);
    for (var i = 0; i < count; i++) {
      list.add(cursor);
      cursor = previousMonth(cursor.year, cursor.month);
    }
    return list.reversed.toList(growable: false);
  }
}
