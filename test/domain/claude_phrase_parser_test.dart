import 'dart:async';
import 'dart:convert';

import 'package:caminho_financas/domain/claude_phrase_parser.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final cards = [
    const CardAccount(id: 'c1', name: 'Nubank', closingDay: 12),
    const CardAccount(id: 'c2', name: 'Itaú'),
  ];
  final rules = RulePhraseParser(clock: () => DateTime(2026, 3, 1));
  final ok = {
    'type': 'out', 'amountCents': 2000, 'cat': 'Alimentação',
    'pay': 'c1', 'date': '2026-03-01', 'desc': 'Café IA',
  };

  ClaudePhraseParser parserWith(http.Client c, {Duration? timeout}) => ClaudePhraseParser(
        endpoint: Uri.parse('https://x.test/parse'),
        token: 'tok',
        fallback: rules,
        client: c,
        timeout: timeout ?? const Duration(seconds: 1),
        clock: () => DateTime(2026, 3, 1),
      );

  test('usa a resposta da IA e envia hoje, cartões e token', () async {
    late http.Request seen;
    final p = parserWith(MockClient((r) async {
      seen = r;
      return http.Response.bytes(utf8.encode(jsonEncode(ok)), 200);
    }));
    final r = await p.parse('20 café no nubank', cards);
    expect(r!.desc, 'Café IA');
    expect(r.pay, 'c1');
    expect(seen.headers['authorization'], 'Bearer tok');
    final body = jsonDecode(seen.body) as Map;
    expect(body['today'], '2026-03-01');
    expect((body['cards'] as List).length, 2);
  });

  test('parcelas da IA são aceitas só no cartão e dentro do limite', () async {
    Future<ParsedPhrase?> run(Map<String, Object?> body) => parserWith(MockClient(
            (_) async => http.Response.bytes(utf8.encode(jsonEncode(body)), 200)))
        .parse('600 notebook', cards);
    expect((await run({...ok, 'installments': 3}))!.installments, 3);
    expect((await run({...ok, 'pay': 'acc', 'installments': 3}))!.installments, 1);
    expect((await run(ok))!.installments, 1);
    // inválida → cai nas regras (que não acham parcelas em '600 notebook')
    expect((await run({...ok, 'installments': 99}))!.desc, 'Notebook');
    expect((await run({...ok, 'installments': 0}))!.desc, 'Notebook');
  });

  test('offline: cai nas regras', () async {
    final p = parserWith(MockClient((_) async => throw Exception('sem rede')));
    expect((await p.parse('20 café', cards))!.desc, 'Café');
  });

  test('erro HTTP: cai nas regras', () async {
    final p = parserWith(MockClient((_) async => http.Response('x', 502)));
    expect((await p.parse('45,90 mercado', cards))!.amountCents, 4590);
  });

  test('timeout: cai nas regras', () async {
    final p = parserWith(
        MockClient((_) => Completer<http.Response>().future),
        timeout: const Duration(milliseconds: 50));
    expect((await p.parse('20 café', cards))!.amountCents, 2000);
  });

  test('resposta inválida da IA é descartada (categoria inventada, valor negativo, cartão falso, data impossível)', () async {
    for (final bad in [
      {...ok, 'cat': 'Comida'},
      {...ok, 'amountCents': -5},
      {...ok, 'amountCents': 20.5},
      {...ok, 'pay': 'c9'},
      {...ok, 'date': '2026-02-31'},
      {...ok, 'type': 'x'},
    ]) {
      final p = parserWith(MockClient((_) async => http.Response.bytes(utf8.encode(jsonEncode(bad)), 200)));
      final r = await p.parse('20 café', cards);
      expect(r!.desc, 'Café', reason: 'deveria usar regras para $bad');
    }
  });

  test('sem valor: IA falha e regras também → null', () async {
    final p = parserWith(MockClient((_) async => http.Response('{}', 200)));
    expect(await p.parse('comprei pão', cards), isNull);
  });
}
