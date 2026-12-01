import '../core/dates.dart';
import 'ai_config.dart';
import 'models.dart';

/// Intervalo (inclusive) de uma fatura e a data de vencimento, se conhecida.
class InvoiceCycle {
  const InvoiceCycle(this.start, this.end, this.due);
  final String start; // YYYY-MM-DD
  final String end; // dia do fechamento
  final String? due; // YYYY-MM-DD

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
  String toString() => 'InvoiceCycle($start..$end, vence $due)';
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
class Ledger {
  const Ledger({
    required this.tx,
    required this.cards,
    required this.openBalanceCents,
    this.ai,
  });

  final List<Tx> tx;
  final List<CardAccount> cards;
  final int openBalanceCents;

  /// Servidor de IA configurado no aparelho; nulo = só regras locais.
  final AiConfig? ai;

  List<Tx> monthTx(String ym) =>
      tx.where((t) => ymOf(t.date) == ym).toList();

  static int sum(Iterable<Tx> a) => a.fold(0, (s, t) => s + t.amountCents);

  /// Saldo = inicial + entradas − saídas pagas na conta. Cartão não abate.
  int balance() {
    var b = openBalanceCents;
    for (final t in tx) {
      if (t.type == TxType.income) {
        b += t.amountCents;
      } else if (t.pay == payAccount) {
        b -= t.amountCents;
      }
    }
    return b;
  }

  /// Ciclo de fatura que contém [ref] (ou o k-ésimo seguinte, com [offset]).
  /// O dia do fechamento ainda pertence à fatura que fecha; a próxima começa
  /// no dia seguinte. Sem fechamento informado, usa o mês de [ref].
  static InvoiceCycle cycleOf(CardAccount c, DateTime ref, {int offset = 0}) {
    final cd = c.closingDay;
    var ym = ymd(ref).substring(0, 7);
    if (cd == null) {
      final m = addMonths(ym, offset);
      return InvoiceCycle('$m-01', '$m-${daysIn(m).toString().padLeft(2, '0')}', null);
    }
    if (ref.day > cd) ym = addMonths(ym, 1); // mês em que esta fatura fecha
    final endYm = addMonths(ym, offset);
    final startYm = addMonths(endYm, -1);
    String two(int n) => n.toString().padLeft(2, '0');
    String? due;
    final dd = c.dueDay;
    if (dd != null) {
      // Vence no mesmo mês do fechamento se o dia for depois dele; senão no seguinte.
      final dueYm = dd > cd ? endYm : addMonths(endYm, 1);
      due = '$dueYm-${two(dd > daysIn(dueYm) ? daysIn(dueYm) : dd)}';
    }
    return InvoiceCycle('$startYm-${two(cd + 1)}', '$endYm-${two(cd)}', due);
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

  /// Parcelas futuras ainda por vir (data depois de [now]) neste cartão.
  int committedInstallments(CardAccount c, DateTime now) => sum(tx.where((t) =>
      t.pay == c.id && t.isInstallment && t.date.compareTo(ymd(now)) > 0));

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

  /// Gasto por dia (YYYY-MM-DD → centavos) para o mapa de calor.
  Map<String, int> dailySpend(String ym) {
    final m = <String, int>{};
    for (final t in monthTx(ym).where((t) => t.isExpense)) {
      m[t.date] = (m[t.date] ?? 0) + t.amountCents;
    }
    return m;
  }
}
