import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

CardAccount card({int? limit = 100000}) =>
    CardAccount(id: 'nu', name: 'Nubank', closingDay: 10, dueDay: 17, color: 1, limitCents: limit);

Tx buy(int id, String date, int cents, {int no = 1, int total = 1}) => Tx(
    id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'x', cat: 'y', pay: 'nu',
    installmentNo: no, installmentTotal: total, groupId: total > 1 ? 'g' : null);

Ledger ledger(CardAccount c, List<Tx> tx, {List<InvoicePayment> pays = const []}) =>
    Ledger(tx: tx, cards: [c], openBalanceCents: 0, payments: pays, trackedFrom: '2026-01-01');

// 12/03: a fatura 10/02–09/03 já fechou (vence 17/03); a aberta é 10/03–09/04.
final now = DateTime(2026, 3, 12);

void main() {
  final tx = [
    buy(1, '2026-03-05', 3000), // fatura fechada
    buy(2, '2026-03-11', 2000), // fatura aberta
    buy(3, '2026-05-05', 1500, no: 2, total: 3), // parcela de fatura futura
  ];

  test('comprometido = fechada a pagar + aberta + parcelas futuras', () {
    final l = ledger(card(), tx);
    expect(l.cardUsed(card(), now), 6500);
    expect(l.cardAvailable(card(), now), 100000 - 6500);
  });

  test('pagar a fatura fechada libera o limite', () {
    const pay = InvoicePayment(id: 1, cardId: 'nu', dueDate: '2026-03-17', amountCents: 3000, paidDate: '2026-03-12', source: 'acc');
    final l = ledger(card(), tx, pays: const [pay]);
    expect(l.cardUsed(card(), now), 3500);
  });

  test('pagamento parcial libera só o que foi pago', () {
    const pay = InvoicePayment(id: 1, cardId: 'nu', dueDate: '2026-03-17', amountCents: 1000, paidDate: '2026-03-12', source: 'acc');
    expect(ledger(card(), tx, pays: const [pay]).cardUsed(card(), now), 5500);
  });

  test('sem limite informado, disponível é nulo', () {
    final c = card(limit: null);
    expect(ledger(c, tx).cardAvailable(c, now), isNull);
  });

  test('acima do limite fica negativo', () {
    final c = card(limit: 5000);
    expect(ledger(c, tx).cardAvailable(c, now), -1500);
  });

  test('cartão sem compras: tudo disponível', () {
    expect(ledger(card(), const []).cardAvailable(card(), now), 100000);
  });

  test('compras de outro cartão não contam', () {
    final other = Tx(id: 9, date: '2026-03-11', type: TxType.expense, amountCents: 9999, desc: 'x', cat: 'y', pay: 'outro');
    expect(ledger(card(), [other]).cardUsed(card(), now), 0);
  });
}
