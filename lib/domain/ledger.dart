import '../core/dates.dart';
import 'ai_config.dart';
import 'models.dart';
import 'reminders.dart';

/// Intervalo (inclusive) de uma fatura e a data de vencimento, se conhecida.
class InvoiceCycle {
  const InvoiceCycle(this.start, this.end, this.due, {this.closing});

  /// Primeiro e último dia das compras que entram nesta fatura (YYYY-MM-DD).
  /// A fatura abre NO dia do fechamento anterior e vai até o dia antes do
  /// fechamento desta: a compra feita no próprio dia do fechamento já cai na
  /// fatura seguinte (o "melhor dia de compra" dos bancos).
  final String start;
  final String end;
  final String? due; // vencimento
  final String? closing; // data de fechamento desta fatura; nulo sem fechamento

  /// Quanto do ciclo já passou (0 a 1), contando o dia de [now].
  double progress(DateTime now) {
    final s = parseYmd(start);
    final e = parseYmd(end);
    DateTime utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
    final total = utc(e).difference(utc(s)).inDays + 1;
    final done = utc(now).difference(utc(s)).inDays + 1;
    return (done / total).clamp(0.0, 1.0).toDouble();
  }

  @override
  String toString() => 'InvoiceCycle($start..$end, fecha $closing, vence $due)';
}

enum InvoiceStatus {
  /// Ainda recebendo compras (não fechou).
  open,

  /// Fechada, a pagar, com prazo folgado.
  closed,

  /// Vence nos próximos dias.
  dueSoon,
  dueToday,

  /// Venceu e ainda tem valor a pagar.
  overdue,
  paid,

  /// Fechada sem nenhuma compra.
  empty,
}

class InvoiceInfo {
  const InvoiceInfo({
    required this.card,
    required this.cycle,
    required this.total,
    required this.paid,
    required this.status,
    required this.daysToDue,
    this.offset = 0,
  });

  /// Quantos dias antes do vencimento a fatura passa a "vencendo".
  static const soonDays = 5;

  final CardAccount card;
  final InvoiceCycle cycle;
  final int total;
  final int paid;
  final InvoiceStatus status;

  /// Dias até o vencimento: negativo = já venceu há tantos dias.
  final int? daysToDue;

  /// Posição em relação à fatura aberta: -1 = a última fechada, 0 = aberta...
  final int offset;

  int get remaining => total > paid ? total - paid : 0;
  bool get partial => paid > 0 && remaining > 0;
  bool get isPending =>
      status == InvoiceStatus.closed ||
      status == InvoiceStatus.dueSoon ||
      status == InvoiceStatus.dueToday ||
      status == InvoiceStatus.overdue;
}

class CategoryTotal {
  CategoryTotal(this.cat);
  final String cat;
  int cents = 0;
  int count = 0;
  int prevCents = 0;
}

class MonthSummary {
  MonthSummary(this.totalCents, this.prevTotalCents, this.categories);
  final int totalCents;
  final int prevTotalCents;
  final List<CategoryTotal> categories;
}

/// Regras de negócio puras. Valores em centavos.
/// Entradas e saídas de um mês (pelo mês da competência, como em Gastos).
class MonthTotals {
  const MonthTotals(this.ym, this.expenseCents, this.incomeCents);
  final String ym;
  final int expenseCents;
  final int incomeCents;
  bool get isEmpty => expenseCents == 0 && incomeCents == 0;
}

/// Quanto de uma categoria já foi gasto no mês, contra o orçamento dela.
class BudgetStatus {
  const BudgetStatus({required this.cat, required this.limitCents, required this.spentCents});
  final String cat;
  final int limitCents;
  final int spentCents;

  int get remaining => limitCents - spentCents;
  bool get over => spentCents > limitCents;
  double get fraction => limitCents == 0 ? 0 : spentCents / limitCents;

  /// A partir de 80% já avisa.
  bool get warn => fraction >= 0.8;
}

class Ledger {
  const Ledger({
    required this.tx,
    required this.cards,
    required this.openBalanceCents,
    this.ai,
    this.payments = const [],
    this.trackedFrom,
    this.recurrences = const [],
    this.reminders = const ReminderConfig(),
    this.budgets = const {},
    this.customCategories = const [],
    this.lockOn = false,
    this.accounts = const [],
    this.transfers = const [],
  });

  final List<Tx> tx;
  final List<CardAccount> cards;
  final int openBalanceCents;

  /// Servidor de IA configurado no aparelho; nulo = só regras locais.
  final AiConfig? ai;

