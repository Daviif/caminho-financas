import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import 'card_form.dart';
import 'pay_invoice_sheet.dart';

Future<void> showCardDetail(BuildContext context, String cardId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .88,
        maxChildSize: .95,
        builder: (ctx, scroll) => _CardDetail(cardId: cardId, controller: scroll),
      ),
    );

class _CardDetail extends ConsumerStatefulWidget {
  const _CardDetail({required this.cardId, required this.controller});
  final String cardId;
  final ScrollController controller;

  @override
  ConsumerState<_CardDetail> createState() => _CardDetailState();
}

class _CardDetailState extends ConsumerState<_CardDetail> {
  /// Fatura escolhida (posição em relação à aberta: -1 = a última fechada...).
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(ledgerProvider).value;
    final card = l?.cards.where((c) => c.id == widget.cardId).firstOrNull;
    if (l == null || card == null) return const SizedBox.shrink();
    final now = DateTime.now();

    final infos = l.cardInvoices(card, now);
    // Por padrão mostra a que precisa ser paga primeiro; senão, a aberta.
    final firstPending = infos.where((i) => i.isPending).firstOrNull;
    final selOffset = infos.any((i) => i.offset == _sel) ? _sel! : (firstPending?.offset ?? 0);
    final sel = infos.firstWhere((i) => i.offset == selOffset);
    final hasClosedRow = infos.any((i) => i.offset < 0);

    final purchases = l.invoiceTx(card, sel.cycle)
      ..sort((a, b) {
        final k = l.purchaseDate(b).compareTo(l.purchaseDate(a));
        return k != 0 ? k : b.id.compareTo(a.id);
      });
    final payments = l.paymentsOf(card, sel.cycle);
    final committed = l.committedInstallments(card, now);

    return ListView(
      controller: widget.controller,
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Row(children: [
          Container(
              width: 28, height: 19,
              decoration: BoxDecoration(color: Color(card.color), borderRadius: BorderRadius.circular(5))),
          const SizedBox(width: 10),
          Expanded(child: Text(card.name, style: display(22), overflow: TextOverflow.ellipsis)),
          TextButton(
            key: const Key('cardEdit'),
            onPressed: () => showCardForm(context, card: card),
            child: Text('Editar', style: body(14, w: FontWeight.w700, color: AppColors.accent)),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          card.isIncomplete
              ? 'Falta informar o fechamento e o vencimento.'
              : 'Fecha dia ${card.closingDay} · Vence dia ${card.dueDay}',
          style: body(13, color: AppColors.muted),
        ),
        if (card.limitCents != null) _limitBar(l, card, now),
        const SizedBox(height: 20),
        Text('Faturas', style: display(16)),
        const SizedBox(height: 4),
        for (final i in infos) _invoiceRow(l, i, i.offset == selOffset, hasClosedRow),
        if (committed > 0) ...[
          const SizedBox(height: 12),
          Text('Em parcelas das faturas seguintes: ${brl(committed)}',
              key: const Key('committed'), style: body(13, color: AppColors.muted)),
        ],
        const SizedBox(height: 22),
        if (sel.partial) ...[_selectedHeader(sel), const SizedBox(height: 10)],
        if (sel.isPending) ...[
          FilledButton(
            key: const Key('payInvoiceBtn'),
            onPressed: () {
              // fixa a fatura escolhida: depois de paga ela continua na tela,
              // com o pagamento e o "Desfazer"
              setState(() => _sel = sel.offset);
              showPayInvoiceSheet(context, sel);
            },
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentInk,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
            child: Text(sel.partial ? 'Pagar o restante · ${brl(sel.remaining)}' : 'Pagar fatura · ${brl(sel.remaining)}',
                style: body(15, w: FontWeight.w700, color: AppColors.accentInk)),
          ),
        ],
        if (payments.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Pagamentos', style: body(12, color: AppColors.muted)),
          for (final p in payments) _paymentRow(p),
        ],
        const SizedBox(height: 18),
        Text(
          sel.cycle.due != null
              ? 'Compras da fatura que vence em ${dayMonthShort(sel.cycle.due!)}'
              : 'Compras desta fatura',
          key: const Key('invoiceTitle'),
          style: display(16),
        ),
        const SizedBox(height: 8),
        TxList(
          txs: purchases,
          cards: l.cards,
          empty: 'Nenhuma compra nesta fatura.',
          dateLabel: (t) => l.dateLabel(t, now),
        ),
      ],
    );
  }

