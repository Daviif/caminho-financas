import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db.dart';
import '../data/repository.dart';
import '../domain/ledger.dart';
import 'package:http/http.dart' as http;

import '../domain/ai_config.dart';
import '../domain/claude_phrase_parser.dart';
import '../domain/phrase_parser.dart';

/// Sobrescrito em main() com o banco real, e nos testes com um em memória.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError());

final repositoryProvider =
    Provider<LedgerRepository>((ref) => LedgerRepository(ref.watch(databaseProvider)));

final ledgerProvider = StreamProvider<Ledger>((ref) async* {
  final repo = ref.watch(repositoryProvider);
  // lança o que as regras recorrentes já devem antes de mostrar os números
  await repo.applyRecurrences();
  yield* repo.watchLedger();
});

/// Cliente HTTP único do app. Os testes trocam por um falso.
final httpClientProvider = Provider<http.Client>((ref) {
  final c = http.Client();
  ref.onDispose(c.close);
  return c;
});

/// Servidor de IA configurado pelo usuário neste aparelho (nulo = desligado).
/// Vem do mesmo fluxo do [ledgerProvider], sem abrir outro fluxo no banco.
final aiConfigProvider = Provider<AiConfig?>((ref) => ref.watch(ledgerProvider).value?.ai);

/// Sem servidor de IA configurado, usa só as regras locais (funciona offline).
/// Com servidor, a IA tenta primeiro e as regras ficam de reserva.
final phraseParserProvider = Provider<PhraseParser>((ref) {
  final rules = RulePhraseParser();
  final cfg = ref.watch(aiConfigProvider);
  if (cfg == null) return rules;
  return ClaudePhraseParser(
    endpoint: Uri.parse(cfg.url),
    token: cfg.token,
    fallback: rules,
    client: ref.watch(httpClientProvider),
  );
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