  /// Baixas de fatura já registradas.
  final List<InvoicePayment> payments;

  /// Faturas que vencem antes desta data (YYYY-MM-DD) não são acompanhadas.
  final String? trackedFrom;

  /// Lançamentos que se repetem todo mês.
  final List<Recurrence> recurrences;

  /// Lembretes de vencimento de fatura (ligado e quantos dias antes).
  final ReminderConfig reminders;

  /// Orçamento mensal por categoria de gasto (categoria → centavos).
  final Map<String, int> budgets;

  /// Contas além da principal e transferências entre contas.
  final List<Account> accounts;
  final List<Transfer> transfers;

  /// Bloqueio do app com Face ID / código do aparelho.
  final bool lockOn;

  /// Categorias criadas pelo usuário.
  final List<CustomCategory> customCategories;

  /// Categorias de gasto: as do app mais as suas.
  List<Category> get expenseCats => [
        ...expenseCategories.sublist(0, expenseCategories.length - 1),
        for (final c in customCategories)
          if (c.type == TxType.expense) Category(c.name, categoryColor(c.name)),
        expenseCategories.last, // "Outros" fica sempre por último
      ];

  /// Categorias de entrada: as do app mais as suas.
  List<Category> get incomeCats => [
        ...incomeCategories,
        for (final c in customCategories)
          if (c.type == TxType.income) Category(c.name, categoryColor(c.name)),
      ];

  /// Data em que o lançamento pesa no seu bolso. Compra no cartão pesa no
  /// vencimento da fatura em que cai (ex.: compra de 25/07 → fatura que vence
  /// 07/08, então conta em agosto); o resto vale na própria data. Cartão sem
  /// fechamento e vencimento informados usa a data da compra.
  String effectiveDate(Tx t) {
    if (!t.isExpense || t.pay == payAccount || t.pay == payCash) return t.date;
    final c = cards.where((c) => c.id == t.pay).firstOrNull;
    if (c == null || c.closingDay == null || c.dueDay == null) return t.date;
    return cycleOf(c, parseYmd(t.date)).due ?? t.date;
  }

  /// Lançamentos do mês, pela data de competência (veja [effectiveDate]).
  List<Tx> monthTx(String ym) =>
      tx.where((t) => ymOf(effectiveDate(t)) == ym).toList();

  /// Lançamentos que pesam num dia, pela data de competência.
  List<Tx> txOn(String date) => tx.where((t) => effectiveDate(t) == date).toList();

  /// Data real da compra. Numa compra parcelada, cada parcela guarda só a data
  /// do seu mês; a compra é a data da 1ª parcela (ou, se ela foi apagada, a
  /// data desta parcela recuada ao mês da compra).
  String purchaseDate(Tx t) {
    if (t.installmentNo <= 1 || t.groupId == null) return t.date;
    final first = tx.where((x) => x.groupId == t.groupId && x.installmentNo == 1).firstOrNull;
    if (first != null) return first.date;
    final d = parseYmd(t.date);
    final ym = addMonths('${d.year}-${d.month.toString().padLeft(2, '0')}', -(t.installmentNo - 1));
    final day = d.day > daysIn(ym) ? daysIn(ym) : d.day;
    return '$ym-${day.toString().padLeft(2, '0')}';
  }

  /// Texto da data de um lançamento em listas: sempre a data real da compra
  /// (uma parcela 7/8 de uma compra de junho mostra junho, não dezembro).
  String dateLabel(Tx t, DateTime now) => friendlyDate(purchaseDate(t), now);

  static int sum(Iterable<Tx> a) => a.fold(0, (s, t) => s + t.amountCents);

  /// Saldo = inicial + entradas − débitos − faturas pagas pela conta. Compras no
  /// crédito só abatem quando a fatura é paga; dinheiro em mãos não mexe aqui.
  int balance() => accountBalance(null, all: true);

