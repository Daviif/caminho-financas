import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/reminder_service.dart';
import '../../core/theme.dart';
import '../../domain/reminders.dart';

/// Liga os lembretes de vencimento de fatura e escolhe quantos dias antes avisar.
Future<void> showReminderSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _ReminderSheet(),
    );

class _ReminderSheet extends ConsumerStatefulWidget {
  const _ReminderSheet();
  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  String? _msg;

  Future<void> _toggle(bool on, ReminderConfig cfg) async {
    final repo = ref.read(repositoryProvider);
    if (on) {
      bool ok;
      try {
        ok = await ref.read(reminderSchedulerProvider).requestPermission();
      } on Object {
        ok = false;
      }
      if (!mounted) return;
      if (!ok) {
        setState(() => _msg =
            'O iPhone não deixou avisar. Ative em Ajustes › Notificações › Caminho e tente de novo.');
        return;
      }
    }
    setState(() => _msg = null);
    await repo.setReminders(on: on, daysBefore: cfg.daysBefore);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(ledgerProvider).value?.reminders ?? const ReminderConfig();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Lembretes de fatura', style: display(20)),
          const SizedBox(height: 4),
          Text(
              'O iPhone avisa às $reminderHour h antes de a fatura vencer, no dia e se passar do dia sem pagar. '
              'O aviso não mostra valores, porque aparece na tela bloqueada.',
              style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('remindSwitch'),
            contentPadding: EdgeInsets.zero,
            activeThumbColor: AppColors.accent,
            title: Text('Avisar do vencimento', style: body(15, w: FontWeight.w500)),
            value: cfg.on,
            onChanged: (v) => _toggle(v, cfg),
          ),
          if (_msg != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_msg!, key: const Key('remindMsg'), style: body(13, color: AppColors.out)),
            ),
          if (cfg.on) ...[
            Text('Avisar antes', style: body(12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final d in ReminderConfig.dayOptions)
                GestureDetector(
                  key: Key('remindDays_$d'),
                  onTap: () => ref.read(repositoryProvider).setReminders(on: true, daysBefore: d),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: cfg.daysBefore == d ? AppColors.surface2 : AppColors.surface,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: cfg.daysBefore == d ? AppColors.accent : AppColors.line),
                    ),
                    child: Text(d == 1 ? '1 dia' : '$d dias', style: body(13)),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
