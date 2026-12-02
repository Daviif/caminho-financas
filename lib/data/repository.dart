import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:drift/drift.dart';

import '../domain/ai_config.dart';
import '../domain/installments.dart';
import '../domain/ledger.dart';
import '../domain/models.dart';
import '../domain/recurrence.dart';
import '../domain/reminders.dart';
import '../core/dates.dart';
import '../domain/seed.dart';
import 'backup.dart';
import 'db.dart';

class LedgerRepository {
  LedgerRepository(this._db, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  BackupCodec get _backup => BackupCodec(_db);
  Future<String> exportBackup() => _backup.export(_clock());
  Future<String> exportCsv() => _backup.exportCsv();
  BackupSummary summarizeBackup(String text) => _backup.summarize(text);
  Future<BackupSummary> restoreBackup(String text) => _backup.restore(text);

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
        viaCard: r.viaCard,
        recurrenceId: r.recurrenceId,
        accountId: r.accountId,
      );

  Recurrence _rec(RecurrenceRow r) => Recurrence(
        id: r.id,
        type: TxType.fromCode(r.type),
        amountCents: r.amountCents,
        desc: r.description,
        cat: r.category,
        pay: r.pay,
        viaCard: r.viaCard,
        day: r.day,
        startMonth: r.startMonth,
        lastMonth: r.lastMonth,
        accountId: r.accountId,
      );

  InvoicePayment _pay(PaymentRow r) => InvoicePayment(
        id: r.id,
        cardId: r.cardId,
        dueDate: r.dueDate,
        amountCents: r.amountCents,
        paidDate: r.paidDate,
        source: r.source,
        accountId: r.accountId,
      );

  CardAccount _card(CardRow r) => CardAccount(
        id: r.id,
        name: r.name,
        closingDay: r.closingDay,
        dueDay: r.dueDay,
        color: r.color,
        limitCents: r.limitCents,
      );