  /// Saldo de uma conta ([id] nulo = principal). Com [all], soma todas as
  /// contas (as transferências se anulam).
  int accountBalance(String? id, {bool all = false}) {
    bool mine(String? a) => all || a == id;
    var b = 0;
    if (all) {
      b = openBalanceCents + accounts.fold(0, (s, a) => s + a.openBalanceCents);
    } else if (id == null) {
      b = openBalanceCents;
    } else {
      b = accounts.where((a) => a.id == id).firstOrNull?.openBalanceCents ?? 0;
    }
    for (final t in tx) {
      if (!mine(t.accountId)) continue;
      if (t.type == TxType.income) {
        b += t.amountCents;
      } else if (t.pay == payAccount) {
        b -= t.amountCents; // débito sai na hora; dinheiro e crédito não mexem no saldo
      }
    }
    // Pagar a fatura tira da conta (a menos que tenha sido com dinheiro em mãos).
    for (final p in payments) {
      if (p.source == payAccount && mine(p.accountId)) b -= p.amountCents;
    }
    if (!all) {
      for (final t in transfers) {
        if (t.to == id) b += t.amountCents;
        if (t.from == id) b -= t.amountCents;
      }
    }
    return b;
  }

  /// Nome de uma conta ([id] nulo = principal).
  String accountName(String? id) =>
      id == null ? 'Conta principal' : (accounts.where((a) => a.id == id).firstOrNull?.name ?? 'Conta');

  /// Ciclo de fatura que contém [ref] (ou o k-ésimo seguinte, com [offset]).
  /// A compra feita no dia do fechamento já vai para a fatura seguinte; a fatura
  /// abre no dia do fechamento anterior. Fechamento 31 em mês curto vale o
  /// último dia do mês. Sem fechamento informado, usa o mês de [ref].
  static InvoiceCycle cycleOf(CardAccount c, DateTime ref, {int offset = 0}) {
    final cd = c.closingDay;
    var ym = ymd(ref).substring(0, 7);
    String two(int n) => n.toString().padLeft(2, '0');
    if (cd == null) {
      final m = addMonths(ym, offset);
      return InvoiceCycle('$m-01', '$m-${two(daysIn(m))}', null);
    }
    // Dia de fechamento no mês [m]: dia 31 em fevereiro vale o último dia dele.
    int closeDay(String m) => cd > daysIn(m) ? daysIn(m) : cd;

    if (ref.day >= closeDay(ym)) ym = addMonths(ym, 1); // fecha no mês seguinte
    final closeYm = addMonths(ym, offset);
    final prevYm = addMonths(closeYm, -1);
    final closeDayNum = closeDay(closeYm);

    final cp = closeYm.split('-').map(int.parse).toList();
    final closeDate = DateTime(cp[0], cp[1], closeDayNum);
    final lastDay = DateTime(cp[0], cp[1], closeDayNum - 1); // véspera do fechamento
    final start = '$prevYm-${two(closeDay(prevYm))}';

    String? due;
    final dd = c.dueDay;
    if (dd != null) {
      // Vence no mesmo mês do fechamento se o dia for depois dele; senão no seguinte.
      final dueYm = dd > closeDayNum ? closeYm : addMonths(closeYm, 1);
      due = '$dueYm-${two(dd > daysIn(dueYm) ? daysIn(dueYm) : dd)}';
    }
    return InvoiceCycle(start, ymd(lastDay), due, closing: ymd(closeDate));
  }

  /// Primeiro dia (inclusive) do ciclo atual da fatura.
  static String cycleStart(int closingDay, DateTime now) =>
      cycleOf(CardAccount(id: '', name: '', closingDay: closingDay), now).start;

  /// Fatura estimada do ciclo atual (ou de um seguinte, com [offset]): soma das
  /// saídas no cartão dentro do ciclo, parcelas incluídas.
  int invoice(CardAccount c, DateTime now, {int offset = 0}) {
    final cy = cycleOf(c, now, offset: offset);
    return invoiceOf(c, cy);
  }

  int invoiceOf(CardAccount c, InvoiceCycle cy) => sum(tx.where((t) =>
      t.pay == c.id &&
      t.type == TxType.expense &&
      t.date.compareTo(cy.start) >= 0 &&
      t.date.compareTo(cy.end) <= 0));

  /// Compras do ciclo, da mais recente para a mais antiga.
  List<Tx> invoiceTx(CardAccount c, InvoiceCycle cy) => tx
      .where((t) =>
          t.pay == c.id &&
          t.type == TxType.expense &&
          t.date.compareTo(cy.start) >= 0 &&
          t.date.compareTo(cy.end) <= 0)
      .toList()
    ..sort((a, b) {
      final k = b.date.compareTo(a.date);
      return k != 0 ? k : b.id.compareTo(a.id);
    });

  /// Quanto já foi pago de uma fatura (cartão + vencimento).
  int paidOf(CardAccount c, InvoiceCycle cy) {
    final due = cy.due;
    if (due == null) return 0;
    return payments
        .where((p) => p.cardId == c.id && p.dueDate == due)
        .fold(0, (s, p) => s + p.amountCents);
  }

