import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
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
        initialChildSize: .8,
        maxChildSize: .95,
        builder: (ctx, scroll) => _CardDetail(cardId: cardId, controller: scroll),
      ),
    );

class _CardDetail extends ConsumerWidget {
  const _CardDetail({required this.cardId, required this.controller});
  final String cardId;
  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(ledgerProvider).value;
    final card = l?.cards.where((c) => c.id == cardId).firstOrNull;
    if (l == null || card == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final cycle = Ledger.cycleOf(card, now);
    final purchases = l.invoiceTx(card, cycle);
    final committed = l.committedInstallments(card, now);

    return ListView(
      controller: controller,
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
        const SizedBox(height: 8),
        for (var k = 0; k < 3; k++) _invoiceRow(l, card, now, k),
        if (committed > 0) ...[
          const SizedBox(height: 12),
          Text('Ainda a pagar em parcelas futuras: ${brl(committed)}',
              key: const Key('committed'), style: body(13, color: AppColors.muted)),
        ],
        const SizedBox(height: 24),
        Text('Compras da fatura atual', style: display(16)),
        const SizedBox(height: 8),
        TxList(txs: purchases, cards: l.cards, empty: 'Nenhuma compra nesta fatura.'),
      ],
    );
  }

  Widget _invoiceRow(Ledger l, card, DateTime now, int k) {
    final cy = Ledger.cycleOf(card, now, offset: k);
    final title = k == 0 ? 'Fatura atual' : k == 1 ? 'Próxima fatura' : 'Seguinte';
    final sub = cy.due != null
        ? 'Fecha ${dayMonthShort(cy.closing ?? cy.end)} · vence ${dayMonthShort(cy.due!)}'
        : 'Até ${dayMonthShort(cy.end)}';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
          border: k == 0 ? null : const Border(top: BorderSide(color: AppColors.line))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: body(15, w: FontWeight.w500)),
            Text(sub, style: body(12, color: AppColors.muted)),
          ]),
        ),
        Text(brl(l.invoiceOf(card, cy)), key: Key('invoice_$k'), style: display(18)),
      ]),
    );
  }
}
