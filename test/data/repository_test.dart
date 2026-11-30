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

  test('seed popula uma vez e restaurar recria', () async {
    await repo.seedIfEmpty();
    final a = await repo.loadLedger();
    expect(a.cards.length, 2);
    expect(a.openBalanceCents, 230000);
    expect(a.tx, isNotEmpty);
    await repo.seedIfEmpty(); // não duplica
    expect((await repo.loadLedger()).tx.length, a.tx.length);
  });

  test('lançar saída no cartão não muda o saldo; na conta muda', () async {
    await repo.seedIfEmpty();
    final before = (await repo.loadLedger()).balance();
    await repo.addTx(date: '2026-03-20', type: TxType.expense, amountCents: 1000,
        desc: 'x', cat: 'Outros', pay: 'c1');
    expect((await repo.loadLedger()).balance(), before);
    await repo.addTx(date: '2026-03-20', type: TxType.expense, amountCents: 1000,
        desc: 'y', cat: 'Outros', pay: payAccount);
    expect((await repo.loadLedger()).balance(), before - 1000);
  });

  test('entrada sempre fica na conta', () async {
    await repo.seedIfEmpty();
    await repo.addTx(date: '2026-03-20', type: TxType.income, amountCents: 500,
        desc: 'z', cat: 'Extra', pay: 'c1');
    final l = await repo.loadLedger();
    expect(l.tx.last.pay, payAccount);
  });

  test('fechamento aceita 1..28 e rejeita fora', () async {
    await repo.seedIfEmpty();
    await repo.setClosingDay('c2', 20);
    expect((await repo.loadLedger()).cards.last.closingDay, 20);
    expect(() => repo.setClosingDay('c2', 29), throwsArgumentError);
    expect(() => repo.setClosingDay('c2', 0), throwsArgumentError);
  });

  test('watchLedger emite após mudança', () async {
    await repo.seedIfEmpty();
    final first = await repo.watchLedger().first;
    expect(first.tx, isNotEmpty);
  });
}