  List<InvoicePayment> paymentsOf(CardAccount c, InvoiceCycle cy) {
    final due = cy.due;
    if (due == null) return const [];
    return payments.where((p) => p.cardId == c.id && p.dueDate == due).toList();
  }

  /// Situação de uma fatura em [now]: aberta, a pagar (fechada, vencendo, vence
  /// hoje, vencida), paga ou vazia.
  InvoiceInfo invoiceInfo(CardAccount c, InvoiceCycle cy, DateTime now, {int offset = 0}) {
    final today = ymd(now);
    final total = invoiceOf(c, cy);
    final paid = paidOf(c, cy);
    final closed = cy.closing != null && cy.closing!.compareTo(today) <= 0;
    int? days;
    if (cy.due != null) {
      DateTime utc(DateTime d) => DateTime.utc(d.year, d.month, d.day);
      days = utc(parseYmd(cy.due!)).difference(utc(now)).inDays;
    }
    final InvoiceStatus status;
    if (!closed) {
      status = InvoiceStatus.open;
    } else if (total == 0) {
      status = InvoiceStatus.empty;
    } else if (paid >= total) {
      status = InvoiceStatus.paid;
    } else if (days == null) {
      status = InvoiceStatus.closed;
    } else if (days < 0) {
      status = InvoiceStatus.overdue;
    } else if (days == 0) {
      status = InvoiceStatus.dueToday;
    } else if (days <= InvoiceInfo.soonDays) {
      status = InvoiceStatus.dueSoon;
    } else {
      status = InvoiceStatus.closed;
    }
    return InvoiceInfo(
        card: c, cycle: cy, total: total, paid: paid, status: status, daysToDue: days, offset: offset);
  }

  /// Faturas fechadas, acompanhadas e ainda não pagas, de todos os cartões,
  /// da que vence primeiro para a que vence depois (as vencidas vêm antes).
  List<InvoiceInfo> pendingInvoices(DateTime now) {
    final out = <InvoiceInfo>[];
    final from = trackedFrom ?? ymd(now);
    for (final c in cards) {
      if (c.isIncomplete) continue;
      for (var k = -1; k >= -36; k--) {
        final cy = cycleOf(c, now, offset: k);
        final due = cy.due;
        if (due == null || due.compareTo(from) < 0) break; // antes do acompanhamento
        final info = invoiceInfo(c, cy, now, offset: k);
        if (info.isPending) out.add(info);
      }
    }
    out.sort((a, b) => a.cycle.due!.compareTo(b.cycle.due!));
    return out;
  }

  /// Faturas de um cartão para mostrar: as fechadas ainda a pagar (da mais antiga
  /// para a mais nova), a última fechada se já foi paga, e a aberta com as duas
  /// seguintes.
  List<InvoiceInfo> cardInvoices(CardAccount c, DateTime now) {
    final out = <InvoiceInfo>[];
    if (!c.isIncomplete) {
      final from = trackedFrom ?? ymd(now);
      for (var k = -1; k >= -36; k--) {
        final cy = cycleOf(c, now, offset: k);
        final due = cy.due;
        if (due == null || due.compareTo(from) < 0) break;
        final info = invoiceInfo(c, cy, now, offset: k);
        if (info.isPending || (k == -1 && info.status == InvoiceStatus.paid)) out.insert(0, info);
      }
    }
    for (var k = 0; k <= 2; k++) {
      out.add(invoiceInfo(c, cycleOf(c, now, offset: k), now, offset: k));
    }
    return out;
  }

  /// A fatura que o cartão precisa pagar primeiro (a mais antiga em aberto).
  InvoiceInfo? nextToPay(CardAccount c, DateTime now) =>
      pendingInvoices(now).where((i) => i.card.id == c.id).firstOrNull;

  /// Quanto do limite do cartão já está comprometido: o que falta pagar das
  /// faturas fechadas, a fatura aberta e as parcelas das faturas seguintes.
  int cardUsed(CardAccount c, DateTime now) {
    if (c.isIncomplete) return invoice(c, now);
    final closed = pendingInvoices(now)
        .where((i) => i.card.id == c.id)
        .fold(0, (s, i) => s + i.remaining);
    final open = invoiceInfo(c, cycleOf(c, now), now);
    final openLeft = open.total - open.paid;
    return closed + (openLeft < 0 ? 0 : openLeft) + committedInstallments(c, now);
  }

