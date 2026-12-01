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

Future<void> showCardDetail(BuildContext context, String cardId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .85,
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
  /// Fatura escolhida: -1 fechada, 0 aberta, 1 próxima, 2 seguinte.
  int? _sel;

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(ledgerProvider).value;
    final card = l?.cards.where((c) => c.id == widget.cardId).firstOrNull;
    if (l == null || card == null) return const SizedBox.shrink();
    final now = DateTime.now();

    // A fatura fechada que ainda não venceu é a que se paga agora: vem primeiro.
    final closed = l.closedInvoice(card, now);
    final offsets = [if (closed != null) -1, 0, 1, 2];
    final sel = offsets.contains(_sel) ? _sel! : offsets.first;
    final selCycle = Ledger.cycleOf(card, now, offset: sel);
    final purchases = l.invoiceTx(card, selCycle)
      ..sort((a, b) {
        final k = l.purchaseDate(b).compareTo(l.purchaseDate(a));
        return k != 0 ? k : b.id.compareTo(a.id);
      });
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
        const SizedBox(height: 20),
        Text('Faturas', style: display(16)),
        const SizedBox(height: 4),
        for (final o in offsets) _invoiceRow(l, card, now, o, o == sel, closed != null),
        if (committed > 0) ...[
          const SizedBox(height: 12),
          Text('Em parcelas das faturas seguintes: ${brl(committed)}',
              key: const Key('committed'), style: body(13, color: AppColors.muted)),
        ],
        const SizedBox(height: 24),
        Text(
          selCycle.due != null
              ? 'Compras da fatura que vence em ${dayMonthShort(selCycle.due!)}'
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

  Widget _invoiceRow(Ledger l, CardAccount card, DateTime now, int o, bool selected, bool hasClosed) {
    final cy = Ledger.cycleOf(card, now, offset: o);
    final title = o == -1
        ? 'Fatura fechada'
        : o == 0
            ? (hasClosed ? 'Fatura aberta' : 'Fatura atual')
            : o == 1
                ? 'Próxima fatura'
                : 'Seguinte';
    final closing = cy.closing ?? cy.end;
    final sub = cy.due != null
        ? '${o == -1 ? 'Fechou' : 'Fecha'} ${dayMonthShort(closing)} · vence ${dayMonthShort(cy.due!)}'
        : 'Até ${dayMonthShort(cy.end)}';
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
              Text(sub, style: body(12, color: AppColors.muted)),
            ]),
          ),
          Text(brl(l.invoiceOf(card, cy)), key: Key('invoice_$o'), style: display(18)),
        ]),
      ),
    );
  }
}
