import 'dart:async';

import 'package:drift/drift.dart';

import '../domain/ai_config.dart';
import '../domain/installments.dart';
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
        installmentNo: r.installmentNo,
        installmentTotal: r.installmentTotal,
        groupId: r.groupId,
      );

  CardAccount _card(CardRow r) => CardAccount(
        id: r.id,
        name: r.name,
        closingDay: r.closingDay,
        dueDay: r.dueDay,
        color: r.color,
      );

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
      ai: _ai(s),
    );
  }

  /// Lança uma compra. No cartão com [installments] > 1 cria uma parcela por
  /// fatura: valor dividido (centavos que sobram na 1ª) e uma data por mês.
  /// Entradas e pagamentos na conta nunca são parcelados.
  Future<void> addPurchase({
    required String date,
    required TxType type,
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
    int installments = 1,
  }) async {
    if (amountCents <= 0) throw ArgumentError.value(amountCents, 'amountCents');
    final onCard = type == TxType.expense && pay != payAccount;
    final n = onCard ? installments : 1;
    if (n < 1 || n > maxInstallments) {
      throw ArgumentError.value(installments, 'installments', 'de 1 a $maxInstallments');
    }
    final parts = splitInstallments(amountCents, n);
    final group = n > 1 ? DateTime.now().microsecondsSinceEpoch.toString() : null;
    await _db.batch((b) {
      b.insertAll(_db.transactions, [
        for (var i = 0; i < n; i++)
          TransactionsCompanion.insert(
            date: installmentDate(date, i),
            type: type.code,
            amountCents: parts[i],
            description: desc,
            category: cat,
            pay: type == TxType.income ? payAccount : pay,
            installmentNo: Value(i + 1),
            installmentTotal: Value(n),
            groupId: Value(group),
          ),
      ]);
    });
  }

  Future<void> addTx({
    required String date,
    required TxType type,
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
  }) =>
      addPurchase(
          date: date, type: type, amountCents: amountCents, desc: desc, cat: cat, pay: pay);

  /// Apaga uma única linha (por exemplo, só uma parcela).
  Future<void> deleteTxById(int id) =>
      (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();

  /// Apaga a compra inteira: o lançamento ou todas as parcelas.
  Future<void> deletePurchase(PurchaseRef p) =>
      (_db.delete(_db.transactions)..where((t) => t.id.isIn(p.ids))).go();

  /// Troca uma compra por outra versão, de uma vez: se algo for inválido,
  /// nada muda (a compra antiga continua como estava).
  Future<void> replacePurchase(
    PurchaseRef old, {
    required String date,
    required TxType type,
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
    int installments = 1,
  }) async {
    await _db.transaction(() async {
      await deletePurchase(old);
      await addPurchase(
          date: date, type: type, amountCents: amountCents, desc: desc,
          cat: cat, pay: pay, installments: installments);
    });
  }

  static String? validateCard(String name, int? closing, int? due, List<CardAccount> others) {
    final n = name.trim();
    if (n.isEmpty) return 'Dê um nome ao cartão.';
    if (n.length > 30) return 'Use até 30 letras no nome.';
    if (others.any((c) => c.name.trim().toLowerCase() == n.toLowerCase())) {
      return 'Já existe um cartão com esse nome.';
    }
    if (closing == null || closing < 1 || closing > 31) {
      return 'O fechamento deve ser um dia de 1 a 31.';
    }
    if (due == null || due < 1 || due > 31) return 'O vencimento deve ser um dia de 1 a 31.';
    return null;
  }

  /// Cria um cartão. Lança [ArgumentError] com a mensagem se algo for inválido.
  Future<String> addCard({
    required String name,
    required int closingDay,
    required int dueDay,
    int color = 0xFF6FA8F2,
  }) async {
    final cards = (await loadLedger()).cards;
    final err = validateCard(name, closingDay, dueDay, cards);
    if (err != null) throw ArgumentError(err);
    final id = 'c${DateTime.now().microsecondsSinceEpoch}';
    await _db.into(_db.cards).insert(CardsCompanion.insert(
          id: id,
          name: name.trim(),
          closingDay: Value(closingDay),
          dueDay: Value(dueDay),
          color: Value(color),
        ));
    return id;
  }

  Future<void> updateCard(
    String id, {
    required String name,
    required int closingDay,
    required int dueDay,
    required int color,
  }) async {
    final cards = (await loadLedger()).cards.where((c) => c.id != id).toList();
    final err = validateCard(name, closingDay, dueDay, cards);
    if (err != null) throw ArgumentError(err);
    await (_db.update(_db.cards)..where((c) => c.id.equals(id))).write(CardsCompanion(
      name: Value(name.trim()),
      closingDay: Value(closingDay),
      dueDay: Value(dueDay),
      color: Value(color),
    ));
  }

  /// Só apaga cartão sem compras, para não deixar lançamentos órfãos.
  /// Retorna false se houver compras.
  Future<bool> deleteCard(String id) async {
    final used = await (_db.select(_db.transactions)..where((t) => t.pay.equals(id)))
        .get();
    if (used.isNotEmpty) return false;
    await (_db.delete(_db.cards)..where((c) => c.id.equals(id))).go();
    return true;
  }

  /// Define o saldo inicial (centavos). A linha de configuração é criada se não existir.
  Future<void> setOpenBalance(int cents) async {
    await _db.into(_db.settings).insertOnConflictUpdate(
        SettingsCompanion.insert(id: const Value(1), openBalanceCents: Value(cents)));
  }

  AiConfig? _ai(SettingsRow? r) {
    final u = r?.phraseUrl;
    if (u == null || u.isEmpty) return null;
    return AiConfig(url: u, token: r?.phraseToken ?? '');
  }

  Future<AiConfig?> loadAiConfig() async =>
      _ai(await (_db.select(_db.settings)..where((t) => t.id.equals(1))).getSingleOrNull());

  /// Salva o servidor de IA. Não mexe no saldo nem em nenhum outro dado.
  Future<void> saveAiConfig(String url, String token) async {
    final err = validateAiUrl(url);
    if (err != null) throw ArgumentError(err);
    await _db.into(_db.settings).insertOnConflictUpdate(SettingsCompanion(
        id: const Value(1), phraseUrl: Value(url.trim()), phraseToken: Value(token.trim())));
  }

  /// Desliga a IA: volta a usar só as regras locais.
  Future<void> clearAiConfig() async {
    await (_db.update(_db.settings)..where((t) => t.id.equals(1)))
        .write(const SettingsCompanion(phraseUrl: Value(null), phraseToken: Value(null)));
  }

  /// Apaga os dados financeiros do aparelho: lançamentos, cartões e saldo
  /// inicial. A configuração do servidor de IA é mantida.
  Future<void> clearAll() async {
    await _db.transaction(() async {
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.cards).go();
      // O saldo volta a zero, mas o servidor de IA configurado é mantido.
      await (_db.update(_db.settings)..where((t) => t.id.equals(1)))
          .write(const SettingsCompanion(openBalanceCents: Value(0)));
    });
  }

  /// Apaga tudo e recria os dados de exemplo.
  Future<void> resetToSeed() async {
    final seed = buildSeed(_clock());
    await _db.transaction(() async {
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.cards).go();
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
                id: c.id,
                name: c.name,
                closingDay: Value(c.closingDay),
                dueDay: Value(c.dueDay),
                color: Value(c.color))
        ]);
        b.insertAllOnConflictUpdate(_db.settings, [
          SettingsCompanion.insert(
              id: const Value(1), openBalanceCents: Value(seed.openBalanceCents))
        ]);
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
