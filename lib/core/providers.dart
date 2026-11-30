import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db.dart';
import '../data/repository.dart';
import '../domain/ledger.dart';
import '../domain/phrase_parser.dart';

/// Sobrescrito em main() com o banco real, e nos testes com um em memória.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError());

final repositoryProvider =
    Provider<LedgerRepository>((ref) => LedgerRepository(ref.watch(databaseProvider)));

final ledgerProvider = StreamProvider<Ledger>(
    (ref) => ref.watch(repositoryProvider).watchLedger());

final phraseParserProvider = Provider<PhraseParser>((ref) => RulePhraseParser());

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
