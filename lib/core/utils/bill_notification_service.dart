import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../data/local/database.dart';
import 'currency_formatter.dart';
import 'date_formatters.dart';

/// Local notification scheduler and permission manager for monthly/yearly
/// subscriptions, recurring bills, and daily savings reminders.
class BillNotificationService {
  static const String _channelId = 'finledger_bill_reminders';
  static const String _channelName = 'Bills & Subscription Reminders';
  static const String _channelDescription =
      'Upcoming monthly and yearly bill payment alerts';

  static const String _savingsChannelId = 'finledger_savings_reminders';
  static const String _savingsChannelName = 'Daily Savings Reminders';
  static const String _savingsChannelDescription =
      'Daily reminders to log your savings transfer';
  static const String _savingsCategoryId = 'finledger_savings_actions';

  final FlutterLocalNotificationsPlugin _plugin;
  final StreamController<String> _payloadController =
      StreamController<String>.broadcast();
  bool _initialized = false;
  String? _initialPayload;

  BillNotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  /// Stream of notification payloads emitted when the user taps a reminder.
  Stream<String> get payloadStream => _payloadController.stream;

  /// Returns and clears the payload if the app was cold-launched from a
  /// notification tap.
  String? consumeInitialPayload() {
    final p = _initialPayload;
    _initialPayload = null;
    return p;
  }

  /// Deterministic positive 31-bit notification ID derived from [billId].
  static int notificationIdFor(String billId) => billId.hashCode & 0x7fffffff;

  /// Deterministic positive 31-bit notification ID derived from [goalId].
  static int savingsNotificationIdFor(String goalId) =>
      ('sav:$goalId').hashCode & 0x7fffffff;

  /// Computes the local [DateTime] when a bill reminder should fire for [bill],
  /// returning `null` if the bill is inactive, deleted, or its due date is
  /// already strictly before today.
  static DateTime? computeReminderDateTime(Bill bill, {DateTime? now}) {
    if (!bill.isActive || bill.isDeleted) return null;

    final ref = now ?? DateTime.now();
    final todayStart = DateTime(ref.year, ref.month, ref.day);
    final dueLocal = bill.nextDueDate.toLocal();
    final dueDay = DateTime(dueLocal.year, dueLocal.month, dueLocal.day);

    if (dueDay.isBefore(todayStart)) {
      return null;
    }

    final targetDay =
        dueDay.subtract(Duration(days: bill.reminderDaysBefore));
    final candidate = DateTime(
      targetDay.year,
      targetDay.month,
      targetDay.day,
      bill.reminderHour,
      bill.reminderMinute,
    );

    if (candidate.isAfter(ref)) {
      return candidate;
    }

    return ref.add(const Duration(seconds: 10));
  }

