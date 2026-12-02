import 'package:flutter/material.dart';

import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../dates.dart';
import 'category_icon.dart';
import '../money.dart';
import '../../features/transactions/tx_detail.dart';
import '../theme.dart';

class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.title, this.trailing});
  final Widget child;
  final String? title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Flexible(child: Text(title!, style: display(15), overflow: TextOverflow.ellipsis)),
                if (trailing != null) trailing!,
              ]),
            ),
          child,
        ]),
      );
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key});
  final int color;
  @override
  Widget build(BuildContext context) => Container(
      width: 10, height: 10,
      decoration: BoxDecoration(color: Color(color), shape: BoxShape.circle));
}

class TxRowView extends StatelessWidget {
  const TxRowView(
      {super.key, required this.tx, required this.cards, this.first = false, this.dateText});
  final Tx tx;
  final List<CardAccount> cards;
  final bool first;

  /// Texto da data à direita; sem ele, mostra a data do lançamento.
  final String? dateText;

  @override
  Widget build(BuildContext context) {
    final income = tx.type == TxType.income;
    return InkWell(
      key: Key('tx_${tx.id}'),
      onTap: () => showTxDetail(context, tx.id),
      child: Container(
        padding: EdgeInsets.fromLTRB(0, first ? 0 : 12, 0, 12),
        decoration: BoxDecoration(
            border: first ? null : const Border(top: BorderSide(color: AppColors.surface2))),
        child: Row(children: [
          CategoryBadge(tx.cat),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tx.desc, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: body(15, w: FontWeight.w500)),
              const SizedBox(height: 1),
              Text(
                  '${tx.cat}${tx.isInstallment ? ' · ${tx.installmentNo}/${tx.installmentTotal}' : ''} · ${paymentLabel(tx, cards)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: body(12, color: AppColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${income ? '+' : '−'} ${brl(tx.amountCents)}',
                style: body(15, w: FontWeight.w700,
                    color: income ? AppColors.inn : AppColors.text)),
            const SizedBox(height: 1),
            Text(dateText ?? friendlyDate(tx.date, DateTime.now()),
                style: body(12, color: AppColors.muted)),
          ]),
        ]),
      ),
    );
  }
}

/// Lista de transações com a primeira sem divisória.
class TxList extends StatelessWidget {
  const TxList(
      {super.key, required this.txs, required this.cards, this.empty, this.dateLabel});
  final List<Tx> txs;
  final List<CardAccount> cards;
  final String? empty;

  /// Texto da data de cada linha (por exemplo, o vencimento da parcela).
  final String Function(Tx)? dateLabel;

  @override
  Widget build(BuildContext context) {
    if (txs.isEmpty) {
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(empty ?? 'Nada por aqui.', style: body(13, color: AppColors.muted)));
    }
    return Column(children: [
      for (var i = 0; i < txs.length; i++)
        TxRowView(
            tx: txs[i], cards: cards, first: i == 0, dateText: dateLabel?.call(txs[i])),
    ]);
  }
}

class MonthNav extends StatelessWidget {
  const MonthNav({super.key, required this.ym, required this.onChange});
  final String ym;
  final ValueChanged<String> onChange;

  @override
  Widget build(BuildContext context) {
    final label = monthLabel(ym).split(' de ').first;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _arrow(Icons.chevron_left, 'Mês anterior', () => onChange(addMonths(ym, -1))),
      SizedBox(
          width: 112,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('${label[0].toUpperCase()}${label.substring(1)} ${ym.substring(0, 4)}',
                maxLines: 1, style: body(14, w: FontWeight.w500)),
          )),
      _arrow(Icons.chevron_right, 'Próximo mês', () => onChange(addMonths(ym, 1))),
    ]);
  }

  Widget _arrow(IconData i, String label, VoidCallback f) => Semantics(
        button: true,
        label: label,
        child: InkResponse(
          onTap: f,
          radius: 20,
          child: SizedBox(width: 32, height: 40, child: Icon(i, color: AppColors.muted)),
        ),
      );
}

