import 'package:caminho_financas/core/money.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Tx t(int id, String date, TxType type, int cents, String cat, [String pay = payAccount]) =>
    Tx(id: id, date: date, type: type, amountCents: cents, desc: cat, cat: cat, pay: pay);

void main() {
  group('saldo', () {
    test('inicial + entradas − saídas na conta; cartão não abate', () {
      final l = Ledger(
        openBalanceCents: 100000,
        cards: const [CardAccount(id: 'c1', name: 'Azul', closingDay: 10)],
        tx: [
          t(1, '2026-03-01', TxType.income, 500000, 'Salário'),
          t(2, '2026-03-02', TxType.expense, 20000, 'Casa'),
          t(3, '2026-03-03', TxType.expense, 99999, 'Lazer', 'c1'),
        ],
      );
      expect(l.balance(), 100000 + 500000 - 20000);
    });
  });

  group('fatura', () {
    const card = CardAccount(id: 'c1', name: 'Azul', closingDay: 12);
    final l = Ledger(openBalanceCents: 0, cards: const [card], tx: [
      t(1, '2026-02-11', TxType.expense, 1000, 'Lazer', 'c1'), // véspera do fechamento: fatura anterior
      t(2, '2026-02-12', TxType.expense, 2000, 'Lazer', 'c1'), // dia do fechamento: já é da fatura seguinte
      t(3, '2026-03-05', TxType.expense, 3000, 'Lazer', 'c1'),
      t(4, '2026-03-05', TxType.expense, 9999, 'Lazer'), // conta: ignora
      t(5, '2026-03-05', TxType.income, 7777, 'Extra', 'c1'), // entrada: ignora
    ]);

    test('antes do fechamento: a fatura abriu no fechamento anterior (inclusive)', () {
      expect(Ledger.cycleStart(12, DateTime(2026, 3, 10)), '2026-02-12');
      expect(l.invoice(card, DateTime(2026, 3, 10)), 5000); // 02-12 e 03-05; a véspera (02-11) ficou na anterior
    });

    test('no dia do fechamento já vale a fatura seguinte', () {
      expect(Ledger.cycleStart(12, DateTime(2026, 3, 12)), '2026-03-12');
      expect(l.invoice(card, DateTime(2026, 3, 12)), 0); // a compra de 03-05 é da que acabou de fechar
    });

    test('depois do fechamento: ciclo começa no dia do fechamento', () {
      expect(Ledger.cycleStart(12, DateTime(2026, 3, 13)), '2026-03-12');
      expect(l.invoice(card, DateTime(2026, 3, 13)), 0);
    });

    test('virada de ano', () {
      expect(Ledger.cycleStart(20, DateTime(2026, 1, 5)), '2025-12-20');
    });

    test('sem fechamento usa o mês corrente', () {
      const sem = CardAccount(id: 'c1', name: 'Azul');
      expect(l.invoice(sem, DateTime(2026, 3, 20)), 3000);
    });
  });

  group('categorias', () {
    final l = Ledger(openBalanceCents: 0, cards: const [], tx: [
      t(1, '2026-02-10', TxType.expense, 10000, 'Lazer'),
      t(2, '2026-03-10', TxType.expense, 15000, 'Lazer'),
      t(3, '2026-03-11', TxType.expense, 5000, 'Saúde'),
      t(4, '2026-03-12', TxType.income, 99999, 'Extra'),
    ]);

    test('totais, contagem e ordenação', () {
      final s = l.summary('2026-03');
      expect(s.totalCents, 20000);
      expect(s.prevTotalCents, 10000);
      expect(s.categories.first.cat, 'Lazer');
      expect(s.categories.first.count, 1);
    });

    test('variação e "novo"', () {
      final s = l.summary('2026-03');
      expect(Ledger.pct(s.categories[0].cents, s.categories[0].prevCents), 50);
      expect(Ledger.pct(s.categories[1].cents, s.categories[1].prevCents), isNull);
      expect(Ledger.pct(s.totalCents, s.prevTotalCents), 100);
    });

    test('gasto por dia ignora entradas', () {
      expect(l.dailySpend('2026-03'),
          {'2026-03-10': 15000, '2026-03-11': 5000});
    });
  });

  group('dinheiro', () {
    test('formata pt-BR', () {
      expect(brl(0), 'R\$ 0,00');
      expect(brl(123456), 'R\$ 1.234,56');
      expect(brl(100000000), 'R\$ 1.000.000,00');
      expect(brl(-550), '-R\$ 5,50');
    });
    test('teclado', () {
      expect(centsFromTyped(''), 0);
      expect(centsFromTyped('12'), 1200);
      expect(centsFromTyped('12,5'), 1250);
      expect(centsFromTyped('0,05'), 5);
      expect(centsFromTyped('7,'), 700);
    });
  });
}