  /// Computes the next local occurrence for a daily savings reminder.
  static DateTime nextDailySavingsDateTime({
    required int hour,
    required int minute,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    var candidate = DateTime(ref.year, ref.month, ref.day, hour, minute);
    if (!candidate.isAfter(ref)) {
      candidate = candidate.add(const Duration(days: 1));
    }
    return candidate;
  }

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    tz_data.initializeTimeZones();

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    final darwinInit = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          _savingsCategoryId,
          actions: [
            DarwinNotificationAction.plain(
              'today_saved',
              'Saved Today',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );

    final initSettings = InitializationSettings(
      android: androidInit,
      iOS: darwinInit,
      macOS: darwinInit,
    );

    try {
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null && payload.isNotEmpty) {
            _payloadController.add(payload);
          }
        },
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final payload = launchDetails?.notificationResponse?.payload;
        if (payload != null && payload.isNotEmpty) {
          _initialPayload = payload;
        }
      }

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDescription,
          importance: Importance.high,
        ),
      );
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _savingsChannelId,
          _savingsChannelName,
          description: _savingsChannelDescription,
          importance: Importance.high,
        ),
      );
      _initialized = true;
    } catch (_) {
      // Gracefully ignore missing plugin channels in unit/widget tests.
    }
  }

  Future<bool> areNotificationsEnabled() async {
    if (kIsWeb) return false;
    try {
      await initialize();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        return await androidPlugin.areNotificationsEnabled() ?? false;
      }
      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (iosPlugin != null) {
        final perms = await iosPlugin.checkPermissions();
        return perms?.isEnabled ?? false;
      }
      final macPlugin = _plugin.resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin>();
      if (macPlugin != null) {
        final perms = await macPlugin.checkPermissions();
        return perms?.isEnabled ?? false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Requests OS notification permissions (Android 13+ `POST_NOTIFICATIONS`
  /// and iOS/macOS alert/sound/badge).
  Future<bool> requestNotificationPermission() async {
    if (kIsWeb) return false;
    try {
      await initialize();
      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      if (androidPlugin != null) {
        return await androidPlugin.requestNotificationsPermission() ?? false;
      }
      final iosPlugin = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      if (iosPlugin != null) {
        return await iosPlugin.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ) ??
            false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Schedules or cancels the notification for [bill] and returns the scheduled
  /// local reminder [DateTime], or `null` if none was scheduled.
  Future<DateTime?> scheduleBillReminder(
    Bill bill,
    CurrencyConfig config,
  ) async {
    if (kIsWeb) return null;
    try {
      await initialize();
      final id = notificationIdFor(bill.id);
      await _plugin.cancel(id: id);

      final scheduledLocal = computeReminderDateTime(bill);
      if (scheduledLocal == null) return null;

      final tzTime = tz.TZDateTime.from(scheduledLocal.toUtc(), tz.UTC);
      final amountText = CurrencyFormatter.format(
        bill.amountMinor,
        config: config,
      );
      final dueLabel = DateFormatters.shortDate(bill.nextDueDate);
      final freqLabel =
          bill.frequency == 'yearly' ? 'Yearly bill' : 'Monthly bill';

      await _plugin.zonedSchedule(
        id: id,
        title: 'Bill Reminder: ${bill.title}',
        body: '$freqLabel ($amountText) due on $dueLabel',
        scheduledDate: tzTime,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'bill:${bill.id}',
      );
      return scheduledLocal;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelBillReminder(String billId) async {
    if (kIsWeb) return;
    try {
      await initialize();
      await _plugin.cancel(id: notificationIdFor(billId));
    } catch (_) {}
  }

  Future<void> syncAllBillReminders(
    List<Bill> bills,
    CurrencyConfig config,
  ) async {
    for (final bill in bills) {
      if (bill.isActive && !bill.isDeleted) {
        await scheduleBillReminder(bill, config);
      } else {
        await cancelBillReminder(bill.id);
      }
    }
  }

  /// Schedules a daily repeating notification for [goal] with a "Saved Today"
  /// action button that opens the quick-transfer sheet.
  Future<DateTime?> scheduleDailySavingsReminder(
    SavingsGoal goal,
    CurrencyConfig config,
  ) async {
    if (kIsWeb) return null;
    try {
      await initialize();
      final id = savingsNotificationIdFor(goal.id);
      await _plugin.cancel(id: id);

      if (!goal.reminderEnabled || goal.isDeleted) return null;

      final nextLocal = nextDailySavingsDateTime(
        hour: goal.reminderHour,
        minute: goal.reminderMinute,
      );
      final tzTime = tz.TZDateTime.from(nextLocal.toUtc(), tz.UTC);
      final amountText = CurrencyFormatter.format(
        goal.defaultDailyAmountMinor,
        config: config,
      );

      await _plugin.zonedSchedule(
        id: id,
        title: 'Save Today: ${goal.title}',
        body:
            'Tap "Saved Today" to transfer $amountText (or adjust amount) to savings.',
        scheduledDate: tzTime,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _savingsChannelId,
            _savingsChannelName,
            channelDescription: _savingsChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
            actions: [
              AndroidNotificationAction(
                'today_saved',
                'Saved Today',
                showsUserInterface: true,
              ),
            ],
          ),
          iOS: DarwinNotificationDetails(
            categoryIdentifier: _savingsCategoryId,
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: 'savings:${goal.id}',
      );
      return nextLocal;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelSavingsReminder(String goalId) async {
    if (kIsWeb) return;
    try {
      await initialize();
      await _plugin.cancel(id: savingsNotificationIdFor(goalId));
    } catch (_) {}
  }

  Future<void> showTestSavingsNotification(
    SavingsGoal goal,
    CurrencyConfig config,
  ) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final amountText = CurrencyFormatter.format(
        goal.defaultDailyAmountMinor,
        config: config,
      );
      await _plugin.show(
        id: savingsNotificationIdFor(goal.id),
        title: 'Save Today: ${goal.title}',
        body: 'Tap to transfer $amountText into your savings account.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _savingsChannelId,
            _savingsChannelName,
            channelDescription: _savingsChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
            actions: [
              AndroidNotificationAction(
                'today_saved',
                'Saved Today',
                showsUserInterface: true,
              ),
            ],
          ),
          iOS: DarwinNotificationDetails(
            categoryIdentifier: _savingsCategoryId,
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: 'savings:${goal.id}',
      );
    } catch (_) {}
  }

  Future<void> showTestNotification(CurrencyConfig config) async {
    if (kIsWeb) return;
    try {
      await initialize();
      final sample = CurrencyFormatter.format(49900, config: config);
      await _plugin.show(
        id: 999999,
        title: 'FinLedger Reminders Active',
        body: 'You will be notified before bills (e.g. $sample) are due.',
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: _channelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
      );
    } catch (_) {}
  }
}