  /// Barra do limite: quanto já está comprometido e quanto sobra.
  Widget _limitBar(Ledger l, CardAccount card, DateTime now) {
    final limit = card.limitCents!;
    final used = l.cardUsed(card, now);
    final avail = limit - used;
    final frac = (used / limit).clamp(0.0, 1.0);
    final over = avail < 0;
    final color = over ? AppColors.out : (frac >= .8 ? AppColors.accent : AppColors.inn);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(over ? 'Acima do limite' : 'Disponível',
              style: body(12, color: AppColors.muted)),
          Text('Limite ${brl(limit)}', style: body(12, color: AppColors.muted)),
        ]),
        const SizedBox(height: 2),
        Text(brl(over ? -avail : avail),
            key: const Key('limitAvail'),
            style: display(22, color: over ? AppColors.out : AppColors.text)),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
              key: const Key('limitBar'),
              value: frac,
              minHeight: 8,
              backgroundColor: AppColors.surface2,
              valueColor: AlwaysStoppedAnimation(color)),
        ),
        const SizedBox(height: 6),
        Text('Comprometido ${brl(used)}: faturas a pagar, a aberta e parcelas futuras.',
            key: const Key('limitUsed'), style: body(12, color: AppColors.muted)),
      ]),
    );
  }

  /// Só mostra algo quando a fatura foi paga em parte: o resto já está na linha dela.
  Widget _selectedHeader(InvoiceInfo i) => i.partial
      ? Text('Pago ${brl(i.paid)} · falta ${brl(i.remaining)}',
          key: const Key('selPartial'),
          style: body(13, w: FontWeight.w500, color: AppColors.muted))
      : const SizedBox.shrink();

  Widget _paymentRow(InvoicePayment p) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Icon(p.source == payCash ? Icons.payments_outlined : Icons.account_balance_outlined,
              size: 16, color: AppColors.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                '${brl(p.amountCents)} · ${friendlyDate(p.paidDate, DateTime.now())} · ${p.source == payCash ? 'dinheiro' : 'débito'}',
                style: body(13)),
          ),
          TextButton(
            key: Key('undoPay_${p.id}'),
            onPressed: () => ref.read(repositoryProvider).deleteInvoicePayment(p.id),
            child: Text('Desfazer', style: body(12, color: AppColors.out)),
          ),
        ]),
      );

  Widget _invoiceRow(Ledger l, InvoiceInfo i, bool selected, bool hasClosedRow) {
    final o = i.offset;
    final title = o < 0
        ? (i.status == InvoiceStatus.paid ? 'Fatura paga' : 'Fatura fechada')
        : o == 0
            ? (hasClosedRow ? 'Fatura aberta' : 'Fatura atual')
            : o == 1
                ? 'Próxima fatura'
                : 'Seguinte';
    final shown = i.isPending ? i.remaining : i.total;
    final c = invoiceStatusColor(i);
    return InkWell(
      key: Key('inv_$o'),
      borderRadius: BorderRadius.circular(14),
      onTap: () => setState(() => _sel = o),
      child: Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.surface2 : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? AppColors.accent : Colors.transparent),
        ),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: body(15, w: FontWeight.w500)),
              Text(
                  i.cycle.due == null
                      ? 'Até ${dayMonthShort(i.cycle.end)}'
                      : '${invoiceStatusText(i)}${i.partial ? ' · parcial' : ''}',
                  key: Key('invStatus_$o'),
                  style: body(12, color: c)),
            ]),
          ),
          if (i.status == InvoiceStatus.paid)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.check_circle, size: 18, color: AppColors.inn),
            ),
          Text(brl(shown), key: Key('invoice_$o'), style: display(18)),
        ]),
      ),
    );
  }
}
