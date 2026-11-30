import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/dates.dart';
import 'installments.dart';
import 'models.dart';
import 'phrase_parser.dart';

/// Interpreta a frase via backend (que chama a Claude API). Qualquer falha
/// (offline, timeout, resposta inválida) cai nas regras locais.
class ClaudePhraseParser implements PhraseParser {
  ClaudePhraseParser({
    required this.endpoint,
    required this.fallback,
    this.token,
    http.Client? client,
    this.timeout = const Duration(seconds: 4),
    DateTime Function()? clock,
  })  : _client = client ?? http.Client(),
        _clock = clock ?? DateTime.now;

  final Uri endpoint;
  final PhraseParser fallback;
  final String? token;
  final Duration timeout;
  final http.Client _client;
  final DateTime Function() _clock;

  @override
  Future<ParsedPhrase?> parse(String text, List<CardAccount> cards) async {
    try {
      final res = await _client
          .post(
            endpoint,
            headers: {
              'content-type': 'application/json',
              if (token != null && token!.isNotEmpty) 'authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'text': text,
              'cards': [for (final c in cards) {'id': c.id, 'name': c.name}],
              'today': ymd(_clock()),
            }),
          )
          .timeout(timeout);
      if (res.statusCode == 200) {
        final p = validate(jsonDecode(utf8.decode(res.bodyBytes)), cards);
        if (p != null) return p;
      }
    } catch (_) {
      // offline, timeout, JSON inválido...
    }
    return fallback.parse(text, cards);
  }

  static final _dateRe = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Nunca confia na resposta: confere tipo, valor, categoria, cartão e data.
  static ParsedPhrase? validate(Object? j, List<CardAccount> cards) {
    if (j is! Map) return null;
    final type = j['type'];
    if (type != 'in' && type != 'out') return null;
    final cents = j['amountCents'];
    if (cents is! int || cents <= 0) return null;
    final cat = j['cat'];
    final list = type == 'in' ? incomeCategories : expenseCategories;
    if (cat is! String || !list.any((c) => c.name == cat)) return null;
    final pay = type == 'in' ? payAccount : j['pay'];
    if (pay is! String || (pay != payAccount && !cards.any((c) => c.id == pay))) return null;
    final date = j['date'];
    if (date is! String || !_dateRe.hasMatch(date)) return null;
    try {
      if (ymd(parseYmd(date)) != date) return null; // rejeita 2026-02-31
    } catch (_) {
      return null;
    }
    // Parcelas: opcional; inteiro de 1..máximo; só no cartão.
    var installments = 1;
    final inst = j['installments'];
    if (inst != null) {
      if (inst is! int || inst < 1 || inst > maxInstallments) return null;
      installments = pay == payAccount ? 1 : inst;
    }
    final d = j['desc'];
    final desc = d is String && d.trim().isNotEmpty ? d.trim() : cat;
    return ParsedPhrase(
      type: TxType.fromCode(type as String),
      amountCents: cents,
      cat: cat,
      pay: pay,
      date: date,
      desc: desc,
      installments: installments,
    );
  }
}
