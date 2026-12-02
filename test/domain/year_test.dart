import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Tx out(int id, String date, int cents, String cat, {String pay = 'acc'}) =>
    Tx(id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'x', cat: cat, pay: pay);
Tx inc(int id, String date, int cents) =>
    Tx(id: id, date: date, type: TxType.income, amountCents: cents, desc: 'x', cat: 'Salário', pay: 'acc');

Ledger ledger(List<Tx> tx, {List<CardAccount> cards = const []}) =>
    Ledger(tx: tx, cards: cards, openBalanceCents: 0, trackedFrom: '2026-01-01');

void main() {
  test('12 meses com entradas e saídas, zerados onde não há nada', () {
    final l = ledger([
      out(1, '2026-01-10', 10000, 'Casa'),
      out(2, '2026-01-20', 5000, 'Lazer'),
      inc(3, '2026-01-05', 300000),
      out(4, '2026-03-02', 7000, 'Casa'),
      out(5, '2025-12-31', 99999, 'Casa'), // outro ano
    ]);
    final y = l.yearMonths(2026);
    expect(y.length, 12);
    expect((y[0].ym, y[0].expenseCents, y[0].incomeCents), ('2026-01', 15000, 300000));
    expect((y[1].expenseCents, y[1].incomeCents, y[1].isEmpty), (0, 0, true));
    expect(y[2].expenseCents, 7000);
    expect(y[11].isEmpty, isTrue);
  });

  test('crédito conta no mês da fatura, também no ano', () {
    const card = CardAccount(id: 'c', name: 'Cartão', closingDay: 10, dueDay: 17);
    // 20/12/2026 (depois do fechamento) → vence 17/01/2027
    final l = ledger([out(1, '2026-12-20', 20000, 'Casa', pay: 'c')], cards: const [card]);
    expect(l.yearMonths(2026)[11].expenseCents, 0);
    expect(l.yearMonths(2027)[0].expenseCents, 20000);
    expect(l.yearCategories(2026), isEmpty);
    expect(l.yearCategories(2027).single.cents, 20000);
  });

  test('categorias do ano somadas e ordenadas', () {
    final l = ledger([
      out(1, '2026-01-10', 10000, 'Casa'),
      out(2, '2026-06-10', 15000, 'Casa'),
      out(3, '2026-02-10', 30000, 'Lazer'),
      out(4, '2026-02-10', 1000, 'Saúde'),
      inc(5, '2026-02-10', 500000),
    ]);
    final c = l.yearCategories(2026);
    expect(c.map((x) => (x.cat, x.cents, x.count)).toList(),
        [('Lazer', 30000, 1), ('Casa', 25000, 2), ('Saúde', 1000, 1)]);
  });
}