String signedPct(int? p, {String none = 'novo'}) =>
    p == null ? none : '${p >= 0 ? '+' : ''}$p%';

extension LedgerX on Ledger {
  /// Últimos lançamentos já ocorridos (as parcelas seguintes à primeira ficam de fora).
  List<Tx> recent(int n, DateTime now) {
    final today = ymd(now);
    // Só o que foi lançado de fato: uma compra parcelada entra uma vez (a 1ª
    // parcela, com a data da compra), e não uma linha por mês.
    final l = tx.where((t) => t.installmentNo <= 1 && t.date.compareTo(today) <= 0).toList()..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : b.id.compareTo(a.id);
      });
    return l.take(n).toList();
  }
}

/// Símbolo da marca: um caminho com dois pontos (o mesmo do ícone do app).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 24});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
      child: CustomPaint(size: Size.square(size), painter: _BrandMarkPainter()));
}

class _BrandMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    Offset o(double x, double y) => Offset(x * k, y * k);
    final path = Path()
      ..moveTo(4 * k, 20 * k)
      ..cubicTo(10 * k, 20 * k, 6 * k, 13 * k, 12 * k, 13 * k)
      ..cubicTo(18 * k, 13 * k, 14 * k, 6 * k, 20 * k, 6 * k);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * k
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = AppColors.accent);
    final dot = Paint()..color = AppColors.accent;
    canvas.drawCircle(o(4, 20), 1.7 * k, dot);
    canvas.drawCircle(o(20, 6), 1.7 * k, dot);
  }

  @override
  bool shouldRepaint(_BrandMarkPainter o) => false;
}


/// Texto curto da situação de uma fatura: "Vence em 3 dias", "Venceu há 2 dias"...
String invoiceStatusText(InvoiceInfo i) {
  String dias(int n) => n == 1 ? '1 dia' : '$n dias';
  final due = i.cycle.due;
  final dueTxt = due != null ? dayMonthShort(due) : '';
  switch (i.status) {
    case InvoiceStatus.open:
      return 'Aberta · fecha ${dayMonthShort(i.cycle.closing ?? i.cycle.end)}';
    case InvoiceStatus.empty:
      return 'Sem compras';
    case InvoiceStatus.paid:
      return 'Paga · venceu $dueTxt';
    case InvoiceStatus.overdue:
      return 'Venceu há ${dias(-(i.daysToDue ?? 0))} · $dueTxt';
    case InvoiceStatus.dueToday:
      return 'Vence hoje · $dueTxt';
    case InvoiceStatus.dueSoon:
    case InvoiceStatus.closed:
      return due == null
          ? 'Fechada'
          : 'Vence em ${dias(i.daysToDue ?? 0)} · $dueTxt';
  }
}

/// Cor da situação: vermelho = venceu, âmbar = vencendo, verde = paga.
Color invoiceStatusColor(InvoiceInfo i) => switch (i.status) {
      InvoiceStatus.overdue => AppColors.out,
      InvoiceStatus.dueToday || InvoiceStatus.dueSoon => AppColors.accent,
      InvoiceStatus.paid => AppColors.inn,
      _ => AppColors.muted,
    };


/// Barra do orçamento de uma categoria: verde, amarela a partir de 80%, vermelha ao passar.
Color budgetColor(BudgetStatus b) =>
    b.over ? AppColors.out : (b.warn ? AppColors.accent : AppColors.inn);

String budgetText(BudgetStatus b) => b.over
    ? 'Passou ${brl(-b.remaining)}'
    : b.remaining == 0
        ? 'Orçamento todo usado'
        : 'Restam ${brl(b.remaining)}';

class BudgetBar extends StatelessWidget {
  const BudgetBar(this.status, {super.key});
  final BudgetStatus status;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(
          value: status.fraction.clamp(0.0, 1.0),
          minHeight: 6,
          backgroundColor: AppColors.surface2,
          valueColor: AlwaysStoppedAnimation(budgetColor(status)),
        ),
      );
}
