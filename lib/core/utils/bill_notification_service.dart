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

  static const String _cashbookChannelId = 'finledger_cashbook_reminders';
  static const String _cashbookChannelName = 'Cashbook Due Date Reminders';
  static const String _cashbookChannelDescription =
      'Reminders for lent and borrowed money due dates';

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

  /// Deterministic positive 31-bit notification ID derived from [entryId].
  static int cashbookNotificationIdFor(String entryId) =>
      ('cb:$entryId').hashCode & 0x7fffffff;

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
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _cashbookChannelId,
          _cashbookChannelName,
          description: _cashbookChannelDescription,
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
        final notifGranted =
            await androidPlugin.requestNotificationsPermission() ?? false;
        if (notifGranted) {
          final canExact =
              await androidPlugin.canScheduleExactNotifications() ?? true;
          if (!canExact) {
            await androidPlugin.requestExactAlarmsPermission();
          }
        }
        return notifGranted;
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

  Future<AndroidScheduleMode> _resolveAndroidScheduleMode() async {
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) {
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
    final canExact =
        await androidPlugin.canScheduleExactNotifications() ?? false;
    return canExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
  }

  Future<void> _zonedScheduleWithFallback({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required NotificationDetails notificationDetails,
    DateTimeComponents? matchDateTimeComponents,
    String? payload,
  }) async {
    final mode = await _resolveAndroidScheduleMode();
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        androidScheduleMode: mode,
        matchDateTimeComponents: matchDateTimeComponents,
        payload: payload,
      );
    } catch (_) {
      if (mode != AndroidScheduleMode.inexactAllowWhileIdle) {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: notificationDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: matchDateTimeComponents,
          payload: payload,
        );
      } else {
        rethrow;
      }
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

      final now = DateTime.now();
      final scheduledLocal = computeReminderDateTime(bill, now: now);
      if (scheduledLocal == null) return null;

      final tzTime = tz.TZDateTime.from(scheduledLocal.toUtc(), tz.UTC);
      final amountText = CurrencyFormatter.format(
        bill.amountMinor,
        config: config,
      );
      final dueLabel = DateFormatters.shortDate(bill.nextDueDate);
      final freqLabel =
          bill.frequency == 'yearly' ? 'Yearly bill' : 'Monthly bill';
      final isRecurringCandidate = scheduledLocal.isAfter(
        now.add(const Duration(seconds: 20)),
      );
      final repeatComponents = isRecurringCandidate
          ? (bill.frequency == 'yearly'
              ? DateTimeComponents.dateAndTime
              : DateTimeComponents.dayOfMonthAndTime)
          : null;

      await _zonedScheduleWithFallback(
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
        matchDateTimeComponents: repeatComponents,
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

      await _zonedScheduleWithFallback(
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

  /// Schedules a 9:00 AM due-date reminder for an unsettled [CashbookEntry].
  Future<DateTime?> scheduleCashbookDueReminder({
    required CashbookEntry entry,
    required int remainingMinor,
    required CurrencyConfig config,
  }) async {
    if (kIsWeb) return null;
    try {
      await initialize();
      final id = cashbookNotificationIdFor(entry.id);
      await _plugin.cancel(id: id);

      final due = entry.dueDate;
      if (due == null || entry.isDeleted || remainingMinor <= 0) return null;

      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final dueLocal = due.toLocal();
      final dueDay = DateTime(dueLocal.year, dueLocal.month, dueLocal.day);
      if (dueDay.isBefore(todayStart)) return null;

      final morningTarget =
          DateTime(dueDay.year, dueDay.month, dueDay.day, 9, 0);
      final scheduledLocal = morningTarget.isAfter(now)
          ? morningTarget
          : now.add(const Duration(seconds: 10));
      final tzTime = tz.TZDateTime.from(scheduledLocal.toUtc(), tz.UTC);
      final amountText = CurrencyFormatter.format(
        remainingMinor,
        config: config,
      );
      final isLent = entry.direction == 'lent';

      await _zonedScheduleWithFallback(
        id: id,
        title: isLent
            ? 'Collect from ${entry.personName}'
            : 'Repay ${entry.personName}',
        body: isLent
            ? '$amountText lent to ${entry.personName} is due today.'
            : '$amountText borrowed from ${entry.personName} is due today.',
        scheduledDate: tzTime,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            _cashbookChannelId,
            _cashbookChannelName,
            channelDescription: _cashbookChannelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: 'cashbook:${entry.id}',
      );
      return scheduledLocal;
    } catch (_) {
      return null;
    }
  }

  Future<void> cancelCashbookDueReminder(String entryId) async {
    if (kIsWeb) return;
    try {
      await initialize();
      await _plugin.cancel(id: cashbookNotificationIdFor(entryId));
    } catch (_) {}
  }

  /// Syncs all active Bills, enabled Savings Goals, and unsettled Cashbook due
  /// dates (safe to call on app launch or resume).
  Future<void> syncAllReminders({
    required List<Bill> bills,
    required List<SavingsGoal> goals,
    required List<({CashbookEntry entry, int remainingMinor})> cashbookItems,
    required CurrencyConfig config,
  }) async {
    await syncAllBillReminders(bills, config);
    for (final g in goals) {
      if (g.reminderEnabled && !g.isDeleted) {
        await scheduleDailySavingsReminder(g, config);
      } else {
        await cancelSavingsReminder(g.id);
      }
    }
    for (final item in cashbookItems) {
      if (item.entry.dueDate != null &&
          !item.entry.isDeleted &&
          item.remainingMinor > 0) {
        await scheduleCashbookDueReminder(
          entry: item.entry,
          remainingMinor: item.remainingMinor,
          config: config,
        );
      } else {
        await cancelCashbookDueReminder(item.entry.id);
      }
    }
  }
}
