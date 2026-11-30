import 'dart:async';

import 'package:drift/drift.dart';

import '../domain/ledger.dart';
import '../domain/models.dart';
import '../domain/seed.dart';
import 'db.dart';

class LedgerRepository {
  LedgerRepository(this._db, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  Tx _tx(TxRow r) => Tx(
        id: r.id,
        date: r.date,
        type: TxType.fromCode(r.type),
        amountCents: r.amountCents,
        desc: r.description,
        cat: r.category,
        pay: r.pay,
      );

  CardAccount _card(CardRow r) =>
      CardAccount(id: r.id, name: r.name, closingDay: r.closingDay);

  /// Emite um novo [Ledger] a cada mudança em qualquer tabela.
  Stream<Ledger> watchLedger() {
    final txQ = _db.select(_db.transactions)
      ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]);
    final cardQ = _db.select(_db.cards)..orderBy([(c) => OrderingTerm.asc(c.id)]);
    final setQ = _db.select(_db.settings);
    return _combine(txQ.watch(), cardQ.watch(), setQ.watch());
  }

  Stream<Ledger> _combine(Stream<List<TxRow>> a, Stream<List<CardRow>> b,
      Stream<List<SettingsRow>> c) async* {
    // Reconsulta tudo a cada mudança: os volumes são pequenos.
    await for (final _ in _merge([a, b, c])) {
      yield await loadLedger();
    }
  }

  Stream<void> _merge(List<Stream<dynamic>> ss) {
    late StreamController<void> ctrl;
    final subs = <StreamSubscription>[];
    ctrl = StreamController<void>(
      onListen: () {
        for (final s in ss) {
          subs.add(s.listen((_) => ctrl.add(null)));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return ctrl.stream;
  }

  Future<Ledger> loadLedger() async {
    final txs = await (_db.select(_db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final cards =
        await (_db.select(_db.cards)..orderBy([(c) => OrderingTerm.asc(c.id)])).get();
    final s = await (_db.select(_db.settings)..where((t) => t.id.equals(1))).getSingleOrNull();
    return Ledger(
      tx: txs.map(_tx).toList(),
      cards: cards.map(_card).toList(),
      openBalanceCents: s?.openBalanceCents ?? 0,
    );
  }

  Future<void> addTx({
    required String date,
    required TxType type,
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
  }) async {
    await _db.into(_db.transactions).insert(TransactionsCompanion.insert(
          date: date,
          type: type.code,
          amountCents: amountCents,
          description: desc,
          category: cat,
          pay: type == TxType.income ? payAccount : pay,
        ));
  }

  Future<void> setClosingDay(String cardId, int day) async {
    if (day < 1 || day > 28) {
      throw ArgumentError.value(day, 'day', 'fechamento deve ser de 1 a 28');
    }
    await (_db.update(_db.cards)..where((c) => c.id.equals(cardId)))
        .write(CardsCompanion(closingDay: Value(day)));
  }

  /// Apaga tudo e recria os dados de exemplo.
  Future<void> resetToSeed() async {
    final seed = buildSeed(_clock());
    await _db.transaction(() async {
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.cards).go();
      await _db.delete(_db.settings).go();
      await _db.batch((b) {
        b.insertAll(_db.transactions, [
          for (final t in seed.tx)
            TransactionsCompanion.insert(
              date: t.date,
              type: t.type.code,
              amountCents: t.amountCents,
              description: t.desc,
              category: t.cat,
              pay: t.pay,
            )
        ]);
        b.insertAll(_db.cards, [
          for (final c in seed.cards)
            CardsCompanion.insert(
                id: c.id, name: c.name, closingDay: Value(c.closingDay))
        ]);
        b.insert(
            _db.settings,
            SettingsCompanion.insert(
                id: const Value(1), openBalanceCents: Value(seed.openBalanceCents)));
      });
    });
  }

  /// Popula com exemplo apenas se o banco estiver vazio (primeira execução).
  Future<void> seedIfEmpty() async {
    final n = await (_db.selectOnly(_db.settings)..addColumns([_db.settings.id.count()]))
        .map((r) => r.read(_db.settings.id.count()))
        .getSingle();
    if ((n ?? 0) == 0) await resetToSeed();
  }
}
