import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';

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
      data: (l) {
        final s = l.summary(ym);
        final dt = Ledger.pct(s.totalCents, s.prevTotalCents);
        final dtxt = dt == null
            ? 'sem dados do mês anterior'
            : '${signedPct(dt)} vs mês anterior';
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Row(children: [
                const Icon(Icons.timeline, color: AppColors.accent, size: 22),
                const SizedBox(width: 8),
                Text('Gastos', style: display(18)),
              ]),
              MonthNav(
                  ym: ym,
                  onChange: (v) {
                    ref.read(monthProvider.notifier).set(v);
                    setState(() => _open = null);
                  }),
            ]),
            const SizedBox(height: 16),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Gastos de ${monthLabel(ym)}', style: body(12, color: AppColors.muted)),
                Text(brl(s.totalCents), key: const Key('monthTotal'), style: display(36)),
                Text(dtxt, style: body(12, color: AppColors.muted)),
                const SizedBox(height: 8),
                Center(
                  child: Semantics(
                    label: 'Gráfico de gastos por categoria',
                    child: CustomPaint(
                      size: const Size(180, 180),
                      painter: DonutPainter(s.categories, s.totalCents),
                      child: SizedBox(
                        width: 180,
                        height: 180,
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('Total', style: body(11, color: AppColors.muted)),
                          Text(brl(s.totalCents), style: display(15)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            AppCard(
              title: 'Por categoria',
              trailing: Text('${s.categories.length}', style: body(12, color: AppColors.muted)),
              child: s.categories.isEmpty
                  ? Text('Nenhum gasto neste mês.', style: body(13, color: AppColors.muted))
                  : Column(children: [
                      for (var i = 0; i < s.categories.length; i++) _row(l, ym, s, s.categories[i], i == 0),
                    ]),
            ),
          ],
        );
      },
    );
  }

  Widget _row(Ledger l, String ym, MonthSummary s, CategoryTotal x, bool first) {
    final p = Ledger.pct(x.cents, x.prevCents);
    final share = s.totalCents > 0 ? (x.cents / s.totalCents * 100).round() : 0;
    final ptxt = p == null ? 'novo' : '${signedPct(p)} vs mês ant.';
    final open = _open == x.cat;
    final detail = open
        ? (l.monthTx(ym).where((t) => t.isExpense && t.cat == x.cat).toList()
          ..sort((a, b) => b.date.compareTo(a.date)))
        : const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        key: Key('cat_${x.cat}'),
        onTap: () => setState(() => _open = open ? null : x.cat),
        child: Container(
          padding: EdgeInsets.fromLTRB(0, first ? 0 : 10, 0, 10),
          decoration: BoxDecoration(
              border: first ? null : const Border(top: BorderSide(color: AppColors.line))),
          child: Row(children: [
            Dot(categoryColor(x.cat)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.cat, style: body(15, w: FontWeight.w500)),
                const SizedBox(height: 2),
                Text('${x.count} ${x.count == 1 ? 'compra' : 'compras'} · $ptxt',
                    style: body(12, color: AppColors.muted)),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(brl(x.cents), style: body(15, w: FontWeight.w700)),
              Text('$share%', style: body(12, color: AppColors.muted)),
            ]),
          ]),
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.only(left: 22),
          child: TxList(txs: detail.cast(), cards: l.cards),
        ),
    ]);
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
