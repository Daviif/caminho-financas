import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

Recurrence rule({int day = 10, String last = '2026-01'}) => Recurrence(
      id: 1, type: TxType.expense, amountCents: 100, desc: 'x', cat: 'y', pay: payAccount,
      day: day, startMonth: '2026-01', lastMonth: last);

void main() {
  test('recurrenceDate limita ao último dia do mês', () {
    expect(recurrenceDate('2026-02', 31), '2026-02-28');
    expect(recurrenceDate('2028-02', 31), '2028-02-29');
    expect(recurrenceDate('2026-04', 31), '2026-04-30');
    expect(recurrenceDate('2026-03', 31), '2026-03-31');
    expect(recurrenceDate('2026-03', 5), '2026-03-05');
  });

  test('gera os meses cujo dia já chegou, incluindo o de hoje', () {
    expect(dueMonths(rule(), DateTime(2026, 3, 10)), ['2026-02', '2026-03']);
    expect(dueMonths(rule(), DateTime(2026, 3, 11)), ['2026-02', '2026-03']);
  });

  test('não gera o mês atual antes do dia', () {
    expect(dueMonths(rule(), DateTime(2026, 3, 9)), ['2026-02']);
  });

  test('nada a gerar quando está em dia', () {
    expect(dueMonths(rule(last: '2026-03'), DateTime(2026, 3, 31)), isEmpty);
    expect(dueMonths(rule(last: '2026-04'), DateTime(2026, 3, 31)), isEmpty);
  });

  test('dia 31 só vence no fim do mês, e em fevereiro no dia 28', () {
    expect(dueMonths(rule(day: 31, last: '2026-01'), DateTime(2026, 2, 27)), isEmpty);
    expect(dueMonths(rule(day: 31, last: '2026-01'), DateTime(2026, 2, 28)), ['2026-02']);
  });

  test('vira o ano', () {
    expect(dueMonths(rule(last: '2025-11'), DateTime(2026, 1, 15)), ['2025-12', '2026-01']);
  });

  test('recuperação limitada a 36 meses', () {
    expect(dueMonths(rule(last: '2015-01'), DateTime(2026, 3, 20)).length, maxCatchUpMonths);
  });

  test('nextDate é o mês seguinte ao último gerado', () {
    expect(nextDate(rule(day: 31, last: '2026-01')), '2026-02-28');
    expect(nextDate(rule(day: 10, last: '2026-12')), '2027-01-10');
  });
}