  /// Limite menos o comprometido; negativo = acima do limite. Nulo sem limite.
  int? cardAvailable(CardAccount c, DateTime now) =>
      c.limitCents == null ? null : c.limitCents! - cardUsed(c, now);

  /// Total ainda a pagar nas faturas fechadas.
  int pendingTotal(DateTime now) =>
      pendingInvoices(now).fold(0, (s, i) => s + i.remaining);

  /// Parcelas que estão nas faturas DEPOIS da aberta (a aberta e a fechada já
  /// aparecem nos seus próprios valores).
  int committedInstallments(CardAccount c, DateTime now) {
    final open = cycleOf(c, now);
    return sum(tx.where((t) =>
        t.pay == c.id && t.isInstallment && t.date.compareTo(open.end) > 0));
  }

  /// A compra a que [t] pertence: ele mesmo, ou todas as parcelas do grupo.
  PurchaseRef purchaseOf(Tx t) {
    final parts = t.groupId == null
        ? [t]
        : (tx.where((x) => x.groupId == t.groupId).toList()
          ..sort((a, b) => a.installmentNo.compareTo(b.installmentNo)));
    final first = parts.first;
    final complete = t.groupId == null ||
        (parts.length == first.installmentTotal &&
            [for (var i = 0; i < parts.length; i++) parts[i].installmentNo == i + 1]
                .every((ok) => ok));
    return PurchaseRef(
      ids: [for (final p in parts) p.id],
      groupId: t.groupId,
      date: first.date,
      type: first.type,
      totalCents: sum(parts),
      desc: first.desc,
      cat: first.cat,
      pay: first.pay,
      installments: parts.length > 1 ? first.installmentTotal : 1,
      complete: complete,
      viaCard: first.viaCard,
      accountId: first.accountId,
    );
  }

  /// Variação percentual arredondada; null se a base for zero.
  static int? pct(int current, int previous) =>
      previous > 0 ? ((current - previous) / previous * 100).round() : null;

  MonthSummary summary(String ym) {
    final out = monthTx(ym).where((t) => t.isExpense).toList();
    final prev = monthTx(addMonths(ym, -1)).where((t) => t.isExpense).toList();
    final map = <String, CategoryTotal>{};
    for (final t in out) {
      final c = map.putIfAbsent(t.cat, () => CategoryTotal(t.cat));
      c.cents += t.amountCents;
      c.count++;
    }
    for (final t in prev) {
      map[t.cat]?.prevCents += t.amountCents;
    }
    final list = map.values.toList()
      ..sort((a, b) => b.cents.compareTo(a.cents));
    return MonthSummary(sum(out), sum(prev), list);
  }

  /// Os 12 meses de [year] com entradas e saídas.
  List<MonthTotals> yearMonths(int year) => [
        for (var m = 1; m <= 12; m++)
          () {
            final ym = '$year-${m.toString().padLeft(2, '0')}';
            final mt = monthTx(ym);
            return MonthTotals(
              ym,
              sum(mt.where((t) => t.isExpense)),
              sum(mt.where((t) => t.type == TxType.income)),
            );
          }(),
      ];

  /// Gasto do ano por categoria, da maior para a menor.
  List<CategoryTotal> yearCategories(int year) {
    final map = <String, CategoryTotal>{};
    for (final t in tx.where((t) => t.isExpense && effectiveDate(t).startsWith('$year-'))) {
      final c = map.putIfAbsent(t.cat, () => CategoryTotal(t.cat));
      c.cents += t.amountCents;
      c.count++;
    }
    return map.values.toList()..sort((a, b) => b.cents.compareTo(a.cents));
  }

  /// Situação de cada orçamento no mês [ym], do mais estourado ao mais folgado.
  List<BudgetStatus> budgetStatuses(String ym) {
    final spent = {for (final c in summary(ym).categories) c.cat: c.cents};
    final out = [
      for (final e in budgets.entries)
        BudgetStatus(cat: e.key, limitCents: e.value, spentCents: spent[e.key] ?? 0),
    ]..sort((a, b) {
        final k = b.fraction.compareTo(a.fraction);
        return k != 0 ? k : a.cat.compareTo(b.cat);
      });
    return out;
  }

  /// Gasto por dia (YYYY-MM-DD → centavos) para o mapa de calor.
  Map<String, int> dailySpend(String ym) {
    final m = <String, int>{};
    for (final t in monthTx(ym).where((t) => t.isExpense)) {
      final d = effectiveDate(t);
      m[d] = (m[d] ?? 0) + t.amountCents;
    }
    return m;
  }
}
