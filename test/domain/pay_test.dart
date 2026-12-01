import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

// Cartões e valores inventados. Cartão A: fecha dia 10, vence dia 17.
const a = CardAccount(id: 'a', name: 'Cartão A', closingDay: 10, dueDay: 17);
const b = CardAccount(id: 'b', name: 'Cartão B', closingDay: 25, dueDay: 5);

Tx buy(int id, String card, String date, int cents, {String desc = 'Compra'}) => Tx(
    id: id, date: date, type: TxType.expense, amountCents: cents, desc: desc,
    cat: 'Outros', pay: card);

InvoicePayment pay(int id, String card, String due, int cents,
        {String paid = '2026-03-01', String source = payAccount}) =>
    InvoicePayment(id: id, cardId: card, dueDate: due, amountCents: cents, paidDate: paid, source: source);

Ledger ledger(List<Tx> tx, {List<InvoicePayment> payments = const [], String? tracked = '2025-01-01', int open = 0, List<CardAccount> cards = const [a, b]}) =>
    Ledger(openBalanceCents: open, cards: cards, tx: tx, payments: payments, trackedFrom: tracked);

void main() {
  // Fatura do cartão A que fecha 10/03 e vence 17/03: compras de 10/02 a 09/03.
  final tx = [buy(1, 'a', '2026-02-20', 10000), buy(2, 'a', '2026-03-05', 5000)];
  InvoiceCycle cycleMar(Ledger l) => Ledger.cycleOf(a, DateTime(2026, 3, 5));

  group('situação da fatura (fecha 10, vence 17)', () {
    final l = ledger(tx);
    InvoiceInfo at(int day, {int month = 3}) {
      final now = DateTime(2026, month, day);
      // a fatura de vencimento 17/03
      final cy = Ledger.cycleOf(a, DateTime(2026, 3, 5));
      return l.invoiceInfo(a, cy, now);
    }

    test('antes do fechamento está aberta', () {
      final i = at(9);
      expect(i.status, InvoiceStatus.open);
      expect(i.total, 15000);
      expect(i.isPending, isFalse); // aberta ainda não é "a pagar"
    });
    test('mais de 5 dias antes: só "fechada"', () {
      final i = at(10);
      expect(i.daysToDue, 7);
      expect(i.status, InvoiceStatus.closed);
    });
    test('5 dias antes ou menos: vencendo', () {
      expect(at(12).status, InvoiceStatus.dueSoon);
      expect(at(12).daysToDue, 5);
      expect(at(16).status, InvoiceStatus.dueSoon);
    });
    test('no dia do vencimento: vence hoje', () {
      final i = at(17);
      expect(i.status, InvoiceStatus.dueToday);
      expect(i.daysToDue, 0);
    });
    test('depois do vencimento sem pagar: venceu (dias negativos)', () {
      final i = at(20);
      expect(i.status, InvoiceStatus.overdue);
      expect(i.daysToDue, -3);
      expect(i.remaining, 15000);
    });
    test('fechada sem compra nenhuma fica vazia, não pendente', () {
      final vazio = ledger([]);
      final i = vazio.invoiceInfo(a, Ledger.cycleOf(a, DateTime(2026, 3, 5)), DateTime(2026, 3, 12));
      expect(i.status, InvoiceStatus.empty);
      expect(i.isPending, isFalse);
    });
  });

  group('pagamento (baixa)', () {
    final now = DateTime(2026, 3, 12);
    test('pagar tudo marca como paga e tira da lista de pendentes', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 15000)]);
      final i = l.invoiceInfo(a, cycleMar(l), now);
      expect((i.status, i.paid, i.remaining), (InvoiceStatus.paid, 15000, 0));
      expect(l.pendingInvoices(now), isEmpty);
    });
    test('pagamento parcial: continua pendente, com o que falta', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 6000)]);
      final i = l.invoiceInfo(a, cycleMar(l), now);
      expect(i.partial, isTrue);
      expect((i.paid, i.remaining), (6000, 9000));
      expect(i.isPending, isTrue);
      expect(l.pendingTotal(now), 9000);
    });
    test('dois pagamentos parciais somam', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 6000), pay(2, 'a', '2026-03-17', 9000)]);
      expect(l.invoiceInfo(a, cycleMar(l), now).status, InvoiceStatus.paid);
    });
    test('pagar a mais não deixa valor negativo a pagar', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 20000)]);
      final i = l.invoiceInfo(a, cycleMar(l), now);
      expect(i.remaining, 0);
      expect(i.status, InvoiceStatus.paid);
    });
    test('pagamento de outra fatura ou de outro cartão não conta', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-04-17', 15000), pay(2, 'b', '2026-03-17', 15000)]);
      expect(l.invoiceInfo(a, cycleMar(l), now).paid, 0);
    });
    test('paga depois do vencimento continua paga', () {
      final l = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 15000, paid: '2026-03-25')]);
      expect(l.invoiceInfo(a, cycleMar(l), DateTime(2026, 4, 1)).status, InvoiceStatus.paid);
    });
  });

  group('lista de pendentes', () {
    final now = DateTime(2026, 3, 12);
    test('junta cartões e ordena pelo vencimento', () {
      // B fecha 25 e vence 5: a fechada em 25/02 vence 05/03 (já venceu em 12/03)
      final l = ledger([...tx, buy(3, 'b', '2026-02-10', 7000)]);
      final p = l.pendingInvoices(now);
      expect(p.map((i) => i.card.id), ['b', 'a']);
      expect(p.first.status, InvoiceStatus.overdue); // B venceu 05/03
      expect(p.last.status, InvoiceStatus.dueSoon); // A vence 17/03
      expect(l.pendingTotal(now), 7000 + 15000);
    });
    test('fatura antiga paga some; a não paga fica', () {
      final l = ledger([buy(1, 'a', '2026-01-20', 4000), buy(2, 'a', '2026-02-20', 6000)],
          payments: [pay(1, 'a', '2026-02-17', 4000)]);
      final p = l.pendingInvoices(now);
      expect(p.length, 1);
      expect(p.single.cycle.due, '2026-03-17'); // a de fev/17 (4000) foi paga; sobra a de mar/17 (6000)
      expect(p.single.remaining, 6000);
    });
    test('só acompanha faturas que vencem a partir da data de início', () {
      final antiga = [buy(1, 'a', '2025-12-20', 9000)]; // fatura que vence em 17/01/2026
      expect(ledger(antiga, tracked: '2026-03-01').pendingInvoices(now), isEmpty);
      expect(ledger(antiga, tracked: '2026-01-01').pendingInvoices(now).length, 1);
    });
    test('sem data de início, só acompanha de hoje em diante', () {
      expect(ledger([buy(1, 'a', '2025-12-20', 9000)], tracked: null).pendingInvoices(now), isEmpty);
    });
    test('cartão sem fechamento ou vencimento não entra', () {
      const sem = CardAccount(id: 'z', name: 'Z');
      final l = ledger([buy(1, 'z', '2026-02-20', 1000)], cards: const [sem]);
      expect(l.pendingInvoices(now), isEmpty);
    });
    test('fatura aberta não aparece como pendente', () {
      final l = ledger([buy(1, 'a', '2026-03-12', 1000)]); // cai na fatura que fecha 10/04
      expect(l.pendingInvoices(now), isEmpty);
    });
  });

  group('saldo com pagamento de fatura, débito e dinheiro', () {
    test('pagar a fatura pela conta tira do saldo; compra no crédito sozinha não', () {
      final l = ledger(tx, open: 100000);
      expect(l.balance(), 100000);
      final pago = ledger(tx, open: 100000, payments: [pay(1, 'a', '2026-03-17', 15000)]);
      expect(pago.balance(), 85000);
    });
    test('pagar a fatura com dinheiro em mãos não mexe no saldo da conta', () {
      final l = ledger(tx, open: 100000, payments: [pay(1, 'a', '2026-03-17', 15000, source: payCash)]);
      expect(l.balance(), 100000);
    });
    test('débito sai na hora, com ou sem cartão', () {
      final deb = Tx(id: 9, date: '2026-03-05', type: TxType.expense, amountCents: 3000, desc: 'x', cat: 'Outros', pay: payAccount);
      final debCartao = Tx(id: 10, date: '2026-03-05', type: TxType.expense, amountCents: 2000, desc: 'y', cat: 'Outros', pay: payAccount, viaCard: 'a');
      expect(ledger([deb, debCartao], open: 10000).balance(), 5000);
    });
    test('dinheiro conta no mês da compra mas não mexe no saldo', () {
      final cash = Tx(id: 11, date: '2026-03-05', type: TxType.expense, amountCents: 4000, desc: 'z', cat: 'Outros', pay: payCash);
      final l = ledger([cash], open: 10000);
      expect(l.balance(), 10000);
      expect(l.effectiveDate(cash), '2026-03-05');
      expect(l.monthTx('2026-03').length, 1);
      expect(l.summary('2026-03').totalCents, 4000);
    });
    test('débito pelo cartão conta no mês da compra (não no vencimento da fatura)', () {
      final deb = Tx(id: 12, date: '2026-03-05', type: TxType.expense, amountCents: 2000, desc: 'y', cat: 'Outros', pay: payAccount, viaCard: 'a');
      expect(ledger([deb]).effectiveDate(deb), '2026-03-05');
    });
    test('pagar a fatura não vira gasto: o total do mês não muda', () {
      final antes = ledger(tx).summary('2026-03').totalCents;
      final depois = ledger(tx, payments: [pay(1, 'a', '2026-03-17', 15000)]).summary('2026-03').totalCents;
      expect(depois, antes);
    });
    test('débito pelo cartão não entra em nenhuma fatura', () {
      final deb = Tx(id: 12, date: '2026-03-05', type: TxType.expense, amountCents: 2000, desc: 'y', cat: 'Outros', pay: payAccount, viaCard: 'a');
      final l = ledger([deb, ...tx]);
      expect(l.invoiceOf(a, Ledger.cycleOf(a, DateTime(2026, 3, 5))), 15000);
    });
  });

  group('rótulos de pagamento', () {
    const cards = [a, b];
    Tx t(String pay, {String? via, TxType type = TxType.expense}) => Tx(
        id: 1, date: '2026-03-05', type: type, amountCents: 1, desc: 'x', cat: 'Outros', pay: pay, viaCard: via);
    test('crédito mostra o cartão; débito, com ou sem cartão; dinheiro; entrada', () {
      expect(paymentLabel(t('a'), cards), 'Cartão A');
      expect(paymentLabel(t(payAccount), cards), 'Débito');
      expect(paymentLabel(t(payAccount, via: 'b'), cards), 'Débito · Cartão B');
      expect(paymentLabel(t(payCash), cards), 'Dinheiro');
      expect(paymentLabel(t(payAccount, type: TxType.income), cards), 'Conta');
    });
  });
}
