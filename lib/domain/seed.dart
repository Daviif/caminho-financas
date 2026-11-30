import '../core/dates.dart';
import 'models.dart';

class SeedData {
  SeedData(this.tx, this.cards, this.openBalanceCents);
  final List<Tx> tx;
  final List<CardAccount> cards;
  final int openBalanceCents;
}

/// Dados de exemplo equivalentes ao protótipo. Determinístico para o mesmo "hoje".
SeedData buildSeed(DateTime now) {
  var state = 42;
  double rnd() {
    // LCG de 32 bits
    state = (state * 1664525 + 1013904223) & 0xFFFFFFFF;
    return state / 4294967296;
  }

  final tdy = ymd(now);
  final cur = tdy.substring(0, 7);
  final prev = addMonths(cur, -1);
  final out = <Tx>[];
  var id = 1;
  void add(String date, TxType type, int cents, String desc, String cat, String pay) {
    if (date.compareTo(tdy) <= 0) {
      out.add(Tx(id: id++, date: date, type: type, amountCents: cents, desc: desc, cat: cat, pay: pay));
    }
  }

  const templates = [
    ('Almoço', 'Alimentação', 22, 48),
    ('Mercado', 'Alimentação', 60, 320),
    ('Uber', 'Transporte', 14, 42),
    ('Café', 'Alimentação', 6, 18),
    ('Compra online', 'Compras online', 40, 260),
    ('Cinema', 'Lazer', 30, 90),
    ('Farmácia', 'Saúde', 20, 110),
    ('Camisa', 'Vestuário', 60, 180),
  ];

  for (final ym in [prev, cur]) {
    add('$ym-05', TxType.income, 485000, 'Salário', 'Salário', payAccount);
    add('$ym-06', TxType.expense, 50000, 'Aporte mensal', 'Investimentos', payAccount);
    add('$ym-08', TxType.expense, 140000, 'Aluguel', 'Casa', payAccount);
    add('$ym-10', TxType.expense, 12990, 'Internet', 'Casa', payAccount);
    add('$ym-12', TxType.expense, 5590, 'Streaming', 'Assinaturas', 'c1');
    add('$ym-15', TxType.expense, 3990, 'Música', 'Assinaturas', 'c2');
    for (var d = 1; d <= daysIn(ym); d++) {
      final date = '$ym-${d.toString().padLeft(2, '0')}';
      if (date.compareTo(tdy) > 0) break;
      final n = rnd() < .35 ? 0 : (rnd() < .75 ? 1 : 2);
      for (var k = 0; k < n; k++) {
        final t = templates[(rnd() * templates.length).floor()];
        final cents = ((t.$3 + rnd() * (t.$4 - t.$3)) * 100).round();
        final pay = rnd() < .4 ? (rnd() < .5 ? 'c1' : 'c2') : payAccount;
        add(date, TxType.expense, cents, t.$1, t.$2, pay);
      }
    }
  }

  return SeedData(
    out,
    const [
      CardAccount(id: 'c1', name: 'Cartão Azul', closingDay: 12),
      CardAccount(id: 'c2', name: 'Cartão Roxo'),
    ],
    230000,
  );
}
