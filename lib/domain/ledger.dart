import '../core/dates.dart';
import 'models.dart';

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
  });

  final List<Tx> tx;
  final List<CardAccount> cards;
  final int openBalanceCents;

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

  /// Primeiro dia (inclusive) do ciclo atual da fatura: dia seguinte ao
  /// último fechamento.
  static String cycleStart(int closingDay, DateTime now) {
    final start = now.day > closingDay
        ? DateTime(now.year, now.month, closingDay + 1)
        : DateTime(now.year, now.month - 1, closingDay + 1);
    return ymd(start);
  }

  /// Fatura estimada. Sem fechamento, usa o mês corrente.
  int invoice(CardAccount c, DateTime now) {
    final from = c.closingDay != null
        ? cycleStart(c.closingDay!, now)
        : '${ymd(now).substring(0, 7)}-01';
    return sum(tx.where(
        (t) => t.pay == c.id && t.type == TxType.expense && t.date.compareTo(from) >= 0));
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
