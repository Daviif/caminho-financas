import 'dart:async';
import 'dart:convert';

import 'package:caminho_financas/domain/ai_config.dart';
import 'package:caminho_financas/domain/claude_phrase_parser.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:caminho_financas/domain/phrase_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('validateAiUrl', () {
    test('aceita https', () {
      expect(validateAiUrl('https://meu.workers.dev'), isNull);
      expect(validateAiUrl('  https://meu.workers.dev/parse  '), isNull);
    });
    test('recusa vazio, texto solto e esquemas estranhos', () {
      expect(validateAiUrl(''), isNotNull);
      expect(validateAiUrl('   '), isNotNull);
      expect(validateAiUrl('meu-servidor'), isNotNull);
      expect(validateAiUrl('ftp://x.com'), isNotNull);
      expect(validateAiUrl('https://'), isNotNull);
    });
    test('http só em rede local', () {
      expect(validateAiUrl('http://meu.workers.dev'), contains('https'));
      expect(validateAiUrl('http://localhost:8787'), isNull);
      expect(validateAiUrl('http://192.168.0.10:8787'), isNull);
      expect(validateAiUrl('http://172.20.0.5'), isNull);
      expect(validateAiUrl('http://172.32.0.5'), isNotNull);
      expect(validateAiUrl('http://8.8.8.8'), isNotNull);
    });
  });

  group('ClaudePhraseParser.check', () {
    final cards = [const CardAccount(id: 'c1', name: 'Nubank', closingDay: 12, dueDay: 20)];
    final rules = RulePhraseParser(clock: () => DateTime(2026, 3, 1));
    final ok = {
      'type': 'out', 'amountCents': 2000, 'cat': 'Alimentação',
      'pay': 'acc', 'date': '2026-03-01', 'desc': 'Café',
    };

    ClaudePhraseParser with_(http.Client c) => ClaudePhraseParser(
        endpoint: Uri.parse('https://x.test/p'), fallback: rules, client: c,
        timeout: const Duration(milliseconds: 80), clock: () => DateTime(2026, 3, 1));

    http.Response json(Object o, [int code = 200]) =>
        http.Response.bytes(utf8.encode(jsonEncode(o)), code);

    test('funcionou: devolve a amostra interpretada', () async {
      final r = await with_(MockClient((_) async => json(ok))).check(cards);
      expect(r.ok, isTrue);
      expect(r.sample!.amountCents, 2000);
    });

    test('cada falha tem uma mensagem útil e NÃO cai nas regras', () async {
      Future<AiCheck> run(Future<http.Response> Function() f) =>
          with_(MockClient((_) => f())).check(cards);

      expect((await run(() async => http.Response('', 401))).message, contains('token'));
      expect((await run(() async => http.Response('', 404))).message, contains('404'));
      expect((await run(() async => http.Response('', 429))).message, contains('429'));
      expect((await run(() async => http.Response('', 502))).message, contains('502'));
      expect((await run(() async => http.Response('não é json', 200))).message, contains('inválida'));
      expect((await run(() async => json({...ok, 'cat': 'Inventada'}))).message, contains('formato'));
      expect((await run(() => Completer<http.Response>().future)).message, contains('a tempo'));
      expect((await run(() async => throw Exception('sem rede'))).message, contains('conectar'));
      for (final f in [401, 404, 502]) {
        expect((await run(() async => http.Response('', f))).ok, isFalse);
      }
    });

    test('parse continua caindo nas regras quando o servidor falha', () async {
      final p = with_(MockClient((_) async => http.Response('', 500)));
      expect((await p.parse('20 café', cards))!.amountCents, 2000);
    });
  });
}
