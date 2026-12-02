import 'dart:async';

import 'package:caminho_financas/data/db.dart';
import 'package:caminho_financas/data/repository.dart';
import 'package:caminho_financas/domain/ledger.dart';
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

  Future<String> newCard([String name = 'Nubank']) =>
      repo.addCard(name: name, closingDay: 12, dueDay: 20);

  test('seed popula uma vez, sem cartões de exemplo', () async {
    await repo.seedIfEmpty();
    final a = await repo.loadLedger();
    expect(a.cards, isEmpty);
    expect(a.openBalanceCents, 230000);
    expect(a.tx, isNotEmpty);
    expect(a.tx.every((t) => t.pay == payAccount), isTrue);
    await repo.seedIfEmpty();
    expect((await repo.loadLedger()).tx.length, a.tx.length);
  });

  group('cartões', () {
    test('cria com fechamento, vencimento e cor; aparece no ledger', () async {
      await repo.seedIfEmpty();
      final id = await repo.addCard(
          name: '  Meu Banco  ', closingDay: 25, dueDay: 5, color: cardColors[2]);
      final c = (await repo.loadLedger()).cards.single;
      expect((c.id, c.name, c.closingDay, c.dueDay, c.color),
          (id, 'Meu Banco', 25, 5, cardColors[2]));
    });

    test('valida nome, fechamento 1..31 e vencimento 1..31', () async {
      expect(() => repo.addCard(name: '', closingDay: 10, dueDay: 20), throwsArgumentError);
      expect(() => repo.addCard(name: 'X', closingDay: 32, dueDay: 20), throwsArgumentError);
      expect(() => repo.addCard(name: 'X', closingDay: 0, dueDay: 20), throwsArgumentError);
      expect(() => repo.addCard(name: 'X', closingDay: 10, dueDay: 32), throwsArgumentError);
      expect(() => repo.addCard(name: 'X', closingDay: 10, dueDay: 0), throwsArgumentError);
      await repo.addCard(name: 'X', closingDay: 31, dueDay: 31); // limites valem
    });

    test('nome repetido (sem ligar para maiúsculas) é recusado', () async {
      await newCard('Nubank');
      expect(() => newCard('nubank'), throwsArgumentError);
    });

    test('edita sem conflitar consigo mesmo', () async {
      final id = await newCard('Nubank');
      await repo.updateCard(id,
          name: 'Nubank', closingDay: 15, dueDay: 22, color: cardColors[1]);
      final c = (await repo.loadLedger()).cards.single;
      expect((c.closingDay, c.dueDay, c.color), (15, 22, cardColors[1]));
    });

    test('só apaga cartão sem compras', () async {
      final id = await newCard();
      await repo.addPurchase(
          date: '2026-03-10', type: TxType.expense, amountCents: 1000,
          desc: 'x', cat: 'Outros', pay: id);
      expect(await repo.deleteCard(id), isFalse);
      expect((await repo.loadLedger()).cards.length, 1);
      final vazio = await newCard('Outro');
      expect(await repo.deleteCard(vazio), isTrue);
    });
  });

  group('lançamentos', () {
    test('saída no cartão não muda o saldo; na conta muda', () async {
      await repo.seedIfEmpty();
      final id = await newCard();
      final before = (await repo.loadLedger()).balance();
      await repo.addTx(
          date: '2026-03-20', type: TxType.expense, amountCents: 1000,
          desc: 'x', cat: 'Outros', pay: id);
      expect((await repo.loadLedger()).balance(), before);
      await repo.addTx(
          date: '2026-03-20', type: TxType.expense, amountCents: 1000,
          desc: 'y', cat: 'Outros', pay: payAccount);
      expect((await repo.loadLedger()).balance(), before - 1000);
    });

    test('entrada sempre fica na conta e nunca é parcelada', () async {
      await repo.seedIfEmpty();
      final id = await newCard();
      await repo.addPurchase(
          date: '2026-03-20', type: TxType.income, amountCents: 500,
          desc: 'z', cat: 'Extra', pay: id, installments: 4);
      final l = await repo.loadLedger();
      final z = l.tx.where((t) => t.desc == 'z').toList();
      expect(z.length, 1);
      expect(z.single.pay, payAccount);
    });

    test('compra parcelada: uma parcela por mês, soma exata, mesmo grupo', () async {
      final id = await newCard();
      await repo.addPurchase(
          date: '2026-01-31', type: TxType.expense, amountCents: 100000,
          desc: 'Notebook', cat: 'Compras online', pay: id, installments: 3);
      final tx = (await repo.loadLedger())
          .tx
          .where((t) => t.desc == 'Notebook')
          .toList()
        ..sort((a, b) => a.installmentNo.compareTo(b.installmentNo));
      expect(tx.map((t) => t.date), ['2026-01-31', '2026-02-28', '2026-03-31']);
      expect(tx.map((t) => t.amountCents), [33334, 33333, 33333]);
      expect(tx.map((t) => '${t.installmentNo}/${t.installmentTotal}'),
          ['1/3', '2/3', '3/3']);
      expect(tx.map((t) => t.groupId).toSet().length, 1);
      expect(tx.first.groupId, isNotNull);
    });

    test('à vista no cartão: 1 lançamento sem grupo', () async {
      final id = await newCard();
      await repo.addPurchase(
          date: '2026-03-10', type: TxType.expense, amountCents: 5000,
          desc: 'x', cat: 'Outros', pay: id);
      final t = (await repo.loadLedger()).tx.single;
      expect((t.installmentNo, t.installmentTotal, t.groupId), (1, 1, null));
    });

    test('parcelas com pagamento na conta ficam à vista', () async {
      await repo.addPurchase(
          date: '2026-03-10', type: TxType.expense, amountCents: 5000,
          desc: 'x', cat: 'Outros', pay: payAccount, installments: 5);
      expect((await repo.loadLedger()).tx.length, 1);
    });

    test('recusa parcelas fora de 1..24 e valor não positivo, sem gravar nada', () async {
      final id = await newCard();
      Future<void> go(int cents, int n) => repo.addPurchase(
          date: '2026-03-10', type: TxType.expense, amountCents: cents,
          desc: 'x', cat: 'Outros', pay: id, installments: n);
      expect(() => go(1000, 0), throwsArgumentError);
      expect(() => go(1000, 25), throwsArgumentError);
      expect(() => go(0, 2), throwsArgumentError);
      expect((await repo.loadLedger()).tx, isEmpty);
    });
  });

  test('setOpenBalance cria e atualiza o saldo inicial', () async {
    expect((await repo.loadLedger()).openBalanceCents, 0);
    await repo.setOpenBalance(12345);
    expect((await repo.loadLedger()).openBalanceCents, 12345);
    await repo.setOpenBalance(-500); // conta no vermelho
    expect((await repo.loadLedger()).openBalanceCents, -500);
  });

  test('clearAll apaga lançamentos, cartões e saldo; depois pode recarregar o exemplo', () async {
    await repo.seedIfEmpty();
    await newCard();
    await repo.clearAll();
    final l = await repo.loadLedger();
    expect(l.tx, isEmpty);
    expect(l.cards, isEmpty);
    expect(l.openBalanceCents, 0);
    await repo.resetToSeed();
    expect((await repo.loadLedger()).tx, isNotEmpty);
  });

  group('editar e apagar', () {
    Future<String> card() => newCard();
    Future<void> buy(String pay, {int inst = 1, int cents = 60000, String date = '2026-03-10'}) =>
        repo.addPurchase(date: date, type: TxType.expense, amountCents: cents,
            desc: 'Notebook', cat: 'Compras online', pay: pay, installments: inst);

    test('apaga só uma parcela', () async {
      final id = await card();
      await buy(id, inst: 3);
      final l = await repo.loadLedger();
      await repo.deleteTxById(l.tx.firstWhere((t) => t.installmentNo == 2).id);
      final after = (await repo.loadLedger()).tx;
      expect(after.map((t) => t.installmentNo), [1, 3]);
      expect((await repo.loadLedger()).purchaseOf(after.first).complete, isFalse);
    });

    test('apaga a compra inteira e deixa as outras', () async {
      final id = await card();
      await buy(id, inst: 3);
      await buy(id, cents: 1000);
      var l = await repo.loadLedger();
      await repo.deletePurchase(l.purchaseOf(l.tx.firstWhere((t) => t.installmentTotal == 3)));
      l = await repo.loadLedger();
      expect(l.tx.length, 1);
      expect(l.tx.single.amountCents, 1000);
    });

    test('apagar a única compra deixa o cartão livre para ser apagado', () async {
      final id = await card();
      await buy(id, cents: 1000);
      final l = await repo.loadLedger();
      expect(await repo.deleteCard(id), isFalse);
      await repo.deletePurchase(l.purchaseOf(l.tx.single));
      expect(await repo.deleteCard(id), isTrue);
    });

    test('edita um lançamento simples (valor, categoria, pagamento)', () async {
      final id = await card();
      await buy(payAccount, cents: 5000);
      final l = await repo.loadLedger();
      await repo.replacePurchase(l.purchaseOf(l.tx.single),
          date: '2026-03-11', type: TxType.expense, amountCents: 7000,
          desc: 'Editado', cat: 'Lazer', pay: id);
      final t = (await repo.loadLedger()).tx.single;
      expect((t.amountCents, t.cat, t.pay, t.date, t.desc), (7000, 'Lazer', id, '2026-03-11', 'Editado'));
    });

    test('edita compra parcelada: refaz as parcelas com o novo total e nº de parcelas', () async {
      final id = await card();
      await buy(id, inst: 3, cents: 60000);
      var l = await repo.loadLedger();
      await repo.replacePurchase(l.purchaseOf(l.tx.first),
          date: '2026-03-10', type: TxType.expense, amountCents: 100000,
          desc: 'Notebook', cat: 'Compras online', pay: id, installments: 4);
      l = await repo.loadLedger();
      final parts = l.tx.toList()..sort((a, b) => a.installmentNo.compareTo(b.installmentNo));
      expect(parts.length, 4);
      expect(parts.map((t) => t.amountCents), [25000, 25000, 25000, 25000]);
      expect(parts.map((t) => t.date), ['2026-03-10', '2026-04-10', '2026-05-10', '2026-06-10']);
      expect(parts.map((t) => t.groupId).toSet().length, 1);
    });

    test('mudar de cartão para conta vira lançamento à vista', () async {
      final id = await card();
      await buy(id, inst: 3);
      var l = await repo.loadLedger();
      await repo.replacePurchase(l.purchaseOf(l.tx.first),
          date: '2026-03-10', type: TxType.expense, amountCents: 60000,
          desc: 'Notebook', cat: 'Compras online', pay: payAccount, installments: 5);
      l = await repo.loadLedger();
      expect(l.tx.length, 1);
      expect(l.tx.single.installmentTotal, 1);
    });

    test('edição inválida não apaga a compra original (tudo ou nada)', () async {
      final id = await card();
      await buy(id, inst: 3);
      var l = await repo.loadLedger();
      final p = l.purchaseOf(l.tx.first);
      expect(
          () => repo.replacePurchase(p,
              date: '2026-03-10', type: TxType.expense, amountCents: 0,
              desc: 'x', cat: 'Outros', pay: id),
          throwsArgumentError);
      expect(
          () => repo.replacePurchase(p,
              date: '2026-03-10', type: TxType.expense, amountCents: 100,
              desc: 'x', cat: 'Outros', pay: id, installments: 99),
          throwsArgumentError);
      l = await repo.loadLedger();
      expect(l.tx.length, 3);
      expect(l.tx.fold<int>(0, (s, t) => s + t.amountCents), 60000);
    });

    test('o saldo reflete a edição de uma saída na conta', () async {
      await repo.setOpenBalance(100000);
      await buy(payAccount, cents: 30000);
      var l = await repo.loadLedger();
      expect(l.balance(), 70000);
      await repo.replacePurchase(l.purchaseOf(l.tx.single),
          date: '2026-03-10', type: TxType.expense, amountCents: 10000,
          desc: 'x', cat: 'Outros', pay: payAccount);
      expect((await repo.loadLedger()).balance(), 90000);
      l = await repo.loadLedger();
      await repo.deletePurchase(l.purchaseOf(l.tx.single));
      expect((await repo.loadLedger()).balance(), 100000);
    });
  });

  group('servidor de IA', () {
    test('começa desligado; salvar liga; limpar desliga', () async {
      expect(await repo.loadAiConfig(), isNull);
      await repo.saveAiConfig(' https://meu.workers.dev ', ' segredo ');
      final c = (await repo.loadAiConfig())!;
      expect((c.url, c.token), ('https://meu.workers.dev', 'segredo'));
      await repo.clearAiConfig();
      expect(await repo.loadAiConfig(), isNull);
    });

    test('recusa endereço inválido sem gravar nada', () async {
      expect(() => repo.saveAiConfig('http://exemplo.com', 'x'), throwsArgumentError);
      expect(() => repo.saveAiConfig('', 'x'), throwsArgumentError);
      expect(await repo.loadAiConfig(), isNull);
    });

    test('token é opcional', () async {
      await repo.saveAiConfig('https://a.dev', '');
      expect((await repo.loadAiConfig())!.token, '');
    });

    test('salvar a IA não mexe no saldo, e ajustar o saldo não apaga a IA', () async {
      await repo.setOpenBalance(5000);
      await repo.saveAiConfig('https://a.dev', 't');
      expect((await repo.loadLedger()).openBalanceCents, 5000);
      await repo.setOpenBalance(7000);
      expect((await repo.loadAiConfig())!.url, 'https://a.dev');
    });

    test('apagar todos os dados zera o saldo mas MANTÉM o servidor de IA', () async {
      await repo.seedIfEmpty();
      await repo.saveAiConfig('https://a.dev', 't');
      await repo.clearAll();
      final l = await repo.loadLedger();
      expect(l.tx, isEmpty);
      expect(l.openBalanceCents, 0);
      expect((await repo.loadAiConfig())!.url, 'https://a.dev');
    });

    test('carregar o exemplo também mantém o servidor de IA', () async {
      await repo.saveAiConfig('https://a.dev', 't');
      await repo.resetToSeed();
      expect((await repo.loadLedger()).openBalanceCents, 230000);
      expect((await repo.loadAiConfig())!.url, 'https://a.dev');
    });

    test('o ledger traz a configuração de IA (e a mudança chega pelo mesmo fluxo)', () async {
      expect((await repo.loadLedger()).ai, isNull);
      await repo.saveAiConfig('https://a.dev', 't');
      expect((await repo.loadLedger()).ai!.url, 'https://a.dev');
      expect((await repo.watchLedger().first).ai!.token, 't');
    });
  });

  test('migração v2 → v3 acrescenta as colunas da IA e preserva o saldo', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
          'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
          'group_id TEXT)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
          'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0)');
      raw.execute('INSERT INTO settings VALUES (1, 9900)');
      raw.execute('PRAGMA user_version = 2');
    }));
    addTearDown(old.close);
    final r = LedgerRepository(old);
    expect((await r.loadLedger()).openBalanceCents, 9900);
    expect(await r.loadAiConfig(), isNull);
    await r.saveAiConfig('https://a.dev', 't');
    expect((await r.loadAiConfig())!.url, 'https://a.dev');
    expect((await r.loadLedger()).openBalanceCents, 9900);
  });

  group('baixa de fatura', () {
    test('registra, aparece no ledger e abate o saldo; desfazer devolve', () async {
      await repo.setOpenBalance(100000);
      final c = await newCard();
      final id = await repo.payInvoice(
          cardId: c, dueDate: '2026-03-20', amountCents: 15000, paidDate: '2026-03-18');
      var l = await repo.loadLedger();
      expect(l.payments.single.amountCents, 15000);
      expect((l.payments.single.cardId, l.payments.single.dueDate), (c, '2026-03-20'));
      expect(l.balance(), 85000);
      await repo.deleteInvoicePayment(id);
      l = await repo.loadLedger();
      expect(l.payments, isEmpty);
      expect(l.balance(), 100000);
    });

    test('pago com dinheiro em mãos não mexe no saldo da conta', () async {
      await repo.setOpenBalance(100000);
      final c = await newCard();
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 15000,
          paidDate: '2026-03-18', source: payCash);
      expect((await repo.loadLedger()).balance(), 100000);
    });

    test('valida valor, origem, datas e cartão; nada é gravado nos erros', () async {
      final c = await newCard();
      Future<int> go({String card = '', int cents = 100, String due = '2026-03-20', String paid = '2026-03-18', String src = payAccount}) =>
          repo.payInvoice(cardId: card.isEmpty ? c : card, dueDate: due, amountCents: cents, paidDate: paid, source: src);
      expect(() => go(cents: 0), throwsArgumentError);
      expect(() => go(cents: -5), throwsArgumentError);
      expect(() => go(src: 'pix'), throwsArgumentError);
      expect(() => go(due: '20/03/2026'), throwsArgumentError);
      expect(() => go(paid: ''), throwsArgumentError);
      expect(() => go(card: 'nao-existe'), throwsArgumentError);
      expect((await repo.loadLedger()).payments, isEmpty);
    });

    test('pagamentos parciais da mesma fatura somam', () async {
      final c = await newCard();
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 6000, paidDate: '2026-03-10');
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 9000, paidDate: '2026-03-18');
      final l = await repo.loadLedger();
      expect(l.paidOf(l.cards.single, Ledger.cycleOf(l.cards.single, DateTime(2026, 3, 5))), 15000);
    });

    test('apagar o cartão leva os pagamentos junto; cartão com compras não apaga', () async {
      final c = await newCard();
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 1000, paidDate: '2026-03-10');
      expect(await repo.deleteCard(c), isTrue);
      expect((await repo.loadLedger()).payments, isEmpty);
    });

    test('apagar todos os dados apaga os pagamentos e reinicia o acompanhamento', () async {
      final c = await newCard();
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 1000, paidDate: '2026-03-10');
      await repo.clearAll();
      final l = await repo.loadLedger();
      expect(l.payments, isEmpty);
      expect(l.trackedFrom, '2026-03-20'); // hoje (relógio do teste)
    });

    test('o acompanhamento começa no primeiro uso e não muda depois', () async {
      expect((await repo.loadLedger()).trackedFrom, '2026-03-20');
      final later = LedgerRepository(db, clock: () => DateTime(2026, 6, 1));
      expect((await later.loadLedger()).trackedFrom, '2026-03-20'); // continua o primeiro
    });

    test('watchLedger emite quando um pagamento é registrado', () async {
      final c = await newCard();
      final it = StreamIterator(repo.watchLedger());
      await it.moveNext();
      expect(it.current.payments, isEmpty);
      await repo.payInvoice(cardId: c, dueDate: '2026-03-20', amountCents: 500, paidDate: '2026-03-10');
      while (await it.moveNext()) {
        if (it.current.payments.isNotEmpty) break;
      }
      expect(it.current.payments.single.amountCents, 500);
      await it.cancel();
    });
  });

  group('débito pelo cartão e dinheiro', () {
    test('débito guarda o cartão e sai do saldo', () async {
      await repo.setOpenBalance(10000);
      final c = await newCard();
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 3000,
          desc: 'x', cat: 'Outros', pay: payAccount, viaCard: c);
      final l = await repo.loadLedger();
      expect((l.tx.single.pay, l.tx.single.viaCard), (payAccount, c));
      expect(l.balance(), 7000);
      expect(l.invoiceOf(l.cards.single, Ledger.cycleOf(l.cards.single, DateTime(2026, 3, 10))), 0);
    });

    test('débito nunca parcela, mesmo pedindo 5x', () async {
      final c = await newCard();
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 3000,
          desc: 'x', cat: 'Outros', pay: payAccount, viaCard: c, installments: 5);
      expect((await repo.loadLedger()).tx.length, 1);
    });

    test('dinheiro não parcela, não mexe no saldo e guarda pay = cash', () async {
      await repo.setOpenBalance(10000);
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 3000,
          desc: 'x', cat: 'Outros', pay: payCash, installments: 4);
      final l = await repo.loadLedger();
      expect((l.tx.length, l.tx.single.pay), (1, payCash));
      expect(l.balance(), 10000);
    });

    test('cartão desconhecido no débito é recusado; no crédito/dinheiro/entrada o cartão de débito é ignorado', () async {
      expect(() => repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payAccount, viaCard: 'fantasma'), throwsArgumentError);
      final c = await newCard();
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 100,
          desc: 'dinheiro', cat: 'Outros', pay: payCash, viaCard: c);
      await repo.addPurchase(date: '2026-03-10', type: TxType.income, amountCents: 100,
          desc: 'entrada', cat: 'Extra', pay: payAccount, viaCard: c);
      final l = await repo.loadLedger();
      expect(l.tx.every((t) => t.viaCard == null), isTrue);
    });

    test('cartão usado no débito não pode ser apagado', () async {
      final c = await newCard();
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payAccount, viaCard: c);
      expect(await repo.deleteCard(c), isFalse);
    });

    test('editar mantém o cartão do débito e permite trocar a forma de pagamento', () async {
      final c = await newCard();
      await repo.addPurchase(date: '2026-03-10', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payAccount, viaCard: c);
      var l = await repo.loadLedger();
      final ref = l.purchaseOf(l.tx.single);
      expect(ref.viaCard, c);
      await repo.replacePurchase(ref, date: '2026-03-10', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payCash);
      l = await repo.loadLedger();
      expect((l.tx.single.pay, l.tx.single.viaCard), (payCash, null));
    });
  });

  test('migração v3 → v4 cria a tabela de pagamentos e as colunas novas, sem perder dados', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
          'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
          'group_id TEXT)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
          'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0, phrase_url TEXT, phrase_token TEXT)');
      raw.execute("INSERT INTO cards (id,name,closing_day,due_day) VALUES ('c1','Cartão',10,17)");
      raw.execute("INSERT INTO transactions (date,type,amount_cents,description,category,pay) "
          "VALUES ('2026-03-01','out',777,'Antigo','Outros','c1')");
      raw.execute("INSERT INTO settings VALUES (1, 4200, 'https://a.dev', 't')");
      raw.execute('PRAGMA user_version = 3');
    }));
    addTearDown(old.close);
    final r = LedgerRepository(old, clock: () => DateTime(2026, 3, 20));
    var l = await r.loadLedger();
    expect(l.tx.single.amountCents, 777);
    expect(l.tx.single.viaCard, isNull);
    expect(l.openBalanceCents, 4200);
    expect(l.ai!.url, 'https://a.dev'); // IA preservada
    expect(l.payments, isEmpty);
    expect(l.trackedFrom, '2026-03-20'); // começa a acompanhar a partir do 1º uso
    await r.payInvoice(cardId: 'c1', dueDate: '2026-03-17', amountCents: 100, paidDate: '2026-03-16');
    l = await r.loadLedger();
    expect(l.payments.length, 1);
    expect(l.balance(), 4100);
  });

  test('watchLedger emite após mudança', () async {
    await repo.seedIfEmpty();
    expect((await repo.watchLedger().first).tx, isNotEmpty);
  });

  test('migração v1 → v2 preserva dados e acrescenta colunas', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, '
          'name TEXT NOT NULL, closing_day INTEGER)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0)');
      raw.execute("INSERT INTO transactions (date,type,amount_cents,description,category,pay) "
          "VALUES ('2026-03-01','out',1234,'Antigo','Outros','c1')");
      raw.execute("INSERT INTO cards (id,name,closing_day) VALUES ('c1','Velho',10)");
      raw.execute('INSERT INTO settings VALUES (1, 5000)');
      raw.execute('PRAGMA user_version = 1');
    }));
    addTearDown(old.close);
    final l = await LedgerRepository(old).loadLedger();
    expect(l.tx.single.amountCents, 1234);
    expect((l.tx.single.installmentNo, l.tx.single.installmentTotal), (1, 1));
    expect(l.cards.single.name, 'Velho');
    expect(l.cards.single.closingDay, 10);
    expect(l.cards.single.dueDay, isNull); // vira pendência
    expect(l.openBalanceCents, 5000);
  });

  group('recorrentes', () {
    Future<LedgerRepository> at(DateTime d) async => LedgerRepository(db, clock: () => d);

    test('cria o primeiro lançamento na hora e a regra', () async {
      await repo.addRecurring(
          date: '2026-03-05', type: TxType.expense, amountCents: 150000,
          desc: 'Aluguel', cat: 'Moradia', pay: payAccount);
      final l = await repo.loadLedger();
      expect(l.tx.single.recurrenceId, l.recurrences.single.id);
      expect(l.recurrences.single.day, 5);
      expect(l.recurrences.single.lastMonth, '2026-03');
      expect(await repo.applyRecurrences(), 0); // nada em dia
    });

    test('gera os meses que passaram e não repete', () async {
      await repo.addRecurring(
          date: '2026-01-10', type: TxType.expense, amountCents: 3990,
          desc: 'Assinatura', cat: 'Lazer', pay: payAccount);
      // hoje é 20/03: faltam fev e mar
      expect(await repo.applyRecurrences(), 2);
      expect(await repo.applyRecurrences(), 0);
      final l = await repo.loadLedger();
      expect(l.tx.map((t) => t.date).toList(), ['2026-01-10', '2026-02-10', '2026-03-10']);
      expect(l.tx.every((t) => t.amountCents == 3990 && t.desc == 'Assinatura'), isTrue);
      // abrindo só em junho, completa até junho
      final later = await at(DateTime(2026, 6, 9));
      expect(await later.applyRecurrences(), 2); // abr e mai (10/06 ainda não chegou)
    });

    test('lançamento apagado não volta', () async {
      await repo.addRecurring(
          date: '2026-02-10', type: TxType.expense, amountCents: 1000,
          desc: 'x', cat: 'Outros', pay: payAccount);
      await repo.applyRecurrences();
      final mar = (await repo.loadLedger()).tx.firstWhere((t) => t.date == '2026-03-10');
      await repo.deleteTxById(mar.id);
      await repo.applyRecurrences();
      expect((await repo.loadLedger()).tx.where((t) => t.date == '2026-03-10'), isEmpty);
    });

    test('dia 31 cai no último dia dos meses curtos', () async {
      await repo.addRecurring(
          date: '2026-01-31', type: TxType.income, amountCents: 500000,
          desc: 'Salário', cat: 'Renda', pay: payAccount);
      await repo.applyRecurrences();
      final l = await repo.loadLedger();
      expect(l.tx.map((t) => t.date).toList(), ['2026-01-31', '2026-02-28']);
      expect(l.tx.every((t) => t.type == TxType.income && t.pay == payAccount), isTrue);
    });

    test('no cartão cai na fatura certa e cada mês gera um lançamento no crédito', () async {
      final card = await newCard(); // fecha 12, vence 20
      await repo.addRecurring(
          date: '2026-01-15', type: TxType.expense, amountCents: 5000,
          desc: 'Streaming', cat: 'Lazer', pay: card);
      await repo.applyRecurrences();
      final l = await repo.loadLedger();
      expect(l.tx.length, 3);
      expect(l.tx.every((t) => t.pay == card), isTrue);
      // comprado dia 15 (depois do fechamento 12) → vence no mês seguinte
      expect(l.effectiveDate(l.tx.first), '2026-02-20');
    });

    test('parar mantém o que já foi lançado e para de gerar', () async {
      await repo.addRecurring(
          date: '2026-02-10', type: TxType.expense, amountCents: 1000,
          desc: 'x', cat: 'Outros', pay: payAccount);
      await repo.applyRecurrences();
      final id = (await repo.loadLedger()).recurrences.single.id;
      await repo.stopRecurrence(id);
      final later = await at(DateTime(2026, 8, 1));
      expect(await later.applyRecurrences(), 0);
      final l = await repo.loadLedger();
      expect(l.recurrences, isEmpty);
      expect(l.tx.length, 2);
      expect(l.tx.every((t) => t.recurrenceId == null), isTrue);
    });

    test('cartão usado por uma regra não pode ser apagado', () async {
      final card = await newCard();
      await repo.addRecurring(
          date: '2026-03-15', type: TxType.expense, amountCents: 5000,
          desc: 'x', cat: 'Outros', pay: card);
      // apaga o lançamento, mas a regra ainda usa o cartão
      final tx = (await repo.loadLedger()).tx.single;
      await repo.deleteTxById(tx.id);
      expect(await repo.deleteCard(card), isFalse);
      await repo.stopRecurrence((await repo.loadLedger()).recurrences.single.id);
      expect(await repo.deleteCard(card), isTrue);
    });

    test('valor inválido não deixa regra órfã', () async {
      await expectLater(
          repo.addRecurring(
              date: '2026-03-05', type: TxType.expense, amountCents: 0,
              desc: 'x', cat: 'Outros', pay: payAccount),
          throwsArgumentError);
      expect((await repo.loadLedger()).recurrences, isEmpty);
    });

    test('apagar tudo e carregar exemplo removem as regras', () async {
      await repo.addRecurring(
          date: '2026-03-05', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payAccount);
      await repo.clearAll();
      expect((await repo.loadLedger()).recurrences, isEmpty);
      await repo.addRecurring(
          date: '2026-03-05', type: TxType.expense, amountCents: 100,
          desc: 'x', cat: 'Outros', pay: payAccount);
      await repo.resetToSeed();
      expect((await repo.loadLedger()).recurrences, isEmpty);
    });
  });

  test('migração v4 → v5 cria as recorrências e a coluna nova, sem perder dados', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
          'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
          'group_id TEXT, via_card TEXT)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
          'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0, phrase_url TEXT, phrase_token TEXT, tracked_from TEXT)');
      raw.execute('CREATE TABLE invoice_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'card_id TEXT NOT NULL, due_date TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          "paid_date TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'acc')");
      raw.execute("INSERT INTO transactions (date,type,amount_cents,description,category,pay) "
          "VALUES ('2026-03-01','out',555,'Antigo','Outros','acc')");
      raw.execute("INSERT INTO settings VALUES (1, 7000, NULL, NULL, '2026-01-01')");
      raw.execute('PRAGMA user_version = 4');
    }));
    addTearDown(old.close);
    final r = LedgerRepository(old, clock: () => DateTime(2026, 3, 20));
    var l = await r.loadLedger();
    expect(l.tx.single.amountCents, 555);
    expect(l.tx.single.recurrenceId, isNull);
    expect(l.openBalanceCents, 7000);
    expect(l.recurrences, isEmpty);
    await r.addRecurring(
        date: '2026-02-10', type: TxType.expense, amountCents: 100,
        desc: 'Novo', cat: 'Outros', pay: payAccount);
    expect(await r.applyRecurrences(), 1);
    l = await r.loadLedger();
    expect(l.tx.length, 3);
    expect(l.recurrences.single.desc, 'Novo');
  });

  test('lembretes: guarda a configuração e valida os dias', () async {
    var l = await repo.loadLedger();
    expect((l.reminders.on, l.reminders.daysBefore), (false, 2));
    await repo.setReminders(on: true, daysBefore: 5);
    l = await repo.loadLedger();
    expect((l.reminders.on, l.reminders.daysBefore), (true, 5));
    await expectLater(repo.setReminders(on: true, daysBefore: 9), throwsArgumentError);
    await repo.clearAll(); // a preferência do aparelho é mantida
    expect((await repo.loadLedger()).reminders.on, isTrue);
  });

  test('migração v5 → v6 acrescenta os lembretes desligados, sem perder dados', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
          'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
          'group_id TEXT, via_card TEXT, recurrence_id INTEGER)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
          'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0, phrase_url TEXT, phrase_token TEXT, tracked_from TEXT)');
      raw.execute('CREATE TABLE invoice_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'card_id TEXT NOT NULL, due_date TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          "paid_date TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'acc')");
      raw.execute('CREATE TABLE recurrences (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, '
          'amount_cents INTEGER NOT NULL, description TEXT NOT NULL, category TEXT NOT NULL, '
          'pay TEXT NOT NULL, via_card TEXT, day INTEGER NOT NULL, start_month TEXT NOT NULL, last_month TEXT NOT NULL)');
      raw.execute("INSERT INTO settings VALUES (1, 6000, NULL, NULL, '2026-01-01')");
      raw.execute('PRAGMA user_version = 5');
    }));
    addTearDown(old.close);
    final r = LedgerRepository(old, clock: () => DateTime(2026, 3, 20));
    var l = await r.loadLedger();
    expect(l.openBalanceCents, 6000);
    expect((l.reminders.on, l.reminders.daysBefore), (false, 2));
    await r.setReminders(on: true, daysBefore: 3);
    l = await r.loadLedger();
    expect((l.openBalanceCents, l.reminders.on, l.reminders.daysBefore), (6000, true, 3));
  });

  test('limite do cartão: salva, edita, remove e recusa valor inválido', () async {
    final id = await repo.addCard(name: 'Banco', closingDay: 10, dueDay: 17, limitCents: 500000);
    expect((await repo.loadLedger()).cards.single.limitCents, 500000);
    await repo.updateCard(id, name: 'Banco', closingDay: 10, dueDay: 17, color: 1, limitCents: 800000);
    expect((await repo.loadLedger()).cards.single.limitCents, 800000);
    await repo.updateCard(id, name: 'Banco', closingDay: 10, dueDay: 17, color: 1);
    expect((await repo.loadLedger()).cards.single.limitCents, isNull);
    await expectLater(
        repo.addCard(name: 'Outro', closingDay: 1, dueDay: 8, limitCents: 0), throwsArgumentError);
  });

  test('migração v6 → v7 acrescenta o limite do cartão, sem perder dados', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
          'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
          'group_id TEXT, via_card TEXT, recurrence_id INTEGER)');
      raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
          'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850)');
      raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
          'open_balance_cents INTEGER NOT NULL DEFAULT 0, phrase_url TEXT, phrase_token TEXT, tracked_from TEXT, '
          'reminders_on INTEGER NOT NULL DEFAULT 0, remind_days INTEGER NOT NULL DEFAULT 2)');
      raw.execute('CREATE TABLE invoice_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'card_id TEXT NOT NULL, due_date TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
          "paid_date TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'acc')");
      raw.execute('CREATE TABLE recurrences (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, '
          'amount_cents INTEGER NOT NULL, description TEXT NOT NULL, category TEXT NOT NULL, '
          'pay TEXT NOT NULL, via_card TEXT, day INTEGER NOT NULL, start_month TEXT NOT NULL, last_month TEXT NOT NULL)');
      raw.execute("INSERT INTO cards (id,name,closing_day,due_day) VALUES ('c1','Cartão',10,17)");
      raw.execute("INSERT INTO settings (id, open_balance_cents, tracked_from) VALUES (1, 100, '2026-01-01')");
      raw.execute('PRAGMA user_version = 6');
    }));
    addTearDown(old.close);
    final r = LedgerRepository(old, clock: () => DateTime(2026, 3, 20));
    var l = await r.loadLedger();
    expect(l.cards.single.name, 'Cartão');
    expect(l.cards.single.limitCents, isNull);
    await r.updateCard('c1', name: 'Cartão', closingDay: 10, dueDay: 17, color: 1, limitCents: 123456);
    l = await r.loadLedger();
    expect(l.cards.single.limitCents, 123456);
  });

  group('orçamento', () {
    test('define, atualiza e remove', () async {
      await repo.setBudget('Alimentação', 80000);
      expect((await repo.loadLedger()).budgets, {'Alimentação': 80000});
      await repo.setBudget('Alimentação', 90000);
      await repo.setBudget('Lazer', 20000);
      expect((await repo.loadLedger()).budgets, {'Alimentação': 90000, 'Lazer': 20000});
      await repo.setBudget('Lazer', null);
      await repo.setBudget('Alimentação', 0);
      expect((await repo.loadLedger()).budgets, isEmpty);
    });

    test('recusa categoria desconhecida e valor negativo', () async {
      await expectLater(repo.setBudget('Inexistente', 1000), throwsArgumentError);
      await expectLater(repo.setBudget('Salário', 1000), throwsArgumentError); // categoria de entrada
      await expectLater(repo.setBudget('Casa', -5), throwsArgumentError);
      expect((await repo.loadLedger()).budgets, isEmpty);
    });

    test('apagar tudo remove os orçamentos', () async {
      await repo.setBudget('Casa', 1000);
      await repo.clearAll();
      expect((await repo.loadLedger()).budgets, isEmpty);
    });

    test('migração v7 → v8 cria a tabela de orçamentos, sem perder dados', () async {
      final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
        raw.execute('CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'date TEXT NOT NULL, type TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
            'description TEXT NOT NULL, category TEXT NOT NULL, pay TEXT NOT NULL, '
            'installment_no INTEGER NOT NULL DEFAULT 1, installment_total INTEGER NOT NULL DEFAULT 1, '
            'group_id TEXT, via_card TEXT, recurrence_id INTEGER)');
        raw.execute('CREATE TABLE cards (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, '
            'closing_day INTEGER, due_day INTEGER, color INTEGER NOT NULL DEFAULT 4285636850, limit_cents INTEGER)');
        raw.execute('CREATE TABLE settings (id INTEGER NOT NULL PRIMARY KEY, '
            'open_balance_cents INTEGER NOT NULL DEFAULT 0, phrase_url TEXT, phrase_token TEXT, tracked_from TEXT, '
            'reminders_on INTEGER NOT NULL DEFAULT 0, remind_days INTEGER NOT NULL DEFAULT 2)');
        raw.execute('CREATE TABLE invoice_payments (id INTEGER PRIMARY KEY AUTOINCREMENT, '
            'card_id TEXT NOT NULL, due_date TEXT NOT NULL, amount_cents INTEGER NOT NULL, '
            "paid_date TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'acc')");
        raw.execute('CREATE TABLE recurrences (id INTEGER PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, '
            'amount_cents INTEGER NOT NULL, description TEXT NOT NULL, category TEXT NOT NULL, '
            'pay TEXT NOT NULL, via_card TEXT, day INTEGER NOT NULL, start_month TEXT NOT NULL, last_month TEXT NOT NULL)');
        raw.execute("INSERT INTO settings (id, open_balance_cents, tracked_from) VALUES (1, 321, '2026-01-01')");
        raw.execute('PRAGMA user_version = 7');
      }));
      addTearDown(old.close);
      final r = LedgerRepository(old, clock: () => DateTime(2026, 3, 20));
      expect((await r.loadLedger()).openBalanceCents, 321);
      await r.setBudget('Casa', 5000);
      expect((await r.loadLedger()).budgets, {'Casa': 5000});
    });
  });

  group('editar recorrente', () {
    Future<int> rule({TxType type = TxType.expense, String pay = payAccount}) async {
      await repo.addRecurring(
          date: '2026-03-05', type: type, amountCents: 150000,
          desc: 'Aluguel', cat: 'Casa', pay: pay);
      return (await repo.loadLedger()).recurrences.single.id;
    }

    test('muda valor, nome, categoria e dia; só vale para os próximos', () async {
      final id = await rule();
      await repo.updateRecurrence(id,
          amountCents: 160000, desc: 'Aluguel novo', cat: 'Serviços', pay: payCash, day: 10);
      var l = await repo.loadLedger();
      final r = l.recurrences.single;
      expect((r.amountCents, r.desc, r.cat, r.pay, r.day), (160000, 'Aluguel novo', 'Serviços', payCash, 10));
      // o lançamento que já existia não muda
      expect((l.tx.single.amountCents, l.tx.single.desc, l.tx.single.date), (150000, 'Aluguel', '2026-03-05'));
      // o próximo mês sai com os dados novos
      final later = LedgerRepository(db, clock: () => DateTime(2026, 4, 12));
      expect(await later.applyRecurrences(), 1);
      l = await later.loadLedger();
      final apr = l.tx.firstWhere((t) => t.date.startsWith('2026-04'));
      expect((apr.amountCents, apr.desc, apr.cat, apr.pay, apr.date), (160000, 'Aluguel novo', 'Serviços', payCash, '2026-04-10'));
    });

    test('pode passar para um cartão que existe, e recusa um que não existe', () async {
      final id = await rule();
      final card = await newCard();
      await repo.updateRecurrence(id, amountCents: 100, desc: 'x', cat: 'Casa', pay: card, day: 5);
      expect((await repo.loadLedger()).recurrences.single.pay, card);
      await expectLater(
          repo.updateRecurrence(id, amountCents: 100, desc: 'x', cat: 'Casa', pay: 'fantasma', day: 5),
          throwsArgumentError);
    });

    test('entrada continua na conta, mesmo que peçam outro pagamento', () async {
      final id = await rule(type: TxType.income);
      await repo.updateRecurrence(id, amountCents: 100, desc: 'Salário', cat: 'Salário', pay: payCash, day: 5);
      expect((await repo.loadLedger()).recurrences.single.pay, payAccount);
    });

    test('valida valor, dia, nome e categoria', () async {
      final id = await rule();
      Future<void> bad({int cents = 100, int day = 5, String desc = 'x', String cat = 'Casa'}) => expectLater(
          repo.updateRecurrence(id, amountCents: cents, desc: desc, cat: cat, pay: payAccount, day: day),
          throwsArgumentError);
      await bad(cents: 0);
      await bad(day: 0);
      await bad(day: 32);
      await bad(desc: '  ');
      await bad(cat: '');
      expect((await repo.loadLedger()).recurrences.single.amountCents, 150000); // nada mudou
    });

    test('regra que não existe mais dá erro', () async {
      await expectLater(
          repo.updateRecurrence(999, amountCents: 100, desc: 'x', cat: 'Casa', pay: payAccount, day: 5),
          throwsArgumentError);
    });
  });

  group('categorias próprias', () {
    test('cria, ordena com Outros por último e rejeita repetidas/vazias', () async {
      await repo.addCategory('  Pets  ', TxType.expense);
      await repo.addCategory('Freelas', TxType.income);
      final l = await repo.loadLedger();
      expect(l.customCategories.map((c) => c.name).toList(), ['Freelas', 'Pets']);
      expect(l.expenseCats.map((c) => c.name), contains('Pets'));
      expect(l.expenseCats.last.name, 'Outros');
      expect(l.incomeCats.last.name, 'Freelas');
      for (final bad in ['', '   ', 'pets', 'ALIMENTAÇÃO', 'salário', 'x' * 25]) {
        expect(() => repo.addCategory(bad, TxType.expense), throwsArgumentError, reason: bad);
      }
    });

    test('permite orçamento e a cor é estável', () async {
      await repo.addCategory('Pets', TxType.expense);
      await repo.setBudget('Pets', 10000);
      expect((await repo.loadLedger()).budgets, {'Pets': 10000});
      expect(categoryColor('Pets'), categoryColor('Pets'));
      expect(() => repo.setBudget('Inexistente', 1), throwsArgumentError);
    });

    test('apagar move lançamentos e recorrências e remove o orçamento', () async {
      await repo.addCategory('Pets', TxType.expense);
      await repo.addCategory('Freelas', TxType.income);
      await repo.setBudget('Pets', 10000);
      await repo.addTx(date: '2026-03-02', type: TxType.expense, amountCents: 500, desc: 'Ração', cat: 'Pets', pay: payAccount);
      await repo.addTx(date: '2026-03-03', type: TxType.income, amountCents: 900, desc: 'Site', cat: 'Freelas', pay: payAccount);
      await repo.addRecurring(date: '2026-03-04', type: TxType.expense, amountCents: 100, desc: 'Plano', cat: 'Pets', pay: payAccount);
      await repo.deleteCategory('Pets');
      await repo.deleteCategory('Freelas');
      final l = await repo.loadLedger();
      expect(l.customCategories, isEmpty);
      expect(l.budgets, isEmpty);
      expect(l.tx.firstWhere((t) => t.desc == 'Ração').cat, 'Outros');
      expect(l.tx.firstWhere((t) => t.desc == 'Site').cat, 'Extra');
      expect(l.recurrences.single.cat, 'Outros');
      expect(() => repo.deleteCategory('Pets'), throwsArgumentError);
    });

    test('clearAll apaga as categorias próprias', () async {
      await repo.addCategory('Pets', TxType.expense);
      await repo.clearAll();
      expect((await repo.loadLedger()).customCategories, isEmpty);
    });
  });

  group('contas', () {
    test('saldo por conta, total e transferências que não mudam o total', () async {
      await repo.setOpenBalance(100000);
      final poup = await repo.addAccount('Poupança', openBalanceCents: 50000);
      expect((await repo.loadLedger()).balance(), 150000);

      await repo.addTx(date: '2026-03-02', type: TxType.income, amountCents: 20000, desc: 'x', cat: 'Extra', pay: payAccount);
      await repo.addPurchase(date: '2026-03-03', type: TxType.income, amountCents: 30000, desc: 'y', cat: 'Extra', pay: payAccount, accountId: poup);
      await repo.addPurchase(date: '2026-03-04', type: TxType.expense, amountCents: 5000, desc: 'z', cat: 'Outros', pay: payAccount, accountId: poup);
      // crédito e dinheiro não pertencem a conta nenhuma
      await repo.addPurchase(date: '2026-03-05', type: TxType.expense, amountCents: 700, desc: 'din', cat: 'Outros', pay: payCash, accountId: poup);
      var l = await repo.loadLedger();
      expect(l.tx.firstWhere((t) => t.desc == 'din').accountId, isNull);
      expect(l.accountBalance(null), 120000);
      expect(l.accountBalance(poup), 75000);
      expect(l.balance(), 195000);

      await repo.addTransfer(date: '2026-03-06', from: null, to: poup, amountCents: 10000);
      l = await repo.loadLedger();
      expect(l.accountBalance(null), 110000);
      expect(l.accountBalance(poup), 85000);
      expect(l.balance(), 195000);

      await repo.deleteTransfer(l.transfers.single.id);
      expect((await repo.loadLedger()).accountBalance(poup), 75000);
    });

    test('fatura paga por uma conta tira dela', () async {
      final poup = await repo.addAccount('Poupança', openBalanceCents: 50000);
      final card = await newCard();
      await repo.payInvoice(cardId: card, dueDate: '2026-03-20', amountCents: 8000, paidDate: '2026-03-18', accountId: poup);
      final l = await repo.loadLedger();
      expect(l.accountBalance(poup), 42000);
      expect(l.accountBalance(null), 0);
    });

    test('validações', () async {
      await repo.addAccount('Poupança');
      for (final bad in ['', '  ', 'poupança', 'Conta principal', 'x' * 31]) {
        expect(() => repo.addAccount(bad), throwsArgumentError, reason: bad);
      }
      expect(() => repo.addTransfer(date: '2026-03-01', from: null, to: null, amountCents: 1), throwsArgumentError);
      expect(() => repo.addTransfer(date: '2026-03-01', from: null, to: 'nope', amountCents: 1), throwsArgumentError);
      expect(() => repo.addTransfer(date: '2026-03-01', from: null, to: null, amountCents: 0), throwsArgumentError);
      expect(() => repo.addPurchase(date: '2026-03-01', type: TxType.income, amountCents: 1, desc: 'a', cat: 'Extra', pay: payAccount, accountId: 'nope'),
          throwsArgumentError);
    });

    test('só apaga conta sem movimentações', () async {
      final a = await repo.addAccount('A');
      final b = await repo.addAccount('B');
      await repo.addPurchase(date: '2026-03-01', type: TxType.income, amountCents: 100, desc: 'a', cat: 'Extra', pay: payAccount, accountId: a);
      expect(() => repo.deleteAccount(a), throwsArgumentError);
      await repo.deleteAccount(b);
      expect((await repo.loadLedger()).accounts.map((x) => x.id), [a]);
    });

    test('recorrência e edição levam a conta', () async {
      final a = await repo.addAccount('A', openBalanceCents: 0);
      await repo.addRecurring(date: '2026-02-10', type: TxType.income, amountCents: 1000, desc: 'Salário', cat: 'Salário', pay: payAccount, accountId: a);
      await repo.applyRecurrences();
      var l = await repo.loadLedger();
      expect(l.tx.every((t) => t.accountId == a), isTrue);
      expect(l.tx.length, greaterThan(1));
      final p = l.purchaseOf(l.tx.first);
      await repo.replacePurchase(p, date: p.date, type: p.type, amountCents: 1500, desc: 'S', cat: 'Salário', pay: payAccount, accountId: null);
      l = await repo.loadLedger();
      expect(l.tx.firstWhere((t) => t.desc == 'S').accountId, isNull);
    });

    test('clearAll apaga contas e transferências', () async {
      final a = await repo.addAccount('A');
      await repo.addTransfer(date: '2026-03-01', to: a, amountCents: 5);
      await repo.clearAll();
      final l = await repo.loadLedger();
      expect(l.accounts, isEmpty);
      expect(l.transfers, isEmpty);
    });
  });
}
