import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/search.dart';
import 'package:flutter_test/flutter_test.dart';

const nu = CardAccount(id: 'nu', name: 'Nubank', closingDay: 10, dueDay: 17, color: 1);
const it = CardAccount(id: 'it', name: 'Itaú', closingDay: 5, dueDay: 12, color: 2);

Tx t(int id, String date, int cents, String desc, String cat,
        {String pay = 'acc', TxType type = TxType.expense, String? via}) =>
    Tx(id: id, date: date, type: type, amountCents: cents, desc: desc, cat: cat, pay: pay, viaCard: via);

final now = DateTime(2026, 3, 20);

Ledger ledger(List<Tx> tx) => Ledger(tx: tx, cards: const [nu, it], openBalanceCents: 0, trackedFrom: '2026-01-01');

List<int> ids(List<Tx> r) => r.map((x) => x.id).toList();

void main() {
  final all = ledger([
    t(1, '2026-03-18', 4590, 'Café da manhã', 'Alimentação'),
    t(2, '2026-03-10', 150000, 'Aluguel', 'Casa', pay: 'cash'),
    t(3, '2026-02-25', 32000, 'Notebook', 'Compras online', pay: 'nu'),
    t(4, '2026-02-01', 500000, 'Salário', 'Salário', type: TxType.income),
    t(5, '2025-12-30', 1000, 'Pão', 'Alimentação', via: 'it'),
    t(6, '2026-03-20', 4590, 'Almoço', 'Alimentação', pay: 'it'),
  ]);

  test('sem filtros devolve tudo, do mais recente para o mais antigo', () {
    expect(ids(searchTx(all, const TxFilter(), now)), [6, 1, 2, 3, 4, 5]);
  });

  test('busca ignora acento e maiúsculas', () {
    expect(ids(searchTx(all, const TxFilter(query: 'cafe'), now)), [1]);
    expect(ids(searchTx(all, const TxFilter(query: 'SALARIO'), now)), [4]);
    expect(ids(searchTx(all, const TxFilter(query: 'alimentacao'), now)), [6, 1, 5]);
  });

  test('busca por forma de pagamento e por nome do cartão', () {
    expect(ids(searchTx(all, const TxFilter(query: 'nubank'), now)), [3]);
    expect(ids(searchTx(all, const TxFilter(query: 'dinheiro'), now)), [2]);
    expect(ids(searchTx(all, const TxFilter(query: 'itau'), now)), [6, 5]); // crédito e débito pelo cartão
  });

  test('busca por valor, com e sem ponto de milhar', () {
    expect(ids(searchTx(all, const TxFilter(query: '45,90'), now)), [6, 1]);
    expect(ids(searchTx(all, const TxFilter(query: '1.500'), now)), [2]);
    expect(ids(searchTx(all, const TxFilter(query: '1500,00'), now)), [2]);
  });

  test('várias palavras: todas precisam aparecer', () {
    expect(ids(searchTx(all, const TxFilter(query: 'alimentacao itau'), now)), [6, 5]);
    expect(searchTx(all, const TxFilter(query: 'cafe aluguel'), now), isEmpty);
  });

  test('tipo', () {
    expect(ids(searchTx(all, const TxFilter(kind: KindFilter.income), now)), [4]);
    expect(ids(searchTx(all, const TxFilter(kind: KindFilter.expense), now)), [6, 1, 2, 3, 5]);
  });

  test('categoria', () {
    expect(ids(searchTx(all, const TxFilter(category: 'Casa'), now)), [2]);
  });

  test('pagamento: conta, dinheiro e cartão (crédito e débito pelo cartão)', () {
    expect(ids(searchTx(all, const TxFilter(pay: payAccount), now)), [1, 5]); // entrada não é "débito"
    expect(ids(searchTx(all, const TxFilter(pay: payCash), now)), [2]);
    expect(ids(searchTx(all, const TxFilter(pay: 'it'), now)), [6, 5]);
    expect(ids(searchTx(all, const TxFilter(pay: 'nu'), now)), [3]);
  });

  test('períodos', () {
    expect(ids(searchTx(all, const TxFilter(period: PeriodFilter.thisMonth), now)), [6, 1, 2]);
    expect(ids(searchTx(all, const TxFilter(period: PeriodFilter.lastMonth), now)), [3, 4]);
    expect(ids(searchTx(all, const TxFilter(period: PeriodFilter.last30), now)), [6, 1, 2, 3]);
    expect(ids(searchTx(all, const TxFilter(period: PeriodFilter.thisYear), now)), [6, 1, 2, 3, 4]);
  });

  test('filtros se combinam', () {
    final r = searchTx(
        all, const TxFilter(query: 'a', kind: KindFilter.expense, period: PeriodFilter.thisMonth, category: 'Alimentação'), now);
    expect(ids(r), [6, 1]);
  });

  test('cada parcela aparece como uma linha', () {
    final l = ledger([
      for (var i = 0; i < 3; i++)
        Tx(id: 10 + i, date: '2026-0${1 + i}-05', type: TxType.expense, amountCents: 1000, desc: 'TV',
            cat: 'Compras online', pay: 'nu', installmentNo: i + 1, installmentTotal: 3, groupId: 'g'),
    ]);
    // a compra foi em 05/01; só a 1ª parcela está em janeiro, mas todas pertencem a janeiro
    final r = searchTx(l, const TxFilter(period: PeriodFilter.thisYear), now);
    expect(r.length, 3);
    expect(TxFilter().isEmpty, isTrue);
    expect(const TxFilter(query: ' ').isEmpty, isTrue);
    expect(const TxFilter(pay: 'nu').isEmpty, isFalse);
  });
}
