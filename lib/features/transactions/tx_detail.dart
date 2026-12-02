import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';

/// Detalhes de um lançamento, com editar e apagar.
Future<void> showTxDetail(BuildContext context, int txId) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _TxDetail(txId: txId),
    );

class _TxDetail extends ConsumerWidget {
  const _TxDetail({required this.txId});
  final int txId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(ledgerProvider).value;
    final tx = l?.tx.where((t) => t.id == txId).firstOrNull;
    if (l == null || tx == null) return const SizedBox(height: 120);

    final purchase = l.purchaseOf(tx);
    final card = l.cards.where((c) => c.id == tx.pay).firstOrNull;
    final income = tx.type == TxType.income;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 12, height: 12,
                decoration: BoxDecoration(color: Color(categoryColor(tx.cat)), shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(tx.desc, style: display(20), maxLines: 2, overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: 8),
          Text('${income ? '+' : '−'} ${brl(tx.amountCents)}',
              key: const Key('txAmount'),
              style: display(34, color: income ? AppColors.inn : AppColors.text)),
          const SizedBox(height: 12),
          _line('Categoria', tx.cat),
          _line(income ? 'Recebido em' : 'Pago com',
              card != null ? '${card.name} (crédito)' : paymentLabel(tx, l.cards)),
          if (card != null && tx.isExpense && !card.isIncomplete) ...[
            _line(tx.isInstallment ? 'Compra em' : 'Data',
                dayLabel(purchase.complete ? purchase.date : tx.date)),
            _line('Fatura vence em', dayLabel(l.effectiveDate(tx))),
          ] else
            _line('Data', dayLabel(tx.date)),
          if (l.accounts.isNotEmpty && (tx.type == TxType.income || tx.pay == payAccount))
            _line('Conta', l.accountName(tx.accountId)),
          if (tx.recurrenceId != null) _line('Repete', 'Todo mês'),
          if (tx.isInstallment)
            _line('Parcela', '${tx.installmentNo} de ${tx.installmentTotal}'
                '${purchase.complete ? ' · compra de ${brl(purchase.totalCents)}' : ''}'),
          if (!purchase.complete)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  'Alguma parcela desta compra foi apagada, então ela não pode mais ser editada. Você ainda pode apagar o resto.',
                  key: const Key('txNoEdit'),
                  style: body(12, color: AppColors.muted)),
            ),
          const SizedBox(height: 20),
          Row(children: [
            if (purchase.complete)
              Expanded(
                child: FilledButton(
                  key: const Key('txEdit'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.accentInk,
                      padding: const EdgeInsets.all(14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  onPressed: () {
                    final router = GoRouter.of(context);
                    Navigator.pop(context);
                    router.go('/add', extra: purchase);
                  },
                  child: Text(tx.isInstallment ? 'Editar compra' : 'Editar',
                      style: body(15, w: FontWeight.w700, color: AppColors.accentInk)),
                ),
              ),
            if (purchase.complete) const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                key: const Key('txDelete'),
                style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.out),
                    padding: const EdgeInsets.all(14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: () => _delete(context, ref, tx, purchase),
                child: Text('Apagar', style: body(15, w: FontWeight.w700, color: AppColors.out)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _line(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 96, child: Text(k, style: body(13, color: AppColors.muted))),
          Expanded(child: Text(v, style: body(14, w: FontWeight.w500))),
        ]),
      );

  Future<void> _delete(BuildContext context, WidgetRef ref, Tx tx, PurchaseRef purchase) async {
    final repo = ref.read(repositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);

    // null = cancelar; 'one' = só esta; 'all' = a compra inteira
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(tx.isInstallment ? 'Apagar compra parcelada?' : 'Apagar este lançamento?',
            style: display(18)),
        content: Text(
          tx.isInstallment
              ? 'Esta é a parcela ${tx.installmentNo} de ${tx.installmentTotal}. '
                  'Você pode apagar só ela ou a compra inteira (${purchase.ids.length} parcelas, ${brl(purchase.totalCents)}).'
              : '${tx.desc}, ${brl(tx.amountCents)}. Não dá para desfazer.',
          style: body(14, color: AppColors.muted),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('Cancelar', style: body(14, color: AppColors.muted))),
          if (tx.isInstallment)
            TextButton(
                key: const Key('delOne'),
                onPressed: () => Navigator.pop(ctx, 'one'),
                child: Text('Só esta parcela', style: body(14, color: AppColors.out))),
          TextButton(
              key: const Key('delAll'),
              onPressed: () => Navigator.pop(ctx, 'all'),
              child: Text(tx.isInstallment ? 'Compra inteira' : 'Apagar',
                  style: body(14, w: FontWeight.w700, color: AppColors.out))),
        ],
      ),
    );
    if (choice == null) return;
    if (choice == 'one') {
      await repo.deleteTxById(tx.id);
    } else {
      await repo.deletePurchase(purchase);
    }
    nav.pop();
    messenger.showSnackBar(SnackBar(
        content: Text(choice == 'one' ? 'Parcela apagada' : 'Lançamento apagado')));
  }
}
