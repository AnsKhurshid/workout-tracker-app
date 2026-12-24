import 'package:intl/intl.dart';

/// Dates shown in the app, in the device's local time.
abstract final class AppDates {
  /// "Tue 22 Dec"
  static String day(DateTime utc) => DateFormat('EEE d MMM').format(utc.toLocal());

  /// "Tue 22 Dec 2025", used when the year differs from now.
  static String dayWithYear(DateTime utc) => DateFormat('EEE d MMM y').format(utc.toLocal());

  /// "22 Dec"
  static String short(DateTime utc) => DateFormat('d MMM').format(utc.toLocal());

  /// "December 2026"
  static String month(DateTime utc) => DateFormat('MMMM y').format(utc.toLocal());

  /// "18:05"
  static String time(DateTime utc) => DateFormat('HH:mm').format(utc.toLocal());

  /// [day], with the year when it is not [now]'s year.
  static String smartDay(DateTime utc, DateTime now) =>
      utc.toLocal().year == now.toLocal().year ? day(utc) : dayWithYear(utc);
}
