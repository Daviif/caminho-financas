import 'package:caminho_financas/domain/installments.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Compra no cartão: a 1ª parcela cai na data da compra, as outras mês a mês.
List<Tx> purchase(String card, String date, int cents, int n, {int firstId = 1}) {
  final parts = splitInstallments(cents, n);
  return [
    for (var i = 0; i < n; i++)
      Tx(id: firstId + i, date: installmentDate(date, i), type: TxType.expense,
          amountCents: parts[i], desc: 'Notebook', cat: 'Compras online', pay: card,
          installmentNo: i + 1, installmentTotal: n, groupId: n > 1 ? 'g$firstId' : null),
  ];
}

Ledger ledger(CardAccount c, List<Tx> tx, {String trackedFrom = '2025-01-01'}) =>
    Ledger(openBalanceCents: 0, cards: [c], tx: tx, trackedFrom: trackedFrom);

void main() {
  group('compra de 25/07 em 5x: a 1ª parcela é a fatura que vence em 07/08', () {
    // Três jeitos de um cartão ter vencimento dia 7 e a compra de 25/07 cair em 07/08.
    final cards = {
      'fecha dia 31, vence dia 7': const CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7),
      'fecha dia 28, vence dia 7': const CardAccount(id: 'k', name: 'K', closingDay: 28, dueDay: 7),
      'fecha dia 1, vence dia 7': const CardAccount(id: 'k', name: 'K', closingDay: 1, dueDay: 7),
    };
    for (final e in cards.entries) {
      test(e.key, () {
        final tx = purchase('k', '2026-07-25', 50000, 5);
        final l = ledger(e.value, tx);
        expect(tx.map(l.effectiveDate),
            ['2026-08-07', '2026-09-07', '2026-10-07', '2026-11-07', '2026-12-07']);
        // julho não tem nada; agosto tem a parcela 1
        expect(l.monthTx('2026-07'), isEmpty);
        expect(l.monthTx('2026-08').single.installmentNo, 1);
        expect(l.summary('2026-07').totalCents, 0);
        expect(l.summary('2026-08').totalCents, 10000);
        expect(l.summary('2026-12').totalCents, 10000);
        // o calendário também pesa no vencimento
        expect(l.dailySpend('2026-08'), {'2026-08-07': 10000});
        expect(l.txOn('2026-08-07').single.installmentNo, 1);
        expect(l.txOn('2026-07-25'), isEmpty);
      });
    }
  });

  group('crédito em 1x cai no mês seguinte; débito entra no mês da compra', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7);
    final credit1x = purchase('k', '2026-07-25', 10000, 1).single;
    final debit = Tx(id: 50, date: '2026-07-25', type: TxType.expense, amountCents: 10000,
        desc: 'Mercado', cat: 'Alimentação', pay: payAccount);
    final l = ledger(c, [credit1x, debit]);

    test('crédito 1x: agosto, não julho', () {
      expect(l.effectiveDate(credit1x), '2026-08-07');
      expect(l.monthTx('2026-07').where((t) => t.id == credit1x.id), isEmpty);
      expect(l.monthTx('2026-08').where((t) => t.id == credit1x.id).length, 1);
    });
    test('débito: julho, na própria data', () {
      expect(l.effectiveDate(debit), '2026-07-25');
      expect(l.monthTx('2026-07').where((t) => t.id == debit.id).length, 1);
      expect(l.monthTx('2026-08').where((t) => t.id == debit.id), isEmpty);
    });
    test('cada mês soma só o que pesa nele', () {
      expect(l.summary('2026-07').totalCents, 10000); // só o débito
      expect(l.summary('2026-08').totalCents, 10000); // só o crédito
    });
    test('só o débito mexe no saldo', () {
      expect(l.balance(), -10000);
    });
    test('rótulos: saída pela conta é Débito; entrada é Conta', () {
      expect(accountLabel(TxType.expense), 'Débito');
      expect(accountLabel(TxType.income), 'Conta');
    });
  });

  test('compra depois do fechamento vai para a fatura seguinte', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 28, dueDay: 7);
    final l = ledger(c, purchase('k', '2026-07-29', 1000, 1));
    expect(l.effectiveDate(l.tx.single), '2026-09-07'); // fecha 28/08, vence 07/09
  });

  test('vencimento no mesmo mês do fechamento (fecha 12, vence 20)', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 12, dueDay: 20);
    final l = ledger(c, [...purchase('k', '2026-03-05', 1000, 1), ...purchase('k', '2026-03-13', 1000, 1, firstId: 9)]);
    expect(l.effectiveDate(l.tx[0]), '2026-03-20');
    expect(l.effectiveDate(l.tx[1]), '2026-04-20');
  });

  test('conta e entrada valem na própria data', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7);
    final acc = Tx(id: 1, date: '2026-07-25', type: TxType.expense, amountCents: 100,
        desc: 'a', cat: 'Outros', pay: payAccount);
    final inc = Tx(id: 2, date: '2026-07-25', type: TxType.income, amountCents: 100,
        desc: 'b', cat: 'Extra', pay: payAccount);
    final l = ledger(c, [acc, inc]);
    expect(l.effectiveDate(acc), '2026-07-25');
    expect(l.effectiveDate(inc), '2026-07-25');
    expect(l.monthTx('2026-07').length, 2);
  });

  test('cartão sem fechamento ou vencimento usa a data da compra', () {
    for (final c in const [
      CardAccount(id: 'k', name: 'K'),
      CardAccount(id: 'k', name: 'K', closingDay: 31),
      CardAccount(id: 'k', name: 'K', dueDay: 7),
    ]) {
      final l = ledger(c, purchase('k', '2026-07-25', 1000, 1));
      expect(l.effectiveDate(l.tx.single), '2026-07-25');
    }
  });

  test('compra no cartão não mexe no saldo, em nenhum mês', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7);
    final l = Ledger(openBalanceCents: 5000, cards: const [c], tx: purchase('k', '2026-07-25', 9000, 3));
    expect(l.balance(), 5000);
  });

  group('rótulo da data: sempre a data real da compra', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7);
    final tx = purchase('k', '2026-07-25', 50000, 5);
    final l = ledger(c, tx);
    final now = DateTime(2026, 7, 30);
    test('1ª parcela mostra a data da compra', () {
      expect(l.dateLabel(tx[0], now), '25 jul');
    });
    test('parcelas seguintes também mostram a compra (25 jul), não o mês da parcela', () {
      expect(l.dateLabel(tx[1], now), '25 jul');
      expect(l.dateLabel(tx[4], now), '25 jul');
      expect(l.purchaseDate(tx[4]), '2026-07-25');
    });
    test('se a 1ª parcela foi apagada, recua ao mês da compra', () {
      final sem1 = ledger(c, tx.sublist(1));
      expect(sem1.purchaseDate(sem1.tx[2]), '2026-07-25'); // parcela 4: 25/10 menos 3 meses
    });
    test('compra no dia 31 recuando por mês curto mantém o último dia', () {
      final t31 = purchase('k', '2026-01-31', 30000, 3); // 31/01, 28/02, 31/03
      final l31 = ledger(c, t31.sublist(1));
      expect(l31.purchaseDate(l31.tx.last), '2026-01-31');
    });
  });

  group('melhor dia de compra: no dia do fechamento já vale a fatura seguinte', () {
    // Fecha dia 30, vence dia 7. Compra de 30/10, em 1x no crédito.
    const c = CardAccount(id: 'k', name: 'Cartão', closingDay: 30, dueDay: 7);
    Tx buy(String date, {int id = 1}) => purchase('k', date, 2500, 1, firstId: id).single;

    test('29/10 (véspera) entra na fatura que vence em 07/11', () {
      final l = ledger(c, [buy('2026-10-29')]);
      expect(l.effectiveDate(l.tx.single), '2026-11-07');
    });
    test('30/10 (dia do fechamento) joga para a fatura que vence em 07/12', () {
      final l = ledger(c, [buy('2026-10-30')]);
      expect(l.effectiveDate(l.tx.single), '2026-12-07');
      expect(l.monthTx('2026-11'), isEmpty);
      expect(l.monthTx('2026-12').length, 1);
    });
    test('31/10 (depois) também vai para 07/12', () {
      final l = ledger(c, [buy('2026-10-31')]);
      expect(l.effectiveDate(l.tx.single), '2026-12-07');
    });
    test('a fatura de novembro só tem as compras até 29/10, e a de dezembro tem a de 30/10', () {
      final l = ledger(c, [buy('2026-10-29'), buy('2026-10-30', id: 2)]);
      final nov = Ledger.cycleOf(c, DateTime(2026, 10, 10));
      expect((nov.closing, nov.due), ('2026-10-30', '2026-11-07'));
      expect(l.invoiceOf(c, nov), 2500);
      final dez = Ledger.cycleOf(c, DateTime(2026, 10, 30));
      expect((dez.closing, dez.due), ('2026-11-30', '2026-12-07'));
      expect(l.invoiceOf(c, dez), 2500);
    });
    test('parcelado em 3x no dia do fechamento: 1ª parcela em 07/12, depois 07/01 e 07/02', () {
      final tx = purchase('k', '2026-10-30', 7500, 3);
      final l = ledger(c, tx);
      expect(tx.map(l.effectiveDate), ['2026-12-07', '2027-01-07', '2027-02-07']);
    });
    test('débito no mesmo dia continua no mês da compra', () {
      final deb = Tx(id: 9, date: '2026-10-30', type: TxType.expense, amountCents: 2500,
          desc: 'Compra no débito', cat: 'Outros', pay: payAccount);
      final l = ledger(c, [deb]);
      expect(l.effectiveDate(deb), '2026-10-30');
      expect(l.monthTx('2026-10').length, 1);
    });
  });

  group('cartão que fecha dia 30 e vence dia 7, hoje 01/12 (dados inventados)', () {
    const card = CardAccount(id: 'k', name: 'Cartão', closingDay: 30, dueDay: 7);
    final now = DateTime(2026, 12, 1);
    // Parcelas iguais, então total = parcela × n.
    final tx = [
      ...purchase('k', '2026-11-13', 3000, 1, firstId: 1), // à vista, 13/11
      ...purchase('k', '2026-06-08', 7000 * 8, 8, firstId: 10), // A: 8x de 70,00
      ...purchase('k', '2026-06-08', 4000 * 9, 9, firstId: 30), // B: 9x de 40,00
      ...purchase('k', '2026-03-05', 12000 * 10, 10, firstId: 50), // C: 10x de 120,00
    ];
    // Acompanha a partir de 01/12: as faturas anteriores ninguém marcou como paga.
    final l = ledger(card, tx, trackedFrom: '2026-12-01');

    test('a fatura fechada (vence 07/12) existe e é a que se paga agora', () {
      final closed = l.nextToPay(card, now)!.cycle;
      expect((closed.closing, closed.due), ('2026-11-30', '2026-12-07'));
    });
    test('a fechada tem a compra de 13/11 e as parcelas de novembro', () {
      final closed = l.nextToPay(card, now)!.cycle;
      final names = l.invoiceTx(card, closed).map((t) => '${t.desc}${t.isInstallment ? ' ${t.installmentNo}/${t.installmentTotal}' : ''}');
      expect(names, containsAll(['Notebook', 'Notebook 6/8', 'Notebook 6/9', 'Notebook 9/10']));
      expect(l.invoiceOf(card, closed), 3000 + 7000 + 4000 + 12000);
    });
    test('a compra de 13/11 diz que vence em 07/12, igual à fatura fechada', () {
      expect(l.effectiveDate(tx.first), '2026-12-07');
    });
    test('fatura aberta, próxima e seguinte', () {
      expect(l.invoice(card, now), 7000 + 4000 + 12000); // parcelas 7/8, 7/9 e 10/10
      expect(l.invoice(card, now, offset: 1), 7000 + 4000); // 8/8 e 8/9
      expect(l.invoice(card, now, offset: 2), 4000); // 9/9
    });
    test('"em parcelas das faturas seguintes" não conta a aberta nem a fechada', () {
      expect(l.committedInstallments(card, now), 7000 + 4000 + 4000);
    });
    test('parcela 7/8 de uma compra de junho mostra 8 jun, não 8 dez', () {
      final p7 = l.tx.firstWhere((t) => t.installmentNo == 7 && t.installmentTotal == 8);
      expect(p7.date, '2026-12-08'); // data interna da parcela
      expect(l.dateLabel(p7, now), '8 jun'); // o que o usuário vê
    });
    test('depois do vencimento, sem pagar, a fechada continua aparecendo como vencida', () {
      expect(l.nextToPay(card, DateTime(2026, 12, 7))!.status, InvoiceStatus.dueToday);
      final late = l.nextToPay(card, DateTime(2026, 12, 8))!;
      expect(late.status, InvoiceStatus.overdue);
      expect(late.daysToDue, -1);
    });
    test('cartão sem dados não tem fatura a pagar', () {
      expect(ledger(const CardAccount(id: 'k', name: 'K'), tx).nextToPay(const CardAccount(id: 'k', name: 'K'), now), isNull);
      expect(ledger(const CardAccount(id: 'k', name: 'K', closingDay: 30), tx).pendingInvoices(now), isEmpty);
    });
  });

  group('fechamento até o dia 31 (mês curto vale o último dia)', () {
    const c = CardAccount(id: 'k', name: 'K', closingDay: 31, dueDay: 7);
    test('fevereiro fecha dia 28; a fatura de março abre nesse dia e fecha em 31/03', () {
      final feb = Ledger.cycleOf(c, DateTime(2026, 2, 10));
      expect((feb.start, feb.end, feb.closing, feb.due),
          ('2026-01-31', '2026-02-27', '2026-02-28', '2026-03-07'));
      final mar = Ledger.cycleOf(c, DateTime(2026, 3, 1));
      expect((mar.start, mar.end, mar.closing, mar.due),
          ('2026-02-28', '2026-03-30', '2026-03-31', '2026-04-07'));
    });
    test('dia 28 de fevereiro (fechamento) já abre a fatura que fecha em 31/03', () {
      expect(Ledger.cycleOf(c, DateTime(2026, 2, 28)).closing, '2026-03-31');
    });
    test('ano bissexto', () {
      expect(Ledger.cycleOf(c, DateTime(2028, 2, 10)).closing, '2028-02-29');
    });
    test('mês de 30 dias', () {
      final apr = Ledger.cycleOf(c, DateTime(2026, 4, 15));
      expect((apr.start, apr.end, apr.closing), ('2026-03-31', '2026-04-29', '2026-04-30'));
    });
    test('fecha dia 30 em fevereiro vira dia 28', () {
      const k = CardAccount(id: 'k', name: 'K', closingDay: 30, dueDay: 10);
      final feb = Ledger.cycleOf(k, DateTime(2026, 2, 20));
      expect((feb.start, feb.end, feb.closing), ('2026-01-30', '2026-02-27', '2026-02-28'));
    });
    test('fecha dia 1: a fatura vai do dia 1 ao último dia do mês anterior', () {
      const k = CardAccount(id: 'k', name: 'K', closingDay: 1, dueDay: 7);
      final cy = Ledger.cycleOf(k, DateTime(2026, 11, 15)); // fecha 01/12
      expect((cy.start, cy.end, cy.closing, cy.due),
          ('2026-11-01', '2026-11-30', '2026-12-01', '2026-12-07'));
    });
    test('as faturas cobrem todos os dias, sem buraco nem sobreposição', () {
      var d = DateTime(2026, 1, 1);
      String? prevEnd;
      for (var i = 0; i < 800; i++, d = d.add(const Duration(days: 1))) {
        final cy = Ledger.cycleOf(c, d);
        final s = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        expect(s.compareTo(cy.start) >= 0 && s.compareTo(cy.end) <= 0, isTrue, reason: '$s fora de $cy');
        if (prevEnd != null && cy.end != prevEnd) {
          // ao trocar de fatura, a nova começa no dia seguinte ao fim da anterior
          final pe = DateTime.parse(prevEnd).add(const Duration(days: 1));
          final ps = '${pe.year}-${pe.month.toString().padLeft(2, '0')}-${pe.day.toString().padLeft(2, '0')}';
          expect(cy.start, ps, reason: 'buraco em $s');
        }
        prevEnd = cy.end;
      }
    });
  });
}
