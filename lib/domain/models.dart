enum TxType {
  income('in'),
  expense('out');

  const TxType(this.code);
  final String code;
  static TxType fromCode(String c) => c == 'in' ? income : expense;
}

/// Identificador de "pagamento na conta".
const payAccount = 'acc';

/// Pagamento em dinheiro: conta no mês da compra, mas não mexe no saldo da conta.
const payCash = 'cash';

/// Como o pagamento pela conta aparece para o usuário: saída da conta é débito
/// (sai do saldo na hora e conta no mês da compra); o dinheiro que entra vai para a "Conta".
String accountLabel(TxType type) => type == TxType.income ? 'Conta' : 'Débito';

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
    this.viaCard,
    this.recurrenceId,
    this.accountId,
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

  /// Débito feito com o cartão X: sai da conta na hora (pay = conta), mas guarda
  /// qual cartão foi usado.
  final String? viaCard;

  /// Veio de um lançamento recorrente (a regra pode ter sido parada depois).
  final int? recurrenceId;

  /// Conta em que entrou/saiu (nulo = principal). Só vale para entrada e débito.
  final String? accountId;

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
    this.limitCents,
  });
  final String id;
  final String name;
  final int? closingDay; // 1..28: dia em que a fatura fecha
  final int? dueDay; // 1..31: dia do vencimento (limitado ao último dia do mês)
  final int color;

  /// Limite do cartão em centavos; nulo = não informado.
  final int? limitCents;

  /// Falta algo para estimar e lembrar a fatura.
  bool get isIncomplete => closingDay == null || dueDay == null;

  CardAccount copyWith({String? name, int? closingDay, int? dueDay, int? color, int? limitCents}) =>
      CardAccount(
        id: id,
        name: name ?? this.name,
        closingDay: closingDay ?? this.closingDay,
        dueDay: dueDay ?? this.dueDay,
        color: color ?? this.color,
        limitCents: limitCents ?? this.limitCents,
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

const _customPalette = [
  0xFFE8A0BF, 0xFF8FD3C1, 0xFFA6B1F5, 0xFFF0C987,
  0xFF9AD0F5, 0xFFD7A3F0, 0xFFF29E7A, 0xFFB8D98A,
];

/// Categoria criada pelo usuário.
class CustomCategory {
  const CustomCategory(this.name, this.type);
  final String name;
  final TxType type;
}

int categoryColor(String name) {
  for (final c in [...expenseCategories, ...incomeCategories]) {
    if (c.name == name) return c.color;
  }
  // Categoria própria: cor estável derivada do nome.
  var h = 0;
  for (final u in name.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return _customPalette[h % _customPalette.length];
}

/// Uma compra como o usuário a enxerga: um lançamento simples ou todas as
/// parcelas de uma compra parcelada. É o que se edita ou apaga de uma vez.
class PurchaseRef {
  const PurchaseRef({
    required this.ids,
    required this.date,
    required this.type,
    required this.totalCents,
    required this.desc,
    required this.cat,
    required this.pay,
    required this.installments,
    this.groupId,
    this.complete = true,
    this.viaCard,
    this.accountId,
  });

  final List<int> ids; // linhas do banco que formam a compra
  final String? groupId;
  final String date; // data da compra (1ª parcela)
  final TxType type;
  final int totalCents; // soma das parcelas
  final String desc;
  final String cat;
  final String pay;
  final int installments;

  /// Falso quando alguma parcela foi apagada: a compra não pode mais ser
  /// editada como um todo (só apagada), pois não dá para reconstruí-la.
  final bool complete;
  final String? viaCard; // cartão usado no débito, se houver
  final String? accountId; // conta (nulo = principal)
}

/// Pagamento (baixa) de uma fatura de cartão. A fatura é identificada pelo
/// cartão e pela data de vencimento. Pagar a fatura NÃO é um gasto novo (a
/// compra já contou); só tira dinheiro da conta (ou do dinheiro em mãos).
class InvoicePayment {
  const InvoicePayment({
    required this.id,
    required this.cardId,
    required this.dueDate,
    required this.amountCents,
    required this.paidDate,
    this.source = payAccount,
    this.accountId,
  });
  final int id;
  final String cardId;
  final String dueDate; // YYYY-MM-DD da fatura paga
  final int amountCents;
  final String paidDate; // quando foi pago
  final String source; // payAccount (sai do saldo) ou payCash (dinheiro em mãos)
  final String? accountId; // conta de onde saiu (nulo = principal)
}

/// Como o pagamento de um lançamento aparece para o usuário.
String paymentLabel(Tx t, List<CardAccount> cards) {
  if (t.type == TxType.income) return 'Conta';
  if (t.pay == payCash) return 'Dinheiro';
  if (t.pay == payAccount) {
    final c = cards.where((c) => c.id == t.viaCard).firstOrNull;
    return c != null ? 'Débito · ${c.name}' : 'Débito';
  }
  return cards.where((c) => c.id == t.pay).firstOrNull?.name ?? 'Cartão';
}

/// Regra de um lançamento que se repete todo mês (aluguel, assinatura, salário).
class Recurrence {
  const Recurrence({
    required this.id,
    required this.type,
    required this.amountCents,
    required this.desc,
    required this.cat,
    required this.pay,
    this.viaCard,
    required this.day,
    required this.startMonth,
    required this.lastMonth,
    this.accountId,
  });

  final int id;
  final TxType type;
  final int amountCents;
  final String desc;
  final String cat;
  final String pay; // 'acc' | 'cash' | id do cartão
  final String? viaCard;
  final int day; // 1–31
  final String startMonth; // YYYY-MM
  final String lastMonth; // YYYY-MM do último lançamento gerado
  final String? accountId;
}

/// Conta além da principal.
class Account {
  const Account({required this.id, required this.name, required this.openBalanceCents});
  final String id;
  final String name;
  final int openBalanceCents;
}

/// Transferência entre contas (nulo = conta principal).
class Transfer {
  const Transfer({
    required this.id,
    required this.date,
    required this.from,
    required this.to,
    required this.amountCents,
  });
  final int id;
  final String date;
  final String? from;
  final String? to;
  final int amountCents;
}
