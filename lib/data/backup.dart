import 'dart:convert';

import 'package:drift/drift.dart';

import 'db.dart';

/// Resumo do que um backup contém (mostrado antes de restaurar).
class BackupSummary {
  const BackupSummary({
    required this.transactions,
    required this.cards,
    required this.payments,
    this.recurrences = 0,
    this.budgets = 0,
    this.categories = 0,
    this.accounts = 0,
    this.transfers = 0,
  });
  final int recurrences;
  final int budgets;
  final int categories;
  final int accounts;
  final int transfers;
  final int transactions;
  final int cards;
  final int payments;
}

/// Backup do app em JSON. Não leva o servidor de IA nem o token: são
/// segredos e ficam só no aparelho.
class BackupCodec {
  BackupCodec(this._db);
  final AppDatabase _db;

  static const appId = 'caminho-financas';
  static const formatVersion = 6;

  Future<String> export(DateTime now) async {
    final tx = await _db.select(_db.transactions).get();
    final cards = await _db.select(_db.cards).get();
    final pays = await _db.select(_db.invoicePayments).get();
    final recs = await _db.select(_db.recurrences).get();
    final budgetRows = await _db.select(_db.budgets).get();
    final catRows = await _db.select(_db.customCategories).get();
    final accRows = await _db.select(_db.accounts).get();
    final trfRows = await _db.select(_db.transfers).get();
    final st = await (_db.select(_db.settings)..where((t) => t.id.equals(1))).getSingleOrNull();
    final data = <String, Object?>{
      'app': appId,
      'version': formatVersion,
      'exportedAt': now.toIso8601String(),
      'openBalanceCents': st?.openBalanceCents ?? 0,
      'trackedFrom': st?.trackedFrom,
      'cards': [
        for (final c in cards)
          {'id': c.id, 'name': c.name, 'closingDay': c.closingDay, 'dueDay': c.dueDay, 'color': c.color, 'limitCents': c.limitCents}
      ],
      'transactions': [
        for (final t in tx)
          {
            'id': t.id,
            'date': t.date,
            'type': t.type,
            'amountCents': t.amountCents,
            'description': t.description,
            'category': t.category,
            'pay': t.pay,
            'installmentNo': t.installmentNo,
            'installmentTotal': t.installmentTotal,
            'groupId': t.groupId,
            'viaCard': t.viaCard,
            'recurrenceId': t.recurrenceId,
            'accountId': t.accountId,
          }
      ],
      'accounts': [
        for (final a in accRows) {'id': a.id, 'name': a.name, 'openBalanceCents': a.openBalanceCents}
      ],
      'transfers': [
        for (final t in trfRows)
          {'id': t.id, 'date': t.date, 'from': t.fromAccount, 'to': t.toAccount, 'amountCents': t.amountCents}
      ],
      'customCategories': [
        for (final c in catRows) {'name': c.name, 'type': c.type}
      ],
      'budgets': [
        for (final b in budgetRows) {'category': b.category, 'limitCents': b.limitCents}
      ],
      'recurrences': [
        for (final r in recs)
          {
            'id': r.id,
            'type': r.type,
            'amountCents': r.amountCents,
            'description': r.description,
            'category': r.category,
            'pay': r.pay,
            'viaCard': r.viaCard,
            'day': r.day,
            'startMonth': r.startMonth,
            'lastMonth': r.lastMonth,
            'accountId': r.accountId,
          }
      ],
      'payments': [
        for (final p in pays)
          {
            'id': p.id,
            'cardId': p.cardId,
            'dueDate': p.dueDate,
            'amountCents': p.amountCents,
            'paidDate': p.paidDate,
            'source': p.source,
            'accountId': p.accountId,
          }
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  static final _ymd = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final _ym = RegExp(r'^\d{4}-\d{2}$');

  static Never _bad(String why) => throw FormatException('Backup inválido: $why');

  static Map<String, Object?> _map(Object? o, String where) =>
      o is Map<String, Object?> ? o : _bad('$where não é um objeto');

  static List<Object?> _list(Object? o, String where) =>
      o is List<Object?> ? o : _bad('falta a lista "$where"');

  static String _str(Map<String, Object?> m, String k, String where) {
    final v = m[k];
    return v is String ? v : _bad('$where: "$k" deve ser texto');
  }

  static String? _strN(Map<String, Object?> m, String k, String where) {
    final v = m[k];
    if (v == null) return null;
    return v is String ? v : _bad('$where: "$k" deve ser texto');
  }

  static int _int(Map<String, Object?> m, String k, String where, {int min = 0}) {
    final v = m[k];
    if (v is! int) _bad('$where: "$k" deve ser um número inteiro');
    if (v < min) _bad('$where: "$k" fora do permitido');
    return v;
  }

  static int? _intN(Map<String, Object?> m, String k, String where, {int min = 0}) =>
      m[k] == null ? null : _int(m, k, where, min: min);

  static String _date(Map<String, Object?> m, String k, String where) {
    final s = _str(m, k, where);
    if (!_ymd.hasMatch(s)) _bad('$where: data "$s" fora do formato AAAA-MM-DD');
    return s;
  }

  /// Lê e valida o JSON inteiro antes de mexer no banco.
  _Parsed parse(String text) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      _bad('o arquivo não é um JSON');
    }
    final m = _map(root, 'o arquivo');
    if (m['app'] != appId) _bad('este arquivo não é um backup do Caminho Finanças');
    final v = m['version'];
    if (v is! int || v < 1) _bad('versão desconhecida');
    if (v > formatVersion) {
      _bad('feito por uma versão mais nova do app; atualize o app e tente de novo');
    }

    final cards = <CardsCompanion>[];
    final cardIds = <String>{};
    for (final o in _list(m['cards'], 'cards')) {
      final c = _map(o, 'cartão');
      final id = _str(c, 'id', 'cartão');
      if (!cardIds.add(id)) _bad('cartão repetido ($id)');
      final closing = _intN(c, 'closingDay', 'cartão', min: 1);
      final due = _intN(c, 'dueDay', 'cartão', min: 1);
      if ((closing ?? 1) > 31 || (due ?? 1) > 31) _bad('cartão: dia fora de 1 a 31');
      cards.add(CardsCompanion.insert(
        id: id,
        name: _str(c, 'name', 'cartão'),
        closingDay: Value(closing),
        dueDay: Value(due),
        color: Value(_int(c, 'color', 'cartão')),
        limitCents: Value(_intN(c, 'limitCents', 'cartão', min: 1)),
      ));
    }

    // Backups antigos não têm contas extras.
    final accs = <AccountsCompanion>[];
    final accIds = <String>{};
    for (final o in m['accounts'] == null ? const <Object?>[] : _list(m['accounts'], 'accounts')) {
      final a = _map(o, 'conta');
      final id = _str(a, 'id', 'conta');
      if (!accIds.add(id)) _bad('conta repetida ($id)');
      final name = _str(a, 'name', 'conta');
      if (name.trim().isEmpty) _bad('conta sem nome');
      accs.add(AccountsCompanion.insert(
          id: id, name: name, openBalanceCents: Value(_int(a, 'openBalanceCents', 'conta', min: -1 << 50))));
    }
    String? acct(Map<String, Object?> o, String where) {
      final v = _strN(o, 'accountId', where);
      if (v != null && !accIds.contains(v)) _bad('$where: conta "$v" não existe');
      return v;
    }

    final trfs = <TransfersCompanion>[];
    final trfIds = <int>{};
    for (final o in m['transfers'] == null ? const <Object?>[] : _list(m['transfers'], 'transfers')) {
      final t = _map(o, 'transferência');
      final id = _int(t, 'id', 'transferência', min: 1);
      if (!trfIds.add(id)) _bad('transferência repetida (id $id)');
      final from = _strN(t, 'from', 'transferência');
      final to = _strN(t, 'to', 'transferência');
      for (final x in [from, to]) {
        if (x != null && !accIds.contains(x)) _bad('transferência: conta "$x" não existe');
      }
      if (from == to) _bad('transferência entre a mesma conta');
      trfs.add(TransfersCompanion.insert(
        id: Value(id),
        date: _date(t, 'date', 'transferência'),
        fromAccount: Value(from),
        toAccount: Value(to),
        amountCents: _int(t, 'amountCents', 'transferência', min: 1),
      ));
    }

    final txs = <TransactionsCompanion>[];
    final txIds = <int>{};
    for (final o in _list(m['transactions'], 'transactions')) {
      final t = _map(o, 'lançamento');
      final id = _int(t, 'id', 'lançamento', min: 1);
      if (!txIds.add(id)) _bad('lançamento repetido (id $id)');
      final type = _str(t, 'type', 'lançamento');
      if (type != 'in' && type != 'out') _bad('lançamento: tipo "$type" desconhecido');
      final total = _int(t, 'installmentTotal', 'lançamento', min: 1);
      final no = _int(t, 'installmentNo', 'lançamento', min: 1);
      if (no > total) _bad('lançamento: parcela $no de $total');
      txs.add(TransactionsCompanion.insert(
        id: Value(id),
        date: _date(t, 'date', 'lançamento'),
        type: type,
        amountCents: _int(t, 'amountCents', 'lançamento'),
        description: _str(t, 'description', 'lançamento'),
        category: _str(t, 'category', 'lançamento'),
        pay: _str(t, 'pay', 'lançamento'),
        installmentNo: Value(no),
        installmentTotal: Value(total),
        groupId: Value(_strN(t, 'groupId', 'lançamento')),
        viaCard: Value(_strN(t, 'viaCard', 'lançamento')),
        recurrenceId: Value(_intN(t, 'recurrenceId', 'lançamento', min: 1)),
        accountId: Value(acct(t, 'lançamento')),
      ));
    }

    // Backups da versão 1 não têm recorrências.
    final recs = <RecurrencesCompanion>[];
    final recIds = <int>{};
    for (final o in m['recurrences'] == null ? const <Object?>[] : _list(m['recurrences'], 'recurrences')) {
      final r = _map(o, 'recorrência');
      final id = _int(r, 'id', 'recorrência', min: 1);
      if (!recIds.add(id)) _bad('recorrência repetida (id $id)');
      final type = _str(r, 'type', 'recorrência');
      if (type != 'in' && type != 'out') _bad('recorrência: tipo "$type" desconhecido');
      final day = _int(r, 'day', 'recorrência', min: 1);
      if (day > 31) _bad('recorrência: dia fora de 1 a 31');
      final start = _str(r, 'startMonth', 'recorrência');
      final last = _str(r, 'lastMonth', 'recorrência');
      if (!_ym.hasMatch(start) || !_ym.hasMatch(last)) _bad('recorrência: mês fora do formato AAAA-MM');
      recs.add(RecurrencesCompanion.insert(
        id: Value(id),
        type: type,
        amountCents: _int(r, 'amountCents', 'recorrência'),
        description: _str(r, 'description', 'recorrência'),
        category: _str(r, 'category', 'recorrência'),
        pay: _str(r, 'pay', 'recorrência'),
        viaCard: Value(_strN(r, 'viaCard', 'recorrência')),
        day: day,
        startMonth: start,
        lastMonth: last,
        accountId: Value(acct(r, 'recorrência')),
      ));
    }

    // Backups antigos não têm orçamentos.
    final budgets = <BudgetsCompanion>[];
    final budgetCats = <String>{};
    for (final o in m['budgets'] == null ? const <Object?>[] : _list(m['budgets'], 'budgets')) {
      final b = _map(o, 'orçamento');
      final cat = _str(b, 'category', 'orçamento');
      if (!budgetCats.add(cat)) _bad('orçamento repetido ($cat)');
      budgets.add(BudgetsCompanion.insert(category: cat, limitCents: _int(b, 'limitCents', 'orçamento', min: 1)));
    }

    final customCats = <CustomCategoriesCompanion>[];
    final customNames = <String>{};
    for (final o in m['customCategories'] == null ? const <Object?>[] : _list(m['customCategories'], 'customCategories')) {
      final c = _map(o, 'categoria');
      final name = _str(c, 'name', 'categoria');
      final type = _str(c, 'type', 'categoria');
      if (type != 'in' && type != 'out') _bad('categoria com tipo inválido ($name)');
      if (name.trim().isEmpty || name.length > 24) _bad('categoria com nome inválido');
      if (!customNames.add(name)) _bad('categoria repetida ($name)');
      customCats.add(CustomCategoriesCompanion.insert(name: name, type: type));
    }

    final pays = <InvoicePaymentsCompanion>[];
    final payIds = <int>{};
    for (final o in _list(m['payments'], 'payments')) {
      final p = _map(o, 'pagamento');
      final id = _int(p, 'id', 'pagamento', min: 1);
      if (!payIds.add(id)) _bad('pagamento repetido (id $id)');
      pays.add(InvoicePaymentsCompanion.insert(
        id: Value(id),
        cardId: _str(p, 'cardId', 'pagamento'),
        dueDate: _date(p, 'dueDate', 'pagamento'),
        amountCents: _int(p, 'amountCents', 'pagamento'),
        paidDate: _date(p, 'paidDate', 'pagamento'),
        source: Value(_str(p, 'source', 'pagamento')),
        accountId: Value(acct(p, 'pagamento')),
      ));
    }

    final tracked = _strN(m, 'trackedFrom', 'backup');
    if (tracked != null && !_ymd.hasMatch(tracked)) _bad('"trackedFrom" fora do formato');
    return _Parsed(
      cards: cards,
      tx: txs,
      payments: pays,
      recurrences: recs,
      budgets: budgets,
      customCategories: customCats,
      accounts: accs,
      transfers: trfs,
      openBalanceCents: m['openBalanceCents'] is int ? m['openBalanceCents']! as int : 0,
      trackedFrom: tracked,
    );
  }

  BackupSummary summarize(String text) {
    final p = parse(text);
    return _sum(p);
  }

  BackupSummary _sum(_Parsed p) => BackupSummary(
      transactions: p.tx.length,
      cards: p.cards.length,
      payments: p.payments.length,
      recurrences: p.recurrences.length,
      budgets: p.budgets.length,
      categories: p.customCategories.length,
      accounts: p.accounts.length,
      transfers: p.transfers.length);

  /// Troca todos os dados pelos do backup, de uma vez só: se algo falhar, nada muda.
  Future<BackupSummary> restore(String text) async {
    final p = parse(text);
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
        b.insertAll(_db.cards, p.cards);
        b.insertAll(_db.transactions, p.tx);
        b.insertAll(_db.invoicePayments, p.payments);
        b.insertAll(_db.recurrences, p.recurrences);
        b.insertAll(_db.budgets, p.budgets);
        b.insertAll(_db.customCategories, p.customCategories);
        b.insertAll(_db.accounts, p.accounts);
        b.insertAll(_db.transfers, p.transfers);
      });
      // Mantém o servidor de IA configurado neste aparelho.
      final has = await (_db.select(_db.settings)..where((t) => t.id.equals(1))).getSingleOrNull();
      if (has == null) {
        await _db.into(_db.settings).insert(SettingsCompanion.insert(
            id: const Value(1),
            openBalanceCents: Value(p.openBalanceCents),
            trackedFrom: Value(p.trackedFrom)));
      } else {
        await (_db.update(_db.settings)..where((t) => t.id.equals(1))).write(SettingsCompanion(
            openBalanceCents: Value(p.openBalanceCents), trackedFrom: Value(p.trackedFrom)));
      }
    });
    return _sum(p);
  }

  /// Planilha dos lançamentos (abre no Excel/Numbers). Valores em reais com vírgula.
  Future<String> exportCsv() async {
    final tx = await (_db.select(_db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.date), (t) => OrderingTerm.asc(t.id)]))
        .get();
    final cards = {for (final c in await _db.select(_db.cards).get()) c.id: c.name};
    String q(String s) {
      // evita que a planilha execute o texto como fórmula
      final safe = RegExp(r'^[=+\-@]').hasMatch(s) ? "'$s" : s;
      return '"${safe.replaceAll('"', '""')}"';
    }

    String money(int c) => '${c ~/ 100},${(c % 100).toString().padLeft(2, '0')}';
    final b = StringBuffer('﻿data;tipo;valor;descricao;categoria;pagamento;parcela\r\n');
    for (final t in tx) {
      final pay = t.pay == 'acc'
          ? 'Conta'
          : t.pay == 'cash'
              ? 'Dinheiro'
              : (cards[t.pay] ?? t.pay);
      b.write('${t.date};${t.type == 'in' ? 'entrada' : 'saida'};${money(t.amountCents)};'
          '${q(t.description)};${q(t.category)};${q(pay)};'
          '${t.installmentTotal > 1 ? '${t.installmentNo}/${t.installmentTotal}' : ''}\r\n');
    }
    return b.toString();
  }
}

class _Parsed {
  _Parsed({
    required this.cards,
    required this.tx,
    required this.payments,
    required this.recurrences,
    required this.budgets,
    required this.customCategories,
    required this.accounts,
    required this.transfers,
    required this.openBalanceCents,
    required this.trackedFrom,
  });
  final List<CardsCompanion> cards;
  final List<TransactionsCompanion> tx;
  final List<InvoicePaymentsCompanion> payments;
  final List<RecurrencesCompanion> recurrences;
  final List<BudgetsCompanion> budgets;
  final List<CustomCategoriesCompanion> customCategories;
  final List<AccountsCompanion> accounts;
  final List<TransfersCompanion> transfers;
  final int openBalanceCents;
  final String? trackedFrom;
}
