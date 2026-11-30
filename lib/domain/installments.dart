import '../core/dates.dart';

/// Máximo de parcelas aceito no lançamento.
const maxInstallments = 24;

/// Divide [totalCents] em [n] parcelas. As parcelas são iguais; os centavos
/// que sobram vão para a primeira (como nas faturas de banco).
/// Ex.: 1000 em 3x → [334, 333, 333]. A soma é sempre exatamente o total.
List<int> splitInstallments(int totalCents, int n) {
  if (n < 1) throw ArgumentError.value(n, 'n', 'mínimo 1 parcela');
  final base = totalCents ~/ n;
  final rest = totalCents - base * n;
  return [for (var i = 0; i < n; i++) i == 0 ? base + rest : base];
}

/// Data da parcela de índice [index] (0 = a própria compra): mesmo dia nos
/// meses seguintes, limitado ao último dia do mês (31/jan → 28/fev).
String installmentDate(String purchaseDate, int index) {
  final d = parseYmd(purchaseDate);
  final ym = addMonths('${d.year}-${d.month.toString().padLeft(2, '0')}', index);
  final day = d.day > daysIn(ym) ? daysIn(ym) : d.day;
  return '$ym-${day.toString().padLeft(2, '0')}';
}
