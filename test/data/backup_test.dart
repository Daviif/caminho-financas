import 'dart:convert';

import 'package:caminho_financas/data/db.dart';
import 'package:caminho_financas/data/repository.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late LedgerRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = LedgerRepository(db, clock: () => DateTime(2026, 3, 20));
  });
  tearDown(() => db.close());

  Future<void> populate() async {
    final card = await repo.addCard(name: 'Cartão Teste', closingDay: 12, dueDay: 20, limitCents: 250000);
    await repo.setOpenBalance(150000);
    await repo.addPurchase(
        date: '2026-03-05', type: TxType.expense, amountCents: 10000,
        desc: '=cmd "x"', cat: 'Outros', pay: card, installments: 3);
    await repo.addTx(
        date: '2026-03-06', type: TxType.income, amountCents: 5000, desc: 'Salário', cat: 'Renda', pay: payAccount);
    await repo.payInvoice(
        cardId: card, dueDate: '2026-03-20', amountCents: 3000, paidDate: '2026-03-18', source: payAccount);
  }

  test('exportar e restaurar em outro banco devolve exatamente os mesmos dados', () async {
    await populate();
    final json = await repo.exportBackup();
    final a = await repo.loadLedger();

    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = LedgerRepository(db2, clock: () => DateTime(2026, 3, 20));
    final sum = await repo2.restoreBackup(json);
    final b = await repo2.loadLedger();

    expect((sum.transactions, sum.cards, sum.payments), (a.tx.length, 1, 1));
    expect(b.openBalanceCents, a.openBalanceCents);
    expect(b.trackedFrom, a.trackedFrom);
    expect(b.cards.map((c) => (c.id, c.name, c.closingDay, c.dueDay, c.color)).toList(),
        a.cards.map((c) => (c.id, c.name, c.closingDay, c.dueDay, c.color)).toList());
    String key(Tx t) =>
        '${t.id}|${t.date}|${t.type.code}|${t.amountCents}|${t.desc}|${t.cat}|${t.pay}|'
        '${t.installmentNo}/${t.installmentTotal}|${t.groupId}|${t.viaCard}';
    expect(b.tx.map(key).toList(), a.tx.map(key).toList());
    expect(b.payments.map((p) => '${p.id}|${p.amountCents}|${p.dueDate}|${p.source}').toList(),
        a.payments.map((p) => '${p.id}|${p.amountCents}|${p.dueDate}|${p.source}').toList());
    expect(b.cards.single.limitCents, 250000);
    expect(b.balance(), a.balance());
  });

  test('backup leva as recorrências e o vínculo dos lançamentos', () async {
    await repo.addRecurring(
        date: '2026-02-10', type: TxType.expense, amountCents: 2500,
        desc: 'Assinatura', cat: 'Lazer', pay: payAccount);
    await repo.applyRecurrences();
    final json = await repo.exportBackup();
    final a = await repo.loadLedger();

    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = LedgerRepository(db2, clock: () => DateTime(2026, 3, 20));
    final sum = await repo2.restoreBackup(json);
    final b = await repo2.loadLedger();
    expect(sum.recurrences, 1);
    expect(b.recurrences.single.lastMonth, a.recurrences.single.lastMonth);
    expect(b.tx.map((t) => t.recurrenceId).toList(), a.tx.map((t) => t.recurrenceId).toList());
    // continua em dia depois de restaurar: não duplica
    expect(await repo2.applyRecurrences(), 0);
  });

  test('backup leva os orçamentos', () async {
    await repo.setBudget('Alimentação', 80000);
    await repo.setBudget('Lazer', 15000);
    final json = await repo.exportBackup();
    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = LedgerRepository(db2, clock: () => DateTime(2026, 3, 20));
    final sum = await repo2.restoreBackup(json);
    expect(sum.budgets, 2);
    expect((await repo2.loadLedger()).budgets, {'Alimentação': 80000, 'Lazer': 15000});
  });

  test('orçamento inválido no backup é recusado', () async {
    final bad = jsonEncode({
      'app': 'caminho-financas', 'version': 4, 'openBalanceCents': 0,
      'cards': <Object?>[], 'transactions': <Object?>[], 'payments': <Object?>[],
      'budgets': [{'category': 'Casa', 'limitCents': 0}],
    });
    await expectLater(repo.restoreBackup(bad), throwsA(isA<FormatException>()));
  });

  test('backup da versão 1 (sem recorrências) ainda restaura', () async {
    final v1 = jsonEncode({
      'app': 'caminho-financas', 'version': 1, 'openBalanceCents': 1000,
      'cards': <Object?>[], 'transactions': <Object?>[], 'payments': <Object?>[],
    });
    final sum = await repo.restoreBackup(v1);
    expect(sum.recurrences, 0);
    expect((await repo.loadLedger()).openBalanceCents, 1000);
  });

  test('recorrência inválida no backup é recusada', () async {
    final bad = jsonEncode({
      'app': 'caminho-financas', 'version': 2, 'openBalanceCents': 0,
      'cards': <Object?>[], 'transactions': <Object?>[], 'payments': <Object?>[],
      'recurrences': [
        {'id': 1, 'type': 'out', 'amountCents': 1, 'description': 'x', 'category': 'y',
         'pay': 'acc', 'day': 40, 'startMonth': '2026-01', 'lastMonth': '2026-01'}
      ],
    });
    await expectLater(repo.restoreBackup(bad),
        throwsA(isA<FormatException>().having((e) => e.message, 'msg', contains('1 a 31'))));
  });

  test('restaurar substitui o que já existe e mantém o servidor de IA', () async {
    await populate();
    final json = await repo.exportBackup();
    await repo.clearAll();
    await repo.addTx(
        date: '2026-03-01', type: TxType.expense, amountCents: 100, desc: 'Lixo', cat: 'Outros', pay: payAccount);
    await repo.saveAiConfig('https://meu.workers.dev', 'segredo');

    await repo.restoreBackup(json);
    final l = await repo.loadLedger();
    expect(l.tx.any((t) => t.desc == 'Lixo'), isFalse);
    expect(l.tx.length, 4); // 3 parcelas + 1 entrada
    expect(l.ai?.url, 'https://meu.workers.dev');
    expect(l.ai?.token, 'segredo');
  });

  test('o backup não leva o servidor de IA nem o token', () async {
    await repo.saveAiConfig('https://meu.workers.dev', 'segredo');
    final json = await repo.exportBackup();
    expect(json.contains('segredo'), isFalse);
    expect(json.contains('workers.dev'), isFalse);
  });

  group('arquivos inválidos', () {
    Future<void> rejects(String text, String part) async {
      await populate();
      final before = (await repo.loadLedger()).tx.length;
      await expectLater(repo.restoreBackup(text),
          throwsA(isA<FormatException>().having((e) => e.message, 'msg', contains(part))));
      // nada mudou
      expect((await repo.loadLedger()).tx.length, before);
    }

    Map<String, Object?> good() => {
          'app': 'caminho-financas', 'version': 1, 'openBalanceCents': 0,
          'cards': <Object?>[], 'transactions': <Object?>[], 'payments': <Object?>[],
        };
    Map<String, Object?> tx([Map<String, Object?> over = const {}]) => {
          'id': 1, 'date': '2026-03-01', 'type': 'out', 'amountCents': 100,
          'description': 'x', 'category': 'y', 'pay': 'acc',
          'installmentNo': 1, 'installmentTotal': 1, ...over,
        };

    test('não é JSON', () => rejects('isto não é json', 'JSON'));
    test('de outro app', () => rejects(jsonEncode({...good(), 'app': 'outro'}), 'não é um backup'));
    test('versão mais nova', () => rejects(jsonEncode({...good(), 'version': 99}), 'mais nova'));
    test('sem lista de lançamentos', () {
      final g = good()..remove('transactions');
      return rejects(jsonEncode(g), 'transactions');
    });
    test('data fora do formato', () => rejects(
        jsonEncode({...good(), 'transactions': [tx({'date': '01/03/2026'})]}), 'AAAA-MM-DD'));
    test('tipo desconhecido', () => rejects(
        jsonEncode({...good(), 'transactions': [tx({'type': 'xx'})]}), 'tipo'));
    test('valor que não é inteiro', () => rejects(
        jsonEncode({...good(), 'transactions': [tx({'amountCents': 1.5})]}), 'inteiro'));
    test('parcela maior que o total', () => rejects(
        jsonEncode({...good(), 'transactions': [tx({'installmentNo': 4, 'installmentTotal': 3})]}), 'parcela'));
    test('ids repetidos', () => rejects(
        jsonEncode({...good(), 'transactions': [tx(), tx()]}), 'repetido'));
    test('dia de cartão fora de 1 a 31', () => rejects(
        jsonEncode({...good(), 'cards': [{'id': 'c', 'name': 'x', 'closingDay': 40, 'dueDay': 5, 'color': 1}]}),
        '1 a 31'));
  });

  test('CSV: ordenado, com vírgula decimal e sem executar fórmulas', () async {
    await populate();
    final csv = await repo.exportCsv();
    final lines = const LineSplitter().convert(csv.replaceFirst('﻿', ''));
    expect(lines.first, 'data;tipo;valor;descricao;categoria;pagamento;parcela');
    expect(lines.length, 5); // cabeçalho + 4 lançamentos
    expect(lines.any((l) => l.contains("\"'=cmd \"\"x") && l.contains(';33,34;')),
        isTrue);
    expect(lines.any((l) => l.contains(';entrada;50,00;"Salário"')), isTrue);
    expect(lines.any((l) => l.endsWith(';1/3')), isTrue);
    final dates = lines.skip(1).map((l) => l.split(';').first).toList();
    expect(dates, [...dates]..sort());
  });

  test('backup leva as categorias próprias e rejeita tipo inválido', () async {
    await repo.addCategory('Pets', TxType.expense);
    await repo.addCategory('Freelas', TxType.income);
    final json = await repo.exportBackup();
    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = LedgerRepository(db2, clock: () => DateTime(2026, 3, 20));
    final sum = await repo2.restoreBackup(json);
    expect(sum.categories, 2);
    final l = await repo2.loadLedger();
    expect(l.customCategories.map((c) => '${c.name}:${c.type.code}').toList(), ['Freelas:in', 'Pets:out']);
    final m = jsonDecode(json) as Map<String, dynamic>;
    m['customCategories'] = [{'name': 'X', 'type': 'zz'}];
    expect(() => repo2.summarizeBackup(jsonEncode(m)), throwsA(anything));
    m.remove('customCategories'); // backup antigo
    expect(repo2.summarizeBackup(jsonEncode(m)).categories, 0);
  });

  test('backup leva contas, transferências e a conta de cada lançamento', () async {
    final a = await repo.addAccount('Poupança', openBalanceCents: 1234);
    await repo.addPurchase(date: '2026-03-03', type: TxType.income, amountCents: 3000, desc: 'y', cat: 'Extra', pay: payAccount, accountId: a);
    await repo.addTransfer(date: '2026-03-04', to: a, amountCents: 500);
    final card = await repo.addCard(name: 'C', closingDay: 10, dueDay: 20);
    await repo.payInvoice(cardId: card, dueDate: '2026-03-20', amountCents: 100, paidDate: '2026-03-18', accountId: a);
    final json = await repo.exportBackup();
    final before = await repo.loadLedger();

    final db2 = AppDatabase(NativeDatabase.memory());
    addTearDown(db2.close);
    final repo2 = LedgerRepository(db2, clock: () => DateTime(2026, 3, 20));
    final sum = await repo2.restoreBackup(json);
    expect((sum.accounts, sum.transfers), (1, 1));
    final after = await repo2.loadLedger();
    expect(after.accountBalance(a), before.accountBalance(a));
    expect(after.accountBalance(null), before.accountBalance(null));
    expect(after.balance(), before.balance());

    Map<String, dynamic> m() => jsonDecode(json) as Map<String, dynamic>;
    final bad1 = m();
    (bad1['transactions'] as List).first['accountId'] = 'fantasma';
    expect(() => repo2.summarizeBackup(jsonEncode(bad1)), throwsA(anything));
    final bad2 = m();
    (bad2['transfers'] as List).first['from'] = a; // origem = destino
    expect(() => repo2.summarizeBackup(jsonEncode(bad2)), throwsA(anything));
    final old = m()
      ..remove('accounts')
      ..remove('transfers')
      ..['transactions'] = [];
    old['payments'] = [];
    expect(repo2.summarizeBackup(jsonEncode(old)).accounts, 0);
  });
}
