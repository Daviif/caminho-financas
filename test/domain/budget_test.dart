import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Tx out(int id, String date, int cents, String cat, {String pay = 'acc'}) =>
    Tx(id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'x', cat: cat, pay: pay);

Ledger ledger(List<Tx> tx, Map<String, int> budgets, {List<CardAccount> cards = const []}) =>
    Ledger(tx: tx, cards: cards, openBalanceCents: 0, budgets: budgets, trackedFrom: '2026-01-01');

void main() {
  test('gasto da categoria no mês contra o orçamento', () {
    final l = ledger([
      out(1, '2026-03-02', 30000, 'Alimentação'),
      out(2, '2026-03-20', 25000, 'Alimentação'),
      out(3, '2026-02-10', 99999, 'Alimentação'), // outro mês não conta
      out(4, '2026-03-05', 8000, 'Lazer'),
    ], {'Alimentação': 100000, 'Lazer': 5000});
    final s = {for (final b in l.budgetStatuses('2026-03')) b.cat: b};
    expect(s['Alimentação']!.spentCents, 55000);
    expect(s['Alimentação']!.remaining, 45000);
    expect(s['Alimentação']!.over, isFalse);
    expect(s['Lazer']!.over, isTrue);
    expect(s['Lazer']!.remaining, -3000);
  });

  test('categoria sem gasto no mês aparece com zero', () {
    final l = ledger(const [], {'Saúde': 20000});
    final b = l.budgetStatuses('2026-03').single;
    expect((b.spentCents, b.remaining, b.over, b.warn), (0, 20000, false, false));
  });

  test('avisa a partir de 80% e só estoura acima de 100%', () {
    BudgetStatus st(int spent) => BudgetStatus(cat: 'x', limitCents: 10000, spentCents: spent);
    expect((st(7999).warn, st(7999).over), (false, false));
    expect((st(8000).warn, st(8000).over), (true, false));
    expect((st(10000).warn, st(10000).over), (true, false)); // exatamente no limite ainda não passou
    expect((st(10001).warn, st(10001).over), (true, true));
  });

  test('ordena do mais usado para o menos usado', () {
    final l = ledger([
      out(1, '2026-03-02', 9000, 'Lazer'),
      out(2, '2026-03-02', 1000, 'Casa'),
      out(3, '2026-03-02', 5000, 'Saúde'),
    ], {'Lazer': 10000, 'Casa': 10000, 'Saúde': 10000});
    expect(l.budgetStatuses('2026-03').map((b) => b.cat).toList(), ['Lazer', 'Saúde', 'Casa']);
  });

  test('compra no crédito conta no mês da fatura (competência), como em Gastos', () {
    const card = CardAccount(id: 'c', name: 'Cartão', closingDay: 10, dueDay: 17);
    // 15/02 depois do fechamento (10) → vence em 17/03
    final l = ledger([out(1, '2026-02-15', 20000, 'Compras online', pay: 'c')],
        {'Compras online': 50000}, cards: const [card]);
    expect(l.budgetStatuses('2026-02').single.spentCents, 0);
    expect(l.budgetStatuses('2026-03').single.spentCents, 20000);
  });

  test('entradas não entram no orçamento de gastos', () {
    final inc = Tx(id: 1, date: '2026-03-02', type: TxType.income, amountCents: 99999, desc: 'x', cat: 'Alimentação', pay: 'acc');
    expect(ledger([inc], {'Alimentação': 1000}).budgetStatuses('2026-03').single.spentCents, 0);
  });
}
