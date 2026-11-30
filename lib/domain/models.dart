enum TxType {
  income('in'),
  expense('out');

  const TxType(this.code);
  final String code;
  static TxType fromCode(String c) => c == 'in' ? income : expense;
}

/// Identificador de "pagamento na conta".
const payAccount = 'acc';

class Tx {
  const Tx({
    required this.id,
    required this.date,
    required this.type,
    required this.amountCents,
    required this.desc,
    required this.cat,
    required this.pay,
    this.installmentNo = 1,
    this.installmentTotal = 1,
    this.groupId,
  });

  final int id;
  final String date; // YYYY-MM-DD
  final TxType type;
  final int amountCents;
  final String desc;
  final String cat;
  final String pay; // 'acc' ou id do cartão

  /// Compra parcelada no crédito: cada parcela é um lançamento, na data em que
  /// cai na fatura. `installmentNo` de `installmentTotal`.
  final int installmentNo;
  final int installmentTotal;
  final String? groupId; // liga as parcelas de uma mesma compra

  bool get isExpense => type == TxType.expense;
  bool get isInstallment => installmentTotal > 1;
}

/// Cores que o usuário pode escolher para identificar um cartão.
const cardColors = [
  0xFF6FA8F2, 0xFFB58AF2, 0xFF4CC3A0, 0xFFF2B84B,
  0xFFF27FB5, 0xFFF2735F, 0xFF7DD3E8, 0xFFC6D36A,
];

class CardAccount {
  const CardAccount({
    required this.id,
    required this.name,
    this.closingDay,
    this.dueDay,
    this.color = 0xFF6FA8F2,
  });
  final String id;
  final String name;
  final int? closingDay; // 1..28: dia em que a fatura fecha
  final int? dueDay; // 1..31: dia do vencimento (limitado ao último dia do mês)
  final int color;

  /// Falta algo para estimar e lembrar a fatura.
  bool get isIncomplete => closingDay == null || dueDay == null;

  CardAccount copyWith({String? name, int? closingDay, int? dueDay, int? color}) =>
      CardAccount(
        id: id,
        name: name ?? this.name,
        closingDay: closingDay ?? this.closingDay,
        dueDay: dueDay ?? this.dueDay,
        color: color ?? this.color,
      );
}

class Category {
  const Category(this.name, this.color);
  final String name;
  final int color; // 0xAARRGGBB
}

const expenseCategories = [
  Category('Alimentação', 0xFFF2B84B),
  Category('Casa', 0xFF6FA8F2),
  Category('Compras online', 0xFFB58AF2),
  Category('Vestuário', 0xFFF27FB5),
  Category('Transporte', 0xFF4CC3A0),
  Category('Lazer', 0xFFF2735F),
  Category('Assinaturas', 0xFF7DD3E8),
  Category('Serviços', 0xFFC6D36A),
  Category('Saúde', 0xFF9FE0A0),
  Category('Investimentos', 0xFFE0A06A),
  Category('Transferência', 0xFF8E99AD),
  Category('Impostos e taxas', 0xFFD98A8A),
  Category('Outros', 0xFF6B7588),
];

const incomeCategories = [
  Category('Salário', 0xFF4CC3A0),
  Category('Extra', 0xFF7DD3E8),
  Category('Rendimentos', 0xFFC6D36A),
];

int categoryColor(String name) {
  for (final c in [...expenseCategories, ...incomeCategories]) {
    if (c.name == name) return c.color;
  }
  return 0xFF6B7588;
}
