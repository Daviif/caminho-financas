import 'package:caminho_financas/core/money.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Tx t(int id, String date, int cents, {int no = 1, int total = 1, String? group, String pay = 'k1'}) =>
    Tx(id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'Notebook',
        cat: 'Compras online', pay: pay, installmentNo: no, installmentTotal: total, groupId: group);

void main() {
  Ledger ledger(List<Tx> tx) => Ledger(openBalanceCents: 0, cards: const [], tx: tx);

  test('lançamento simples é uma compra de uma linha', () {
    final p = ledger([t(1, '2026-03-05', 5000)]).purchaseOf(t(1, '2026-03-05', 5000));
    expect(p.ids, [1]);
    expect(p.totalCents, 5000);
    expect(p.installments, 1);
    expect(p.complete, isTrue);
    expect(p.groupId, isNull);
  });

  test('parcela leva todas as parcelas do grupo, com total e data da 1ª', () {
    final all = [
      t(3, '2026-05-05', 20000, no: 3, total: 3, group: 'g'),
      t(1, '2026-03-05', 20001, no: 1, total: 3, group: 'g'),
      t(2, '2026-04-05', 20000, no: 2, total: 3, group: 'g'),
      t(9, '2026-03-06', 999), // outra compra
    ];
    final l = ledger(all);
    final p = l.purchaseOf(all[2]); // pedindo pela parcela 2
    expect(p.ids, [1, 2, 3]);
    expect(p.totalCents, 60001);
    expect(p.installments, 3);
    expect(p.date, '2026-03-05');
    expect(p.complete, isTrue);
  });

  test('parcela apagada deixa a compra incompleta (não editável como um todo)', () {
    final all = [
      t(1, '2026-03-05', 20000, no: 1, total: 3, group: 'g'),
      t(3, '2026-05-05', 20000, no: 3, total: 3, group: 'g'),
    ];
    final p = ledger(all).purchaseOf(all.first);
    expect(p.complete, isFalse);
    expect(p.ids, [1, 3]);
  });

  test('typedFromCents é o inverso de centsFromTyped', () {
    expect(typedFromCents(0), '0');
    expect(typedFromCents(1200), '12');
    expect(typedFromCents(1250), '12,5');
    expect(typedFromCents(1205), '12,05');
    expect(typedFromCents(5), '0,05');
    for (final c in [1, 9, 10, 99, 100, 101, 1250, 123456, 99999999]) {
      expect(centsFromTyped(typedFromCents(c)), c, reason: '$c');
    }
  });
}
