import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late String _selDay = ymd(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final ym = ref.watch(monthProvider);
    final async = ref.watch(ledgerProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erro: $e')),
      data: (l) => _body(l, ym),
    );
  }

  Widget _body(Ledger l, String ym) {
    final mt = l.monthTx(ym);
    final tin = Ledger.sum(mt.where((t) => t.type == TxType.income));
    final tout = Ledger.sum(mt.where((t) => t.isExpense));
    final pend = l.cards.where((c) => c.closingDay == null).toList();
    final now = DateTime.now();
    final dayTx = l.tx.where((t) => t.date == _selDay).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            const Icon(Icons.timeline, color: AppColors.accent, size: 22),
            const SizedBox(width: 8),
            Text('Caminho', style: display(18)),
          ]),
          TextButton(
            onPressed: () async {
              await ref.read(repositoryProvider).resetToSeed();
              if (mounted) _toast('Dados de exemplo restaurados');
            },
            child: Text('Restaurar exemplo', style: body(13, color: AppColors.muted)),
          ),
        ]),
        const SizedBox(height: 16),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Saldo em conta', style: body(13, color: AppColors.muted)),
            const SizedBox(height: 2),
            Text(brl(l.balance()), key: const Key('balance'), style: display(38)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _pill('Entradas ${brl(tin)}', AppColors.inn),
              _pill('Saídas ${brl(tout)}', AppColors.out),
            ]),
          ]),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Pendências',
          trailing: Text('${pend.length}', style: body(12, color: AppColors.muted)),
          child: pend.isEmpty
              ? Text('Nenhuma pendência. Tudo certo por aqui.',
                  style: body(13, color: AppColors.muted))
              : Column(children: [for (final c in pend) _pending(c)]),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Seus cartões',
          child: Column(children: [
            for (var i = 0; i < l.cards.length; i++) _cardRow(l, l.cards[i], now, i == 0),
          ]),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Calendário de gastos',
          trailing: MonthNav(
              ym: ym,
              onChange: (v) {
                ref.read(monthProvider.notifier).set(v);
                setState(() => _selDay = '$v-01');
              }),
          child: _calendar(l, ym, dayTx),
        ),
        const SizedBox(height: 16),
        AppCard(
          title: 'Últimos lançamentos',
          child: TxList(txs: l.recent(5), cards: l.cards),
        ),
      ],
    );
  }

  Widget _pill(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
            color: AppColors.surface2,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: AppColors.line)),
        child: Text(t, style: body(12, color: c)),
      );

  Widget _pending(CardAccount c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _askClosing(c),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0x1AF2B84B),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x59F2B84B)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, color: AppColors.accent, size: 20),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Falta a data de fechamento de ${c.name}',
                      style: body(14, w: FontWeight.w500)),
                  Text('Sem ela a fatura estimada fica imprecisa. Toque para informar.',
                      style: body(12, color: AppColors.muted)),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _cardRow(Ledger l, CardAccount c, DateTime now, bool first) => Container(
        padding: EdgeInsets.fromLTRB(0, first ? 0 : 12, 0, 12),
        decoration: BoxDecoration(
            border: first ? null : const Border(top: BorderSide(color: AppColors.line))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: body(15, w: FontWeight.w500)),
              Text(c.closingDay != null ? 'Fecha dia ${c.closingDay}' : 'Fechamento não informado',
                  style: body(12, color: AppColors.muted)),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('Fatura estimada', style: body(12, color: AppColors.muted)),
            Text(brl(l.invoice(c, now)), style: display(18)),
          ]),
        ]),
      );

  Widget _calendar(Ledger l, String ym, List<Tx> dayTx) {
    final spend = l.dailySpend(ym);
    final maxV = spend.values.fold<int>(1, (a, b) => b > a ? b : a);
    final today = ymd(DateTime.now());
    final first = DateTime(int.parse(ym.substring(0, 4)), int.parse(ym.substring(5, 7)), 1).weekday % 7;
    final cells = <Widget>[
      for (final w in ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'])
        Center(child: Text(w, style: body(11, color: AppColors.muted))),
      for (var i = 0; i < first; i++) const SizedBox.shrink(),
    ];
    for (var d = 1; d <= daysIn(ym); d++) {
      final date = '$ym-${d.toString().padLeft(2, '0')}';
      final v = spend[date] ?? 0;
      final future = date.compareTo(today) > 0;
      final sel = date == _selDay;
      cells.add(Semantics(
        button: true,
        label: '$d, gasto ${brl(v)}',
        child: GestureDetector(
          onTap: () => setState(() => _selDay = date),
          child: Container(
            decoration: BoxDecoration(
              color: v > 0
                  ? AppColors.out.withValues(alpha: 0.18 + 0.72 * v / maxV)
                  : AppColors.surface2,
              borderRadius: BorderRadius.circular(8),
              border: sel
                  ? Border.all(color: AppColors.accent, width: 2)
                  : date == today
                      ? Border.all(color: AppColors.text, width: 1.5)
                      : null,
            ),
            alignment: Alignment.center,
            child: Opacity(
                opacity: future ? .5 : 1,
                child: Text('$d',
                    style: body(12, color: v > 0 ? Colors.white : (future ? AppColors.muted : AppColors.text)))),
          ),
        ),
      ));
    }
    final daySpend = Ledger.sum(dayTx.where((t) => t.isExpense));
    final label = dayLabel(_selDay);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        children: cells,
      ),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('menos gasto', style: body(11, color: AppColors.muted)),
        Text('mais gasto', style: body(11, color: AppColors.muted)),
      ]),
      Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${label[0].toUpperCase()}${label.substring(1)} · ${brl(daySpend)}',
              style: body(13, w: FontWeight.w500, color: AppColors.muted)),
          const SizedBox(height: 8),
          TxList(txs: dayTx, cards: l.cards, empty: 'Nenhum lançamento neste dia.'),
        ]),
      ),
    ]);
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _askClosing(CardAccount c) async {
    final ctrl = TextEditingController();
    final day = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 20, 16, 24 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Fechamento de ${c.name}', style: display(18)),
          const SizedBox(height: 6),
          Text('Informe o dia do mês em que a fatura fecha (1 a 28).',
              style: body(13, color: AppColors.muted)),
          const SizedBox(height: 14),
          TextField(
            key: const Key('closingDay'),
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: body(18),
            decoration: const InputDecoration(hintText: 'Ex.: 20', filled: true,
                fillColor: AppColors.bg, border: OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent, foregroundColor: AppColors.accentInk,
                  padding: const EdgeInsets.all(15)),
              onPressed: () {
                final v = int.tryParse(ctrl.text);
                if (v == null || v < 1 || v > 28) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('Use um dia entre 1 e 28.')));
                  return;
                }
                Navigator.pop(ctx, v);
              },
              child: Text('Salvar', style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
            ),
          ),
        ]),
      ),
    );
    if (day != null) {
      await ref.read(repositoryProvider).setClosingDay(c.id, day);
      if (mounted) _toast('Fechamento salvo');
    }
  }
}
