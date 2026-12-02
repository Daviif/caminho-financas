import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/category_icon.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';

const _initials = ['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
const _names = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'
];

/// O ano inteiro: entradas e saídas mês a mês, médias e categorias.
class YearScreen extends ConsumerStatefulWidget {
  const YearScreen({super.key});
  @override
  ConsumerState<YearScreen> createState() => _YearScreenState();
}

class _YearScreenState extends ConsumerState<YearScreen> {
  int _year = DateTime.now().year;
  int? _sel; // mês escolhido (1–12)

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(ledgerProvider).value;
    if (l == null) return const Center(child: CircularProgressIndicator());
    final now = DateTime.now();
    final months = l.yearMonths(_year);
    final cats = l.yearCategories(_year);
    final totalOut = months.fold(0, (s, m) => s + m.expenseCents);
    final totalIn = months.fold(0, (s, m) => s + m.incomeCents);
    // média pelos meses que já passaram (ano atual: até o mês de hoje)
    final elapsed = _year < now.year ? 12 : (_year == now.year ? now.month : 0);
    final avg = elapsed == 0 ? 0 : (totalOut / elapsed).round();
    final worst = months.where((m) => m.expenseCents > 0).fold<MonthTotals?>(
        null, (a, m) => a == null || m.expenseCents > a.expenseCents ? m : a);
    final peak = months.fold(0, (p, m) => [p, m.expenseCents, m.incomeCents].reduce((a, b) => a > b ? a : b));
    final sel = _sel == null ? null : months[_sel! - 1];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Row(children: [
          IconButton(
            key: const Key('yearBack'),
            tooltip: 'Voltar',
            onPressed: () => context.go('/spending'),
            icon: const Icon(Icons.arrow_back, color: AppColors.muted),
          ),
          Text('O ano', style: display(21)),
          const Spacer(),
          IconButton(
            key: const Key('yearPrev'),
            tooltip: 'Ano anterior',
            onPressed: () => setState(() {
              _year--;
              _sel = null;
            }),
            icon: const Icon(Icons.chevron_left, color: AppColors.muted),
          ),
          Text('$_year', key: const Key('yearLabel'), style: body(15, w: FontWeight.w500)),
          IconButton(
            key: const Key('yearNext'),
            tooltip: 'Próximo ano',
            onPressed: () => setState(() {
              _year++;
              _sel = null;
            }),
            icon: const Icon(Icons.chevron_right, color: AppColors.muted),
          ),
        ]),
        const SizedBox(height: 8),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: _stat('Gastos no ano', brl(totalOut), AppColors.out, const Key('yearOut'))),
              Expanded(child: _stat('Entradas no ano', brl(totalIn), AppColors.inn, const Key('yearIn'))),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                  child: _stat('Saldo do ano', brl(totalIn - totalOut),
                      totalIn - totalOut < 0 ? AppColors.out : AppColors.text, const Key('yearNet'))),
              Expanded(child: _stat('Média de gastos por mês', brl(avg), AppColors.text, const Key('yearAvg'))),
            ]),
            if (worst != null) ...[
              const SizedBox(height: 14),
              Text('Mês que mais gastou: ${_names[int.parse(worst.ym.substring(5)) - 1]} (${brl(worst.expenseCents)})',
                  key: const Key('yearWorst'), style: body(12, color: AppColors.muted)),
            ],
          ]),
        ),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Mês a mês', style: display(17)),
          Row(children: [
            _legendDot(AppColors.inn, 'entradas'),
            const SizedBox(width: 12),
            _legendDot(AppColors.out, 'gastos'),
          ]),
        ]),
        const SizedBox(height: 10),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
              height: 150,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var m = 1; m <= 12; m++) Expanded(child: _bar(months[m - 1], m, peak)),
              ]),
            ),
            if (sel != null) ...[
              const SizedBox(height: 14),
              Container(
                key: const Key('yearSel'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_names[_sel! - 1][0].toUpperCase() + _names[_sel! - 1].substring(1),
                      style: body(14, w: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('Gastos ${brl(sel.expenseCents)} · Entradas ${brl(sel.incomeCents)}',
                      key: const Key('yearSelText'), style: body(13, color: AppColors.muted)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const Key('yearOpenMonth'),
                      onPressed: () {
                        ref.read(monthProvider.notifier).set(sel.ym);
                        context.go('/spending');
                      },
                      child: Text('Ver este mês em Gastos',
                          style: body(13, w: FontWeight.w700, color: AppColors.accent)),
                    ),
                  ),
                ]),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 28),
        Text('Gastos por categoria no ano', style: display(17)),
        const SizedBox(height: 10),
        AppCard(
          child: cats.isEmpty
              ? Text('Nenhum gasto em $_year.', key: const Key('yearEmpty'),
                  style: body(13, color: AppColors.muted))
              : Column(children: [
                  for (var i = 0; i < cats.length && i < 10; i++) _catRow(cats[i], totalOut, i == 0),
                ]),
        ),
      ],
    );
  }

  Widget _stat(String label, String value, Color c, Key k) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: body(12, color: AppColors.muted)),
        const SizedBox(height: 2),
        Text(value, key: k, style: display(19, color: c)),
      ]);

  Widget _legendDot(Color c, String t) => Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(t, style: body(12, color: AppColors.muted)),
      ]);

  Widget _bar(MonthTotals m, int month, int peak) {
    const maxH = 112.0;
    double h(int c) => peak == 0 ? 0 : (c / peak * maxH).clamp(c > 0 ? 3.0 : 0.0, maxH);
    final on = _sel == month;
    return InkWell(
      key: Key('yearMonth_$month'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() => _sel = on ? null : month),
      child: Container(
        decoration: BoxDecoration(
            color: on ? AppColors.surface2 : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
                width: 6,
                height: h(m.incomeCents),
                decoration: BoxDecoration(color: AppColors.inn, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 2),
            Container(
                width: 6,
                height: h(m.expenseCents),
                decoration: BoxDecoration(color: AppColors.out, borderRadius: BorderRadius.circular(3))),
          ]),
          const SizedBox(height: 6),
          Text(_initials[month - 1],
              style: body(11, w: on ? FontWeight.w700 : FontWeight.w400,
                  color: on ? AppColors.text : AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _catRow(CategoryTotal c, int total, bool first) {
    final share = total > 0 ? c.cents / total : 0.0;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CategoryBadge(c.cat),
          const SizedBox(width: 12),
          Expanded(child: Text(c.cat, style: body(14, w: FontWeight.w500))),
          Text(brl(c.cents), key: Key('yearCat_${c.cat}'), style: body(14, w: FontWeight.w700)),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 52, top: 8),
          child: Container(
            height: 4,
            decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(99)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: share.clamp(0.0, 1.0).toDouble(),
              child: Container(
                  decoration: BoxDecoration(
                      color: Color(categoryColor(c.cat)), borderRadius: BorderRadius.circular(99))),
            ),
          ),
        ),
      ]),
    );
  }
}