  /// Emite um novo [Ledger] a cada mudança em qualquer tabela.
  Stream<Ledger> watchLedger() {
    final txQ = _db.select(_db.transactions)
      ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]);
    final cardQ = _db.select(_db.cards)..orderBy([(c) => OrderingTerm.asc(c.id)]);
    final setQ = _db.select(_db.settings);
    final payQ = _db.select(_db.invoicePayments);
    final recQ = _db.select(_db.recurrences);
    final budQ = _db.select(_db.budgets);
    final catQ = _db.select(_db.customCategories);
    final accQ = _db.select(_db.accounts);
    final trfQ = _db.select(_db.transfers);
    return _combine([
      txQ.watch(), cardQ.watch(), setQ.watch(), payQ.watch(), recQ.watch(),
      budQ.watch(), catQ.watch(), accQ.watch(), trfQ.watch(),
    ]);
  }

  Stream<Ledger> _combine(List<Stream<dynamic>> streams) async* {
    // Reconsulta tudo a cada mudança: os volumes são pequenos.
    await for (final _ in _merge(streams)) {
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
    final pays = await (_db.select(_db.invoicePayments)
          ..orderBy([(t) => OrderingTerm.asc(t.paidDate), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final recs = await (_db.select(_db.recurrences)..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    final budgetRows = await _db.select(_db.budgets).get();
    final customRows = await (_db.select(_db.customCategories)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final accRows = await (_db.select(_db.accounts)..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final trfRows = await (_db.select(_db.transfers)
          ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final s = await (_db.select(_db.settings)..where((t) => t.id.equals(1))).getSingleOrNull();
    // Na primeira vez (instalação nova ou atualização), começa a acompanhar as
    // faturas a partir de hoje: as que já venceram antes não viram "atrasadas".
    var tracked = s?.trackedFrom;
    if (tracked == null) {
      final n = _clock();
      tracked = '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
      await _db.into(_db.settings).insertOnConflictUpdate(
          SettingsCompanion(id: const Value(1), trackedFrom: Value(tracked)));
    }
    return Ledger(
      tx: txs.map(_tx).toList(),
      cards: cards.map(_card).toList(),
      openBalanceCents: s?.openBalanceCents ?? 0,
      ai: _ai(s),
      payments: pays.map(_pay).toList(),
      trackedFrom: tracked,
      recurrences: recs.map(_rec).toList(),
      reminders: ReminderConfig(on: s?.remindersOn ?? false, daysBefore: s?.remindDays ?? 2),
      budgets: {for (final b in budgetRows) b.category: b.limitCents},
      lockOn: s?.lockOn ?? false,
      accounts: [
        for (final a in accRows)
          Account(id: a.id, name: a.name, openBalanceCents: a.openBalanceCents)
      ],
      transfers: [
        for (final t in trfRows)
          Transfer(id: t.id, date: t.date, from: t.fromAccount, to: t.toAccount, amountCents: t.amountCents)
      ],
      customCategories: [for (final c in customRows) CustomCategory(c.name, TxType.fromCode(c.type))],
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
    String? viaCard,
    int? recurrenceId,
    String? accountId,
  }) async {
    if (amountCents <= 0) throw ArgumentError.value(amountCents, 'amountCents');
    // Só entrada e débito mexem numa conta; crédito e dinheiro não têm conta.
    final onAccount = type == TxType.income || pay == payAccount;
    final acc = onAccount ? accountId : null;
    await _checkAccount(acc);
    // Só o crédito (pay = id do cartão) parcela; débito (conta) e dinheiro não.
    final onCard = type == TxType.expense && pay != payAccount && pay != payCash;
    final debitCard = type == TxType.expense && pay == payAccount ? viaCard : null;
    if (debitCard != null) {
      final known = await (_db.select(_db.cards)..where((c) => c.id.equals(debitCard))).get();
      if (known.isEmpty) throw ArgumentError.value(viaCard, 'viaCard', 'cartão desconhecido');
    }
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
            viaCard: Value(debitCard),
            recurrenceId: Value(recurrenceId),
            accountId: Value(acc),
            installmentNo: Value(i + 1),
            installmentTotal: Value(n),
            groupId: Value(group),
          ),
      ]);
    });
  }

  /// Lança agora e passa a lançar sozinho todo mês, no mesmo dia (dia 31 cai no
  /// último dia dos meses curtos). Nunca é parcelado.
  Future<void> addRecurring({
    required String date,
    required TxType type,
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
    String? viaCard,
    String? accountId,
  }) async {
    final ym = ymOf(date);
    final isIncome = type == TxType.income;
    final rulePay = isIncome ? payAccount : pay;
    final debitCard = type == TxType.expense && rulePay == payAccount ? viaCard : null;
    await _db.transaction(() async {
      final id = await _db.into(_db.recurrences).insert(RecurrencesCompanion.insert(
            type: type.code,
            amountCents: amountCents,
            description: desc,
            category: cat,
            pay: rulePay,
            viaCard: Value(debitCard),
            accountId: Value(isIncome || rulePay == payAccount ? accountId : null),
            day: parseYmd(date).day,
            startMonth: ym,
            lastMonth: ym,
          ));
      // valida e grava o primeiro lançamento; se falhar, a regra também é desfeita
      await addPurchase(
          date: date, type: type, amountCents: amountCents, desc: desc, cat: cat,
          pay: pay, viaCard: viaCard, recurrenceId: id, accountId: accountId);
    });
  }

  /// Cria os lançamentos dos meses que já chegaram. Seguro de chamar sempre:
  /// cada mês é gerado uma vez, mesmo que o lançamento seja apagado depois.
  /// Retorna quantos lançamentos criou.
  Future<int> applyRecurrences() async {
    final today = _clock();
    var made = 0;
    await _db.transaction(() async {
      for (final row in await _db.select(_db.recurrences).get()) {
        final r = _rec(row);
        final months = dueMonths(r, today);
        if (months.isEmpty) continue;
        await _db.batch((b) {
          b.insertAll(_db.transactions, [
            for (final ym in months)
              TransactionsCompanion.insert(
                date: recurrenceDate(ym, r.day),
                type: r.type.code,
                amountCents: r.amountCents,
                description: r.desc,
                category: r.cat,
                pay: r.pay,
                viaCard: Value(r.viaCard),
                recurrenceId: Value(r.id),
                accountId: Value(r.accountId),
              ),
          ]);
        });
        await (_db.update(_db.recurrences)..where((t) => t.id.equals(r.id)))
            .write(RecurrencesCompanion(lastMonth: Value(months.last)));
        made += months.length;
      }
    });
    return made;
  }

  /// Muda uma regra recorrente. Vale só para os próximos lançamentos: o que já
  /// foi criado não muda. O tipo (gasto ou entrada) não pode mudar.
  Future<void> updateRecurrence(
    int id, {
    required int amountCents,
    required String desc,
    required String cat,
    required String pay,
    String? viaCard,
    required int day,
  }) async {
    final row = await (_db.select(_db.recurrences)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) throw ArgumentError('Esse lançamento recorrente não existe mais.');
    if (amountCents <= 0) throw ArgumentError('Digite um valor maior que zero.');
    if (day < 1 || day > 31) throw ArgumentError('O dia deve ser de 1 a 31.');
    if (desc.trim().isEmpty) throw ArgumentError('Dê um nome ao lançamento.');
    if (cat.trim().isEmpty) throw ArgumentError('Escolha uma categoria.');
    final income = row.type == TxType.income.code;
    final newPay = income ? payAccount : pay;
    if (!income && newPay != payAccount && newPay != payCash) {
      final known = await (_db.select(_db.cards)..where((c) => c.id.equals(newPay))).get();
      if (known.isEmpty) throw ArgumentError('Escolha um cartão que existe.');
    }
    String? via = !income && newPay == payAccount ? viaCard : null;
    if (via != null) {
      final known = await (_db.select(_db.cards)..where((c) => c.id.equals(via!))).get();
      if (known.isEmpty) via = null;
    }
    await (_db.update(_db.recurrences)..where((t) => t.id.equals(id))).write(RecurrencesCompanion(
      amountCents: Value(amountCents),
      description: Value(desc.trim()),
      category: Value(cat.trim()),
      pay: Value(newPay),
      viaCard: Value(via),
      day: Value(day),
    ));
  }

  /// Define o orçamento mensal de uma categoria de gasto; [cents] nulo (ou 0) remove.
  Future<void> setBudget(String cat, int? cents) async {
    final custom = await (_db.select(_db.customCategories)
          ..where((c) => c.name.equals(cat) & c.type.equals('out')))
        .getSingleOrNull();
    if (custom == null && !expenseCategories.any((c) => c.name == cat)) {
      throw ArgumentError('Categoria de gasto desconhecida.');
    }
    if (cents == null || cents == 0) {
      await (_db.delete(_db.budgets)..where((b) => b.category.equals(cat))).go();
      return;
    }
    if (cents < 0) throw ArgumentError('O orçamento deve ser maior que zero.');
    await _db.into(_db.budgets).insertOnConflictUpdate(
        BudgetsCompanion(category: Value(cat), limitCents: Value(cents)));
  }

  static const maxCategoryName = 24;

  /// Cria uma categoria própria. Nomes não podem repetir (nem os do app).
  Future<void> addCategory(String name, TxType type) async {
    final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) throw ArgumentError('Dê um nome para a categoria.');
    if (n.length > maxCategoryName) {
      throw ArgumentError('O nome pode ter até $maxCategoryName letras.');
    }
    final lower = n.toLowerCase();
    final builtin = [...expenseCategories, ...incomeCategories].any((c) => c.name.toLowerCase() == lower);
    final mine = (await _db.select(_db.customCategories).get()).any((c) => c.name.toLowerCase() == lower);
    if (builtin || mine) throw ArgumentError('Já existe uma categoria com esse nome.');
    await _db.into(_db.customCategories)
        .insert(CustomCategoriesCompanion.insert(name: n, type: type.code));
  }

  /// Apaga uma categoria própria; o que usava ela passa para "Outros" (gasto) ou "Extra" (entrada).
  Future<void> deleteCategory(String name) async {
    final row = await (_db.select(_db.customCategories)..where((c) => c.name.equals(name))).getSingleOrNull();
    if (row == null) throw ArgumentError('Categoria não encontrada.');
    final fallback = row.type == 'in' ? 'Extra' : 'Outros';
    await _db.transaction(() async {
      await (_db.update(_db.transactions)..where((t) => t.category.equals(name)))
          .write(TransactionsCompanion(category: Value(fallback)));
      await (_db.update(_db.recurrences)..where((t) => t.category.equals(name)))
          .write(RecurrencesCompanion(category: Value(fallback)));
      await (_db.delete(_db.budgets)..where((b) => b.category.equals(name))).go();
      await (_db.delete(_db.customCategories)..where((c) => c.name.equals(name))).go();
    });
  }

  /// Para de lançar sozinho. Os lançamentos que já foram criados ficam.
  Future<void> stopRecurrence(int id) async {
    await _db.transaction(() async {
      await (_db.delete(_db.recurrences)..where((t) => t.id.equals(id))).go();
      await (_db.update(_db.transactions)..where((t) => t.recurrenceId.equals(id)))
          .write(const TransactionsCompanion(recurrenceId: Value(null)));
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
    String? viaCard,
    String? accountId,
  }) async {
    await _db.transaction(() async {
      await deletePurchase(old);
      await addPurchase(
          date: date, type: type, amountCents: amountCents, desc: desc,
          cat: cat, pay: pay, installments: installments, viaCard: viaCard,
          accountId: accountId);
    });
  }

  /// Dá baixa numa fatura (inteira ou parcial). [source] é de onde saiu o
  /// dinheiro: a conta (mexe no saldo) ou dinheiro em mãos.
  Future<int> payInvoice({
    required String cardId,
    required String dueDate,
    required int amountCents,
    required String paidDate,
    String source = payAccount,
    String? accountId,
  }) async {
    if (amountCents <= 0) throw ArgumentError.value(amountCents, 'amountCents', 'valor deve ser maior que zero');
    final acc = source == payAccount ? accountId : null;
    await _checkAccount(acc);
    if (source != payAccount && source != payCash) throw ArgumentError.value(source, 'source');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueDate) || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(paidDate)) {
      throw ArgumentError('data inválida');
    }
    final known = await (_db.select(_db.cards)..where((c) => c.id.equals(cardId))).get();
    if (known.isEmpty) throw ArgumentError.value(cardId, 'cardId', 'cartão desconhecido');
    return _db.into(_db.invoicePayments).insert(InvoicePaymentsCompanion.insert(
          cardId: cardId,
          dueDate: dueDate,
          amountCents: amountCents,
          paidDate: paidDate,
          source: Value(source),
          accountId: Value(acc),
        ));
  }

  /// Desfaz um pagamento de fatura (a fatura volta a ficar em aberto).
  Future<void> deleteInvoicePayment(int id) =>
      (_db.delete(_db.invoicePayments)..where((p) => p.id.equals(id))).go();

  static String? validateCard(String name, int? closing, int? due, List<CardAccount> others,
      {int? limitCents}) {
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
    if (limitCents != null && limitCents <= 0) return 'O limite deve ser maior que zero (ou deixe em branco).';
    return null;
  }

  /// Cria um cartão. Lança [ArgumentError] com a mensagem se algo for inválido.
  Future<String> addCard({
    required String name,
    required int closingDay,
    required int dueDay,
    int color = 0xFF6FA8F2,
    int? limitCents,
  }) async {
    final cards = (await loadLedger()).cards;
    final err = validateCard(name, closingDay, dueDay, cards, limitCents: limitCents);
    if (err != null) throw ArgumentError(err);
    final id = 'c${DateTime.now().microsecondsSinceEpoch}';
    await _db.into(_db.cards).insert(CardsCompanion.insert(
          id: id,
          name: name.trim(),
          closingDay: Value(closingDay),
          dueDay: Value(dueDay),
          color: Value(color),
          limitCents: Value(limitCents),
        ));
    return id;
  }

  Future<void> updateCard(
    String id, {
    required String name,
    required int closingDay,
    required int dueDay,
    required int color,
    int? limitCents,
  }) async {
    final cards = (await loadLedger()).cards.where((c) => c.id != id).toList();
    final err = validateCard(name, closingDay, dueDay, cards, limitCents: limitCents);
    if (err != null) throw ArgumentError(err);
    await (_db.update(_db.cards)..where((c) => c.id.equals(id))).write(CardsCompanion(
      name: Value(name.trim()),
      closingDay: Value(closingDay),
      dueDay: Value(dueDay),
      color: Value(color),
      limitCents: Value(limitCents),
    ));
  }

  /// Só apaga cartão sem compras, para não deixar lançamentos órfãos.
  /// Retorna false se houver compras.
  Future<bool> deleteCard(String id) async {
    final used = await (_db.select(_db.transactions)
          ..where((t) => t.pay.equals(id) | t.viaCard.equals(id)))
        .get();
    if (used.isNotEmpty) return false;
    final usedByRule = await (_db.select(_db.recurrences)
          ..where((r) => r.pay.equals(id) | r.viaCard.equals(id)))
        .get();
    if (usedByRule.isNotEmpty) return false;
    await (_db.delete(_db.invoicePayments)..where((p) => p.cardId.equals(id))).go();
    await (_db.delete(_db.cards)..where((c) => c.id.equals(id))).go();
    return true;
  }

  /// Define o saldo inicial (centavos). A linha de configuração é criada se não existir.
  /// Liga/desliga os lembretes de fatura e define quantos dias antes avisar.
  Future<void> setReminders({required bool on, required int daysBefore}) async {
    if (daysBefore < 0 || daysBefore > 7) throw ArgumentError.value(daysBefore, 'daysBefore', 'de 0 a 7');
    await _db.into(_db.settings).insertOnConflictUpdate(SettingsCompanion(
        id: const Value(1), remindersOn: Value(on), remindDays: Value(daysBefore)));
  }

  Future<void> _checkAccount(String? id) async {
    if (id == null) return;
    final k = await (_db.select(_db.accounts)..where((a) => a.id.equals(id))).getSingleOrNull();
    if (k == null) throw ArgumentError('Essa conta não existe.');
  }

  /// Cria uma conta (além da principal) com saldo inicial; devolve o id.
  Future<String> addAccount(String name, {int openBalanceCents = 0}) async {
    final n = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty) throw ArgumentError('Dê um nome para a conta.');
    if (n.length > 30) throw ArgumentError('O nome pode ter até 30 letras.');
    final all = (await _db.select(_db.accounts).get()).map((a) => a.name.toLowerCase()).toList();
    if (all.contains(n.toLowerCase()) || n.toLowerCase() == 'conta principal') {
      throw ArgumentError('Já existe uma conta com esse nome.');
    }
    final id = 'a${DateTime.now().microsecondsSinceEpoch}';
    await _db.into(_db.accounts)
        .insert(AccountsCompanion.insert(id: id, name: n, openBalanceCents: Value(openBalanceCents)));
    return id;
  }

  /// Apaga uma conta que não tem lançamentos, pagamentos, regras nem transferências.
  Future<void> deleteAccount(String id) async {
    await _checkAccount(id);
    final used = (await (_db.select(_db.transactions)..where((t) => t.accountId.equals(id))).get()).isNotEmpty ||
        (await (_db.select(_db.invoicePayments)..where((t) => t.accountId.equals(id))).get()).isNotEmpty ||
        (await (_db.select(_db.recurrences)..where((t) => t.accountId.equals(id))).get()).isNotEmpty ||
        (await (_db.select(_db.transfers)
                  ..where((t) => t.fromAccount.equals(id) | t.toAccount.equals(id)))
                .get())
            .isNotEmpty;
    if (used) throw ArgumentError('Essa conta já tem movimentações; não dá para apagar.');
    await (_db.delete(_db.accounts)..where((a) => a.id.equals(id))).go();
  }

  /// Move dinheiro entre contas ([from]/[to] nulo = principal). Não é gasto nem entrada.
  Future<void> addTransfer({
    required String date,
    String? from,
    String? to,
    required int amountCents,
  }) async {
    if (amountCents <= 0) throw ArgumentError('Digite um valor maior que zero.');
    if (from == to) throw ArgumentError('Escolha contas diferentes.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) throw ArgumentError('Data inválida.');
    await _checkAccount(from);
    await _checkAccount(to);
    await _db.into(_db.transfers).insert(TransfersCompanion.insert(
        date: date, fromAccount: Value(from), toAccount: Value(to), amountCents: amountCents));
  }

  Future<void> deleteTransfer(int id) =>
      (_db.delete(_db.transfers)..where((t) => t.id.equals(id))).go();

  /// Liga/desliga o bloqueio do app (a confirmação com Face ID é feita na tela).
  Future<void> setLock(bool on) async {
    await _db.into(_db.settings)
        .insertOnConflictUpdate(SettingsCompanion(id: const Value(1), lockOn: Value(on)));
  }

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
      await _db.delete(_db.invoicePayments).go();
      await _db.delete(_db.recurrences).go();
      await _db.delete(_db.budgets).go();
      await _db.delete(_db.customCategories).go();
      await _db.delete(_db.transfers).go();
      await _db.delete(_db.accounts).go();
      // O saldo volta a zero, mas o servidor de IA configurado é mantido.
      await (_db.update(_db.settings)..where((t) => t.id.equals(1)))
          .write(const SettingsCompanion(openBalanceCents: Value(0), trackedFrom: Value(null)));
    });
  }

  /// Apaga tudo e recria dados de exemplo. Só para testes: o app não oferece mais isso.
  @visibleForTesting
  Future<void> resetToSeed() async {
    final seed = buildSeed(_clock());
    await _db.transaction(() async {
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.cards).go();
      await _db.delete(_db.invoicePayments).go();
      await _db.delete(_db.recurrences).go();
      await _db.delete(_db.budgets).go();
      await _db.delete(_db.customCategories).go();
      await _db.delete(_db.transfers).go();
      await _db.delete(_db.accounts).go();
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

  /// Popula com exemplo se o banco estiver vazio. Só para testes.
  @visibleForTesting
  Future<void> seedIfEmpty() async {
    final n = await (_db.selectOnly(_db.settings)..addColumns([_db.settings.id.count()]))
        .map((r) => r.read(_db.settings.id.count()))
        .getSingle();
    if ((n ?? 0) == 0) await resetToSeed();
  }
}
