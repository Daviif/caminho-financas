import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

const card = CardAccount(id: 'c1', name: 'Cartão A', closingDay: 10, dueDay: 17, color: 0xFF6FA8F2);

Tx buy(int id, String date, int cents) => Tx(
    id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'x', cat: 'y', pay: 'c1');

Ledger ledger(List<Tx> tx, {List<InvoicePayment> payments = const []}) => Ledger(
    tx: tx, cards: const [card], openBalanceCents: 0, payments: payments, trackedFrom: '2026-01-01');

const on2 = ReminderConfig(on: true, daysBefore: 2);

void main() {
  // 12/03: a fatura de 10/02–09/03 já fechou e vence em 17/03.
  final now = DateTime(2026, 3, 12, 10);

  test('desligado não agenda nada', () {
    expect(planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, const ReminderConfig()), isEmpty);
  });

  test('fatura fechada: avisa antes, no dia e no dia seguinte, às 9h', () {
    final p = planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, on2);
    expect(p.map((r) => r.when).toList(),
        [DateTime(2026, 3, 15, 9), DateTime(2026, 3, 17, 9), DateTime(2026, 3, 18, 9)]);
    expect(p[0].body, contains('em 2 dias'));
    expect(p[1].title, contains('vence hoje'));
    expect(p[2].title, contains('venceu'));
  });

  test('o texto nunca leva valores', () {
    final p = planReminders(ledger([buy(1, '2026-03-05', 123456)]), now, on2);
    for (final r in p) {
      expect('${r.title} ${r.body}', isNot(contains('1.234')));
      expect('${r.title} ${r.body}', isNot(contains('R\$')));
    }
  });

  test('1 dia antes diz "amanhã"', () {
    final p = planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, const ReminderConfig(on: true, daysBefore: 1));
    expect(p.first.body, contains('amanhã'));
  });

  test('0 dias: só no dia e no seguinte', () {
    final p = planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, const ReminderConfig(on: true, daysBefore: 0));
    expect(p.map((r) => r.when.day).toList(), [17, 18]);
  });

  test('só agenda o que ainda vai acontecer', () {
    final p = planReminders(ledger([buy(1, '2026-03-05', 1000)]), DateTime(2026, 3, 17, 12), on2);
    expect(p.map((r) => r.when).toList(), [DateTime(2026, 3, 18, 9)]);
  });

  test('fatura paga não avisa', () {
    final pay = InvoicePayment(id: 1, cardId: 'c1', dueDate: '2026-03-17', amountCents: 1000, paidDate: '2026-03-12', source: 'acc');
    final p = planReminders(ledger([buy(1, '2026-03-05', 1000)], payments: [pay]), now, on2);
    expect(p, isEmpty);
  });

  test('a fatura aberta com compras também é agendada (fecha sem o app abrir)', () {
    final p = planReminders(ledger([buy(1, '2026-03-11', 1000)]), now, on2);
    // aberta 10/03–09/04, vence 17/04
    expect(p.first.when, DateTime(2026, 4, 15, 9));
    expect(p.length, 3);
  });

  test('fatura aberta vazia não agenda', () {
    expect(planReminders(ledger(const []), now, on2), isEmpty);
  });

  test('ids são estáveis e distintos', () {
    final a = planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, on2);
    final b = planReminders(ledger([buy(1, '2026-03-05', 1000)]), now, on2);
    expect(a.map((r) => r.id).toList(), b.map((r) => r.id).toList());
    expect(a.map((r) => r.id).toSet().length, a.length);
  });
}
