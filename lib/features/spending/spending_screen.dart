import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/category_icon.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import 'package:go_router/go_router.dart';

import '../budget/budget_sheet.dart';

class SpendingScreen extends ConsumerStatefulWidget {
  const SpendingScreen({super.key});
  @override
  ConsumerState<SpendingScreen> createState() => _SpendingScreenState();
}

class _SpendingScreenState extends ConsumerState<SpendingScreen> {
  String? _open;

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

  String _monthName(String ym) => monthLabel(ym).split(' de ').first;

  Widget _body(Ledger l, String ym) {
    final s = l.summary(ym);
    final prevName = _monthName(addMonths(ym, -1));
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Gastos', style: display(21)),
          Container(
            decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: AppColors.line)),
            child: MonthNav(
                ym: ym,
                onChange: (v) {
                  ref.read(monthProvider.notifier).set(v);
                  setState(() => _open = null);
                }),
          ),
        ]),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            key: const Key('seeYear'),
            onPressed: () => context.go('/year'),
            icon: const Icon(Icons.bar_chart, size: 16, color: AppColors.accent),
            label: Text('Ver o ano', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
          ),
        ),
        const SizedBox(height: 4),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Total gasto no mês', style: body(13, color: AppColors.muted)),
            const SizedBox(height: 4),
            Text(brl(s.totalCents), key: const Key('monthTotal'), style: display(42)),
            const SizedBox(height: 10),
            _deltaChip(s, prevName),
            const SizedBox(height: 22),
            Row(children: [
              Semantics(
                label: 'Gráfico de gastos por categoria',
                child: CustomPaint(
                  size: const Size(150, 150),
                  painter: DonutPainter(s.categories, s.totalCents),
                  child: SizedBox(
                    width: 150,
                    height: 150,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text('${s.categories.length}', style: display(28)),
                      Text(s.categories.length == 1 ? 'categoria' : 'categorias',
                          style: body(11, color: AppColors.muted)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Expanded(child: _legend(s)),
            ]),
          ]),
        ),
        const SizedBox(height: 28),
        ..._budgets(l, ym, s),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Por categoria', style: display(17)),
          Text('variação vs $prevName', style: body(12, color: AppColors.muted)),
        ]),
        const SizedBox(height: 10),
        AppCard(
          child: s.categories.isEmpty
              ? Text('Nenhum gasto neste mês.', style: body(13, color: AppColors.muted))
              : Column(children: [
                  for (var i = 0; i < s.categories.length; i++)
                    _row(l, ym, s, s.categories[i], i == 0),
                ]),
        ),
      ],
    );
  }

  /// Orçamentos do mês: quanto cada categoria já usou do que você definiu.
  List<Widget> _budgets(Ledger l, String ym, MonthSummary s) {
    final bs = l.budgetStatuses(ym);
    if (bs.isEmpty) {
      if (s.categories.isEmpty) return const [];
      return [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('budgetStart'),
            onPressed: () => showBudgetSheet(context),
            icon: const Icon(Icons.flag_outlined, size: 16, color: AppColors.accent),
            label: Text('Definir orçamento por categoria',
                style: body(13, w: FontWeight.w700, color: AppColors.accent)),
          ),
        ),
        const SizedBox(height: 12),
      ];
    }
    return [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('Orçamentos', style: display(17)),
        TextButton(
          key: const Key('budgetEdit'),
          onPressed: () => showBudgetSheet(context),
          child: Text('Editar', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
        ),
      ]),
      const SizedBox(height: 6),
      AppCard(
        child: Column(children: [
          for (var i = 0; i < bs.length; i++)
            Padding(
              key: Key('budgetRow_${bs[i].cat}'),
              padding: EdgeInsets.only(top: i == 0 ? 0 : 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(bs[i].cat, style: body(14, w: FontWeight.w500))),
                  Text('${brl(bs[i].spentCents)} de ${brl(bs[i].limitCents)}',
                      style: body(12, color: AppColors.muted)),
                ]),
                const SizedBox(height: 6),
                BudgetBar(bs[i]),
                const SizedBox(height: 4),
                Text(budgetText(bs[i]),
                    key: Key('budgetText_${bs[i].cat}'),
                    style: body(12, w: FontWeight.w500, color: budgetColor(bs[i]))),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 28),
    ];
  }

  Widget _deltaChip(MonthSummary s, String prevName) {
    final dt = Ledger.pct(s.totalCents, s.prevTotalCents);
    if (dt == null) {
      return Text('sem dados do mês anterior', style: body(12, color: AppColors.muted));
    }
    final down = dt < 0;
    final same = dt == 0;
    final c = same ? AppColors.muted : (down ? AppColors.inn : AppColors.out);
    final text = same
        ? 'igual a $prevName'
        : '${dt.abs()}% ${down ? 'menos' : 'mais'} que em $prevName';
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: c.withValues(alpha: 0.3)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!same) Icon(down ? Icons.arrow_downward : Icons.arrow_upward, size: 13, color: c),
        if (!same) const SizedBox(width: 6),
        Flexible(child: Text(text, key: const Key('monthDelta'), style: body(12, w: FontWeight.w700, color: c))),
      ]),
    );
  }

  /// As três maiores categorias e o resto agrupado.
  Widget _legend(MonthSummary s) {
    if (s.totalCents <= 0) return const SizedBox.shrink();
    final top = s.categories.take(3).toList();
    final rest = s.categories.skip(3).toList();
    int share(int c) => (c * 100 / s.totalCents).round();
    Widget line(Color dot, String name, int pct, {bool muted = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body(13, color: muted ? AppColors.muted : AppColors.text))),
            const SizedBox(width: 8),
            Text('$pct%', style: body(13, w: FontWeight.w700)),
          ]),
        );
    return Column(children: [
      for (final c in top) line(Color(categoryColor(c.cat)), c.cat, share(c.cents)),
      if (rest.isNotEmpty)
        line(const Color(0xFF6B7588), 'Outras ${rest.length}',
            share(rest.fold(0, (a, c) => a + c.cents)), muted: true),
    ]);
  }

  Widget _row(Ledger l, String ym, MonthSummary s, CategoryTotal x, bool first) {
    final p = Ledger.pct(x.cents, x.prevCents);
    final share = s.totalCents > 0 ? x.cents * 100 / s.totalCents : 0.0;
    final open = _open == x.cat;
    final color = Color(categoryColor(x.cat));
    final detail = open
        ? (l.monthTx(ym).where((t) => t.isExpense && t.cat == x.cat).toList()
          ..sort((a, b) => b.date.compareTo(a.date)))
        : const <Tx>[];

    final String vtxt;
    final Color vcol;
    if (p == null) {
      vtxt = 'novo';
      vcol = AppColors.muted;
    } else if (p == 0) {
      vtxt = 'sem variação';
      vcol = AppColors.muted;
    } else if (p > 0) {
      vtxt = '+$p%';
      vcol = AppColors.out;
    } else {
      vtxt = '−${p.abs()}%';
      vcol = AppColors.inn;
    }

    return Container(
      padding: EdgeInsets.only(top: first ? 0 : 14, bottom: 12),
      decoration: BoxDecoration(
          border: first ? null : const Border(top: BorderSide(color: AppColors.surface2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        InkWell(
          key: Key('cat_${x.cat}'),
          onTap: () => setState(() => _open = open ? null : x.cat),
          child: Row(children: [
            CategoryBadge(x.cat),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.cat, style: body(15, w: FontWeight.w500)),
                const SizedBox(height: 1),
                Text.rich(TextSpan(
                  style: body(12, color: AppColors.muted),
                  children: [
                    TextSpan(text: '${x.count} ${x.count == 1 ? 'compra' : 'compras'} · '),
                    TextSpan(text: vtxt, style: body(12, color: vcol)),
                  ],
                )),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(brl(x.cents), style: body(15, w: FontWeight.w700)),
              Text(share > 0 && share < 1 ? '<1%' : '${share.round()}%',
                  style: body(12, color: AppColors.muted)),
            ]),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 52, top: 10),
          child: Container(
            height: 4,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: (share / 100).clamp(0.0, 1.0).toDouble(),
              child: Container(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(99))),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(left: 52, top: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: BoxDecoration(
                  color: AppColors.surface2, borderRadius: BorderRadius.circular(14)),
              child: TxList(
                  txs: detail,
                  cards: l.cards,
                  dateLabel: (t) => l.dateLabel(t, DateTime.now())),
            ),
          ),
      ]),
    );
  }
}

class DonutPainter extends CustomPainter {
  DonutPainter(this.cats, this.total);
  final List<CategoryTotal> cats;
  final int total;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 22.0;
    final rect = Rect.fromCircle(
        center: size.center(Offset.zero), radius: size.width / 2 - stroke / 2 - 9);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = AppColors.surface2;
    canvas.drawArc(rect, 0, math.pi * 2, false, base);
    if (total <= 0) return;
    var start = -math.pi / 2;
    for (final c in cats) {
      final sweep = c.cents / total * math.pi * 2;
      canvas.drawArc(
          rect, start, sweep, false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = Color(categoryColor(c.cat)));
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(DonutPainter o) => o.cats != cats || o.total != total;
}
