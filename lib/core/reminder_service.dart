import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../domain/reminders.dart';
import 'providers.dart';

/// Avisos agendados no iPhone. Fica atrás de uma interface para os testes.
abstract class ReminderScheduler {
  /// Pede permissão para notificar. true = o iPhone deixou.
  Future<bool> requestPermission();

  /// Troca todos os avisos agendados por [reminders].
  Future<void> replaceAll(List<Reminder> reminders);
}

class DeviceReminderScheduler implements ReminderScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> _init() async {
    if (_ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, sound: true) ?? false;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        // instante absoluto: em UTC dispara na hora certa em qualquer fuso
        scheduledDate: tz.TZDateTime.from(r.when, tz.UTC),
        notificationDetails: const NotificationDetails(iOS: DarwinNotificationDetails()),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
      );
    }
  }
}

final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => DeviceReminderScheduler());

/// Mantém os avisos do iPhone em dia: refaz o plano quando os dados mudam e
/// quando o app volta de segundo plano (passou um dia, uma fatura fechou...).
class ReminderSync extends ConsumerStatefulWidget {
  const ReminderSync({super.key, required this.child, this.clock});
  final Widget child;
  final DateTime Function()? clock;
  @override
  ConsumerState<ReminderSync> createState() => _ReminderSyncState();
}

class _ReminderSyncState extends ConsumerState<ReminderSync> with WidgetsBindingObserver {
  List<Reminder>? _last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  Future<void> _sync() async {
    final l = ref.read(ledgerProvider).value;
    if (l == null) return;
    final plan = planReminders(l, (widget.clock ?? DateTime.now)(), l.reminders);
    // desligado e nunca ligado nesta sessão: não mexe no sistema
    if (_last == null && plan.isEmpty && !l.reminders.on) return;
    if (_last != null && _same(_last!, plan)) return;
    _last = plan;
    try {
      await ref.read(reminderSchedulerProvider).replaceAll(plan);
    } on Object {
      _last = null; // tenta de novo na próxima mudança
    }
  }

  static bool _same(List<Reminder> a, List<Reminder> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(ledgerProvider, (_, __) => _sync());
    return widget.child;
  }
}
