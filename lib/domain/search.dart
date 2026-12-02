import '../core/dates.dart';
import '../core/money.dart';
import 'ledger.dart';
import 'models.dart';

enum KindFilter { all, expense, income }

enum PeriodFilter { all, thisMonth, lastMonth, last30, thisYear }

/// Filtros da lista completa de lançamentos.
class TxFilter {
  const TxFilter({
    this.query = '',
    this.kind = KindFilter.all,
    this.period = PeriodFilter.all,
    this.category,
    this.pay,
  });

  final String query;
  final KindFilter kind;
  final PeriodFilter period;
  final String? category;

  /// null = qualquer; [payAccount], [payCash] ou o id de um cartão.
  final String? pay;

  bool get isEmpty =>
      query.trim().isEmpty &&
      kind == KindFilter.all &&
      period == PeriodFilter.all &&
      category == null &&
      pay == null;

  TxFilter copyWith({
    String? query,
    KindFilter? kind,
    PeriodFilter? period,
    String? category,
    String? pay,
    bool clearCategory = false,
    bool clearPay = false,
  }) =>
      TxFilter(
        query: query ?? this.query,
        kind: kind ?? this.kind,
        period: period ?? this.period,
        category: clearCategory ? null : (category ?? this.category),
        pay: clearPay ? null : (pay ?? this.pay),
      );
}

const _from = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
const _to = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';

/// Minúsculas e sem acento, para "cafe" achar "Café".
String normalizeText(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    final i = _from.indexOf(c);
    b.write(i >= 0 ? _to[i] : c);
  }
  return b.toString().toLowerCase();
}

/// Valor sem "R$", nos dois jeitos de digitar: "1500,00" e "1.500,00".
String _amountTexts(int cents) {
  final plain = '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';
  return '$plain ${brl(cents).replaceFirst('R\$ ', '')}';
}

/// Lançamentos que passam nos filtros, do mais recente para o mais antigo
/// pela data real da compra. Cada palavra da busca precisa aparecer na
/// descrição, categoria, forma de pagamento ou valor.
List<Tx> searchTx(Ledger l, TxFilter f, DateTime now) {
  final tokens = normalizeText(f.query).split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  final today = ymd(now);
  final thisMonth = today.substring(0, 7);
  final lastMonth = addMonths(thisMonth, -1);
  final from30 = ymd(DateTime(now.year, now.month, now.day - 30));

  bool inPeriod(String date) => switch (f.period) {
        PeriodFilter.all => true,
        PeriodFilter.thisMonth => date.startsWith(thisMonth),
        PeriodFilter.lastMonth => date.startsWith(lastMonth),
        PeriodFilter.last30 => date.compareTo(from30) >= 0 && date.compareTo(today) <= 0,
        PeriodFilter.thisYear => date.startsWith('${now.year}-'),
      };

  bool matchesPay(Tx t, String p) {
    if (p == payAccount) return t.pay == payAccount && t.type == TxType.expense;
    if (p == payCash) return t.pay == payCash;
    return t.pay == p || t.viaCard == p;
  }

  final out = <Tx>[];
  for (final t in l.tx) {
    if (f.kind == KindFilter.expense && !t.isExpense) continue;
    if (f.kind == KindFilter.income && t.type != TxType.income) continue;
    if (f.category != null && t.cat != f.category) continue;
    if (f.pay != null && !matchesPay(t, f.pay!)) continue;
    if (!inPeriod(l.purchaseDate(t))) continue;
    if (tokens.isNotEmpty) {
      final hay = normalizeText('${t.desc} ${t.cat} ${paymentLabel(t, l.cards)} ${_amountTexts(t.amountCents)}');
      if (!tokens.every(hay.contains)) continue;
    }
    out.add(t);
  }
  out.sort((a, b) {
    final k = l.purchaseDate(b).compareTo(l.purchaseDate(a));
    return k != 0 ? k : b.id.compareTo(a.id);
  });
  return out;
}
