import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';
import 'recurrence_form.dart';

/// Lista os lançamentos que se repetem todo mês e deixa parar cada um.
/// Para criar um, use "Repetir todo mês" na tela de lançar.
Future<void> showRecurringSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _RecurringSheet(),
    );

class _RecurringSheet extends ConsumerWidget {
  const _RecurringSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(ledgerProvider).value;
    final rules = l?.recurrences ?? const <Recurrence>[];
    String payText(Recurrence r) {
      if (r.type == TxType.income) return 'Conta';
      if (r.pay == payCash) return 'Dinheiro';
      if (r.pay == payAccount) return 'Débito';
      return l?.cards.where((c) => c.id == r.pay).firstOrNull?.name ?? 'Cartão';
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Lançamentos recorrentes', style: display(20)),
          const SizedBox(height: 4),
          Text('Lançados sozinhos todo mês. Para criar um, ligue "Repetir todo mês" ao lançar.',
              style: body(12, color: AppColors.muted)),
          const SizedBox(height: 14),
          if (rules.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('Nenhum ainda.', key: const Key('recEmpty'), style: body(14, color: AppColors.muted)),
            )
          else
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final r in rules)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(r.desc, style: body(15, w: FontWeight.w500), overflow: TextOverflow.ellipsis),
                          Text(
                              'Todo dia ${r.day} · ${payText(r)} · próximo ${dayMonthShort(nextDate(r))}',
                              key: Key('recInfo_${r.id}'),
                              style: body(12, color: AppColors.muted)),
                        ]),
                      ),
                      Text(
                          '${r.type == TxType.income ? '+' : '−'} ${brl(r.amountCents)}',
                          key: Key('recAmount_${r.id}'),
                          style: body(14, w: FontWeight.w700,
                              color: r.type == TxType.income ? AppColors.inn : AppColors.text)),
                      TextButton(
                        key: Key('recEdit_${r.id}'),
                        onPressed: () => showRecurrenceForm(context, r),
                        child: Text('Editar', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
                      ),
                      TextButton(
                        key: Key('recStop_${r.id}'),
                        onPressed: () => _stop(context, ref, r),
                        child: Text('Parar', style: body(13, color: AppColors.out)),
                      ),
                    ]),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }

  Future<void> _stop(BuildContext context, WidgetRef ref, Recurrence r) async {
    final repo = ref.read(repositoryProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Parar de repetir?', style: display(18)),
        content: Text(
            '"${r.desc}" não será mais lançado sozinho. O que já foi lançado continua no app.',
            style: body(14, color: AppColors.muted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar', style: body(14, color: AppColors.muted))),
          TextButton(
              key: const Key('recStopYes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Parar', style: body(14, w: FontWeight.w700, color: AppColors.out))),
        ],
      ),
    );
    if (ok == true) await repo.stopRecurrence(r.id);
  }
}
