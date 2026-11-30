import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final cards = [
    const CardAccount(id: 'c1', name: 'Nubank', closingDay: 12),
    const CardAccount(id: 'c2', name: 'Itaú'),
  ];
  final parser = RulePhraseParser(clock: () => DateTime(2026, 3, 1));

  ParsedPhrase p(String s) => parser.parseSync(s, cards)!;

  test('20 café no nubank', () {
    final r = p('20 café no nubank');
    expect(r.type, TxType.expense);
    expect(r.amountCents, 2000);
    expect(r.cat, 'Alimentação');
    expect(r.pay, 'c1');
    expect(r.desc, 'Café');
    expect(r.date, '2026-03-01');
  });

  test('gastei 45,90 no mercado', () {
    final r = p('gastei 45,90 no mercado');
    expect(r.amountCents, 4590);
    expect(r.cat, 'Alimentação');
    expect(r.pay, payAccount);
    expect(r.desc, 'Mercado');
  });

  test('recebi 3.000 salário', () {
    final r = p('recebi 3.000 salário');
    expect(r.type, TxType.income);
    expect(r.amountCents, 300000);
    expect(r.cat, 'Salário');
    expect(r.desc, 'Salário');
  });

  test('ontem 120 uber', () {
    final r = p('ontem 120 uber');
    expect(r.amountCents, 12000);
    expect(r.cat, 'Transporte');
    expect(r.date, '2026-02-28');
    expect(r.desc, 'Uber');
  });

  test('1.250,50 aluguel', () {
    final r = p('1.250,50 aluguel');
    expect(r.amountCents, 125050);
    expect(r.cat, 'Casa');
    expect(r.desc, 'Aluguel');
  });

  test('paguei 35 netflix cartão itaú', () {
    final r = p('paguei 35 netflix cartão itaú');
    expect(r.amountCents, 3500);
    expect(r.cat, 'Assinaturas');
    expect(r.pay, 'c2');
    expect(r.desc, 'Netflix');
  });

  test('sem valor retorna null', () {
    expect(parser.parseSync('comprei pão', cards), isNull);
  });

  test('valor zero retorna null', () {
    expect(parser.parseSync('0 café', cards), isNull);
  });

  test('1.250 é mil duzentos e cinquenta; 1.25 é um e vinte e cinco', () {
    expect(p('1.250 aluguel').amountCents, 125000);
    expect(p('1.25 café').amountCents, 125);
  });

  test('"cartão" sem nome usa o primeiro cartão', () {
    expect(p('30 lanche no cartão').pay, 'c1');
  });

  test('parcelado: 600 notebook em 3x no nubank', () {
    final r = p('600 notebook em 3x no nubank');
    expect(r.amountCents, 60000);
    expect(r.installments, 3);
    expect(r.pay, 'c1');
    expect(r.desc, 'Notebook');
  });

  test('parcelado: variações de escrita', () {
    expect(p('1.200 geladeira 10x nubank').installments, 10);
    expect(p('1.200 geladeira 10x nubank').amountCents, 120000);
    expect(p('90 tênis em 3 vezes no itaú').installments, 3);
    expect(p('90 tênis parcelado em 2x no itaú').installments, 2);
    expect(p('90 tênis parcelado em 2x no itaú').desc, 'Tênis');
    expect(p('450 celular 12 parcelas nubank').installments, 12);
  });

  test('parcelas só valem no cartão e até o máximo', () {
    expect(p('600 notebook em 3x').installments, 1);
    expect(p('recebi 600 em 3x').installments, 1);
    expect(p('600 notebook em 40x no nubank').installments, 1);
    expect(p('600 notebook no nubank').installments, 1);
  });

  test('categoria padrão é Outros', () {
    expect(p('50 coisa').cat, 'Outros');
  });
}
