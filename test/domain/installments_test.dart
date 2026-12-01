import 'package:caminho_financas/domain/installments.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

Tx t(int id, String date, int cents, {String pay = 'k1', int no = 1, int total = 1}) => Tx(
    id: id, date: date, type: TxType.expense, amountCents: cents, desc: 'x',
    cat: 'Outros', pay: pay, installmentNo: no, installmentTotal: total);

void main() {
  group('divisão em parcelas', () {
    test('divisão exata', () => expect(splitInstallments(60000, 3), [20000, 20000, 20000]));
    test('centavos que sobram vão para a primeira', () {
      expect(splitInstallments(1000, 3), [334, 333, 333]);
      expect(splitInstallments(10000, 3), [3334, 3333, 3333]);
    });
    test('soma sempre igual ao total', () {
      for (final total in [1, 99, 100, 12345, 99999, 1000001]) {
        for (var n = 1; n <= maxInstallments; n++) {
          expect(splitInstallments(total, n).fold(0, (a, b) => a + b), total, reason: '$total/$n');
        }
      }
    });
    test('1 parcela é à vista; 0 é inválido', () {
      expect(splitInstallments(500, 1), [500]);
      expect(() => splitInstallments(500, 0), throwsArgumentError);
    });
    test('valor menor que o nº de parcelas não gera parcela negativa', () {
      expect(splitInstallments(2, 3), [2, 0, 0]);
    });
  });

  group('datas das parcelas', () {
    test('mesmo dia nos meses seguintes', () {
      expect(installmentDate('2026-03-10', 0), '2026-03-10');
      expect(installmentDate('2026-03-10', 1), '2026-04-10');
      expect(installmentDate('2026-03-10', 3), '2026-06-10');
    });
    test('vira o ano', () => expect(installmentDate('2026-11-15', 2), '2027-01-15'));
    test('dia 31 cai no último dia do mês curto', () {
      expect(installmentDate('2026-01-31', 1), '2026-02-28');
      expect(installmentDate('2026-01-31', 2), '2026-03-31');
      expect(installmentDate('2028-01-31', 1), '2028-02-29'); // bissexto
    });
  });

  group('ciclos de fatura (fecha dia 12, vence dia 20)', () {
    const c = CardAccount(id: 'k1', name: 'Meu cartão', closingDay: 12, dueDay: 20);

    test('antes do fechamento: abre no fechamento anterior e vai até a véspera deste', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 5));
      expect((cy.start, cy.end, cy.closing, cy.due),
          ('2026-02-12', '2026-03-11', '2026-03-12', '2026-03-20'));
    });
    test('véspera do fechamento ainda é a fatura que fecha amanhã', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 11));
      expect((cy.closing, cy.due), ('2026-03-12', '2026-03-20'));
    });
    test('NO dia do fechamento a compra já vai para a fatura seguinte', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 12));
      expect((cy.start, cy.end, cy.closing, cy.due),
          ('2026-03-12', '2026-04-11', '2026-04-12', '2026-04-20'));
    });
    test('depois do fechamento também é a próxima fatura', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 13));
      expect((cy.start, cy.end, cy.due), ('2026-03-12', '2026-04-11', '2026-04-20'));
    });
    test('vencimento antes do fechamento cai no mês seguinte (fecha 25, vence 5)', () {
      const k = CardAccount(id: 'k', name: 'K', closingDay: 25, dueDay: 5);
      final cy = Ledger.cycleOf(k, DateTime(2026, 3, 10));
      expect((cy.closing, cy.end, cy.due), ('2026-03-25', '2026-03-24', '2026-04-05'));
    });
    test('vencimento 31 em mês curto vira o último dia', () {
      const k = CardAccount(id: 'k', name: 'K', closingDay: 10, dueDay: 31);
      expect(Ledger.cycleOf(k, DateTime(2026, 2, 5)).due, '2026-02-28');
    });
    test('virada de ano', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 12, 20));
      expect((cy.start, cy.end, cy.due), ('2026-12-12', '2027-01-11', '2027-01-20'));
    });
    test('offset avança faturas', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 5), offset: 2);
      expect((cy.start, cy.end), ('2026-04-12', '2026-05-11'));
    });
    test('sem fechamento usa o mês corrente e não tem vencimento', () {
      const k = CardAccount(id: 'k', name: 'K', dueDay: 10);
      final cy = Ledger.cycleOf(k, DateTime(2026, 2, 20));
      expect((cy.start, cy.end, cy.due, cy.closing), ('2026-02-01', '2026-02-28', null, null));
    });
    test('cartão incompleto', () {
      expect(const CardAccount(id: 'k', name: 'K', closingDay: 10).isIncomplete, isTrue);
      expect(c.isIncomplete, isFalse);
    });
  });

  group('progresso do ciclo', () {
    const c = CardAccount(id: 'k1', name: 'K', closingDay: 12, dueDay: 20);
    // ciclo de 12/fev a 11/mar = 28 dias
    test('1 dia no primeiro dia (o do fechamento anterior) e 1.0 na véspera do fechamento', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 1));
      expect(cy.progress(DateTime(2026, 2, 12)), closeTo(1 / 28, 1e-9));
      expect(cy.progress(DateTime(2026, 3, 11)), 1.0);
    });
    test('metade do caminho', () {
      expect(Ledger.cycleOf(c, DateTime(2026, 3, 1)).progress(DateTime(2026, 2, 25)), closeTo(14 / 28, 1e-9));
    });
    test('nunca sai de 0..1', () {
      final cy = Ledger.cycleOf(c, DateTime(2026, 3, 1));
      expect(cy.progress(DateTime(2025, 1, 1)), 0.0);
      expect(cy.progress(DateTime(2027, 1, 1)), 1.0);
    });
    test('atravessa a mudança de horário sem erro de um dia', () {
      const k = CardAccount(id: 'k', name: 'K', closingDay: 20, dueDay: 28);
      final cy = Ledger.cycleOf(k, DateTime(2026, 10, 25)); // 20/out a 19/nov
      expect(cy.start, '2026-10-20');
      expect(cy.end, '2026-11-19');
      expect(cy.progress(DateTime(2026, 11, 19)), 1.0);
    });
  });

  group('fatura com parcelas', () {
    const c = CardAccount(id: 'k1', name: 'Meu cartão', closingDay: 12, dueDay: 20);
    // Compra de R$ 900 em 3x feita em 05/03 (antes do fechamento).
    final ledger = Ledger(openBalanceCents: 0, cards: const [c], tx: [
      t(1, '2026-03-05', 30000, no: 1, total: 3),
      t(2, '2026-04-05', 30000, no: 2, total: 3),
      t(3, '2026-05-05', 30000, no: 3, total: 3),
      t(4, '2026-03-06', 5000),
    ]);
    final now = DateTime(2026, 3, 8);

    test('fatura atual só tem a 1ª parcela e as compras do ciclo', () {
      expect(ledger.invoice(c, now), 35000);
    });
    test('as parcelas caem uma em cada fatura seguinte', () {
      expect(ledger.invoice(c, now, offset: 1), 30000);
      expect(ledger.invoice(c, now, offset: 2), 30000);
      expect(ledger.invoice(c, now, offset: 3), 0);
    });
    test('compra depois do fechamento vai para a fatura seguinte', () {
      final l2 = Ledger(openBalanceCents: 0, cards: const [c], tx: [t(1, '2026-03-13', 10000)]);
      expect(l2.invoice(c, DateTime(2026, 3, 8)), 0);
      expect(l2.invoice(c, DateTime(2026, 3, 8), offset: 1), 10000);
    });
    test('parcelas futuras comprometidas', () {
      expect(ledger.committedInstallments(c, now), 60000);
    });
    test('compra parcelada não altera o saldo da conta', () {
      expect(ledger.balance(), 0);
    });
    test('saídas de outro cartão ou da conta não entram', () {
      final l = Ledger(openBalanceCents: 0, cards: const [c], tx: [
        t(1, '2026-03-05', 111, pay: 'outro'),
        t(2, '2026-03-05', 222, pay: 'acc'),
      ]);
      expect(l.invoice(c, now), 0);
    });
  });
}
