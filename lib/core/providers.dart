import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db.dart';
import '../data/repository.dart';
import '../domain/ledger.dart';
import '../domain/claude_phrase_parser.dart';
import '../domain/phrase_parser.dart';

/// Sobrescrito em main() com o banco real, e nos testes com um em memória.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError());

final repositoryProvider =
    Provider<LedgerRepository>((ref) => LedgerRepository(ref.watch(databaseProvider)));

final ledgerProvider = StreamProvider<Ledger>(
    (ref) => ref.watch(repositoryProvider).watchLedger());

/// Defina no build: --dart-define=PHRASE_API_URL=https://...  (e opcionalmente
/// --dart-define=PHRASE_API_TOKEN=...). Sem URL, usa só as regras locais.
const _phraseUrl = String.fromEnvironment('PHRASE_API_URL');
const _phraseToken = String.fromEnvironment('PHRASE_API_TOKEN');

final phraseParserProvider = Provider<PhraseParser>((ref) {
  final rules = RulePhraseParser();
  if (_phraseUrl.isEmpty) return rules;
  return ClaudePhraseParser(
      endpoint: Uri.parse(_phraseUrl), token: _phraseToken, fallback: rules);
});

/// Mês exibido no Início e em Gastos (YYYY-MM).
class MonthNotifier extends Notifier<String> {
  @override
  String build() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}';
  }

  void set(String ym) => state = ym;
}

final monthProvider = NotifierProvider<MonthNotifier, String>(MonthNotifier.new);
