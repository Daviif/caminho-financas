import 'package:caminho_financas/app.dart';
import 'package:caminho_financas/core/backup_io.dart';
import 'package:caminho_financas/core/providers.dart';
import 'package:caminho_financas/core/reminder_service.dart';
import 'package:caminho_financas/domain/reminders.dart';
import 'package:caminho_financas/core/widgets/common.dart';
import 'package:caminho_financas/core/app_lock.dart';
import 'package:caminho_financas/data/db.dart';
import 'package:caminho_financas/data/repository.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../support/fonts.dart';

class FakeIo implements BackupIo {
  FakeIo([this.toPick]);
  String? toPick;
  final shared = <(String, String)>[];
  @override
  Future<void> share({required String fileName, required String content}) async =>
      shared.add((fileName, content));
  @override
  Future<String?> pickJson() async => toPick;
}

class FakeScheduler implements ReminderScheduler {
  FakeScheduler({this.allow = true});
  bool allow;
  int asked = 0;
  final plans = <List<Reminder>>[];
  @override
  Future<bool> requestPermission() async {
    asked++;
    return allow;
  }

  @override
  Future<void> replaceAll(List<Reminder> reminders) async => plans.add(reminders);
}

class FakeAuth implements AppAuthenticator {
  FakeAuth({this.available = true, this.result = true});
  bool available;
  bool result;
  int calls = 0;
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> authenticate(String reason) async {
    calls++;
    return result;
  }
}

void main() {
  setUpAll(loadTestFonts);

  late AppDatabase db;
  late LedgerRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = LedgerRepository(db);
  });
  tearDown(() async {
    await db.close();
  });

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> pumpApp(WidgetTester t,
      {String location = '/', Future<void> Function()? before, bool seed = true,
      http.Client? client, BackupIo? io, ReminderScheduler? scheduler, AppAuthenticator? auth}) async {
    await t.binding.setSurfaceSize(const Size(400, 1600));
    await t.runAsync(() async {
      if (seed) await repo.seedIfEmpty();
      await before?.call();
    });
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        if (client != null) httpClientProvider.overrideWithValue(client),
        if (io != null) backupIoProvider.overrideWithValue(io),
        reminderSchedulerProvider.overrideWithValue(scheduler ?? FakeScheduler()),
        authenticatorProvider.overrideWithValue(auth ?? FakeAuth()),
      ],
      child: CaminhoApp(initialLocation: location),
    ));
    await settle(t);
  }

  Future<void> tapVisible(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump();
  }

  http.Response aiJson(Map<String, Object?> m) =>
      http.Response.bytes(utf8.encode(jsonEncode(m)), 200);
  const aiOk = {
    'type': 'out', 'amountCents': 2000, 'cat': 'Alimentação',
    'pay': 'acc', 'date': '2026-03-01', 'desc': 'Café IA',
  };

  Future<void> openAiSheet(WidgetTester t, String menuLabel) async {
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text(menuLabel));
    await t.pumpAndSettle();
  }

  testWidgets('Servidor de IA: valida o endereço, testa e só então liga', (t) async {
    late http.Request seen;
    await pumpApp(t, seed: false, client: MockClient((r) async {
      seen = r;
      return aiJson(aiOk);
    }));
    await openAiSheet(t, 'Servidor de IA (desligado)');
    expect(t.widget<Text>(find.byKey(const Key('aiState'))).data, 'Desligado');

    await t.enterText(find.byKey(const Key('aiUrl')), 'http://exemplo.com');
    await t.tap(find.byKey(const Key('aiSave')));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('aiResult'))).data, contains('https'));
    expect((await t.runAsync(() => repo.loadLedger()))!.ai, isNull); // nada gravado

    await t.enterText(find.byKey(const Key('aiUrl')), 'https://meu.workers.dev');
    await t.enterText(find.byKey(const Key('aiToken')), 'segredo');
    await t.tap(find.byKey(const Key('aiTest')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('aiResult'))).data, contains('Funcionou'));
    expect(seen.headers['authorization'], 'Bearer segredo');
    expect(seen.url.toString(), 'https://meu.workers.dev');

    await t.tap(find.byKey(const Key('aiSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    final ai = (await t.runAsync(() => repo.loadLedger()))!.ai!;
    expect((ai.url, ai.token), ('https://meu.workers.dev', 'segredo'));
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    expect(find.text('Servidor de IA (ligado)'), findsOneWidget);
  });

  testWidgets('Servidor de IA: teste com token errado mostra o motivo', (t) async {
    await pumpApp(t, seed: false, client: MockClient((_) async => http.Response('', 401)));
    await openAiSheet(t, 'Servidor de IA (desligado)');
    await t.enterText(find.byKey(const Key('aiUrl')), 'https://meu.workers.dev');
    await t.tap(find.byKey(const Key('aiTest')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('aiResult'))).data, contains('recusou o token'));
  });

  testWidgets('Com IA ligada, a frase usa a resposta da Claude; sem IA, usa as regras', (t) async {
    late http.Request seen;
    await pumpApp(t, location: '/add', seed: false,
        before: () => repo.saveAiConfig('https://meu.workers.dev', 'tok'),
        client: MockClient((r) async {
          seen = r;
          return aiJson(aiOk);
        }));
    await t.enterText(find.byKey(const Key('phrase')), '20 café');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    await t.pump();
    expect(t.widget<TextField>(find.byKey(const Key('desc'))).controller!.text, 'Café IA');
    expect(seen.headers['authorization'], 'Bearer tok');
    expect((jsonDecode(seen.body) as Map)['text'], '20 café');
  });

  testWidgets('Com IA ligada mas servidor fora do ar, a frase cai nas regras', (t) async {
    await pumpApp(t, location: '/add', seed: false,
        before: () => repo.saveAiConfig('https://meu.workers.dev', ''),
        client: MockClient((_) async => http.Response('', 503)));
    await t.enterText(find.byKey(const Key('phrase')), '20 café');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    await t.pump();
    expect(t.widget<TextField>(find.byKey(const Key('desc'))).controller!.text, 'Café');
    expect(t.widget<Text>(find.byKey(const Key('amount'))).data, 'R\$ 20,00');
  });

  testWidgets('Desligar a IA volta às regras locais', (t) async {
    await pumpApp(t, seed: false,
        before: () => repo.saveAiConfig('https://meu.workers.dev', 'x'),
        client: MockClient((_) async => aiJson(aiOk)));
    await openAiSheet(t, 'Servidor de IA (ligado)');
    expect(t.widget<Text>(find.byKey(const Key('aiState'))).data, 'Ligado');
    await t.tap(find.byKey(const Key('aiOff')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.ai, isNull);
  });

  testWidgets('Apagar todos os dados não derruba o servidor de IA', (t) async {
    await pumpApp(t, before: () => repo.saveAiConfig('https://meu.workers.dev', 'x'));
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Apagar todos os dados'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('confirmYes')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx, isEmpty);
    expect(l.ai!.url, 'https://meu.workers.dev');
  });

  testWidgets('Instalação nova começa vazia, com o guia "Comece por aqui"', (t) async {
    await pumpApp(t, seed: false);
    expect(t.widget<Text>(find.byKey(const Key('balance'))).data, 'R\$ 0,00');
    expect(find.byKey(const Key('startCard')), findsOneWidget);
    expect(find.text('Nenhum lançamento ainda.'), findsOneWidget);
    expect(find.textContaining('Faltam dados'), findsNothing);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx, isEmpty);
    expect(l.cards, isEmpty);
    expect(l.openBalanceCents, 0);
  });

  testWidgets('Ajustar saldo: o saldo da conta passa a ser o valor informado', (t) async {
    await pumpApp(t, seed: false);
    await tapVisible(t, find.byKey(const Key('adjustBalance')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('balanceSave')));
    await t.pump();
    expect(find.text('Digite um valor.'), findsOneWidget); // vazio é recusado
    await t.enterText(find.byKey(const Key('balanceField')), '1.234,56');
    await t.tap(find.byKey(const Key('balanceSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('balance'))).data, 'R\$ 1.234,56');
    expect(find.byKey(const Key('startCard')), findsNothing); // guia some
  });

  testWidgets('Ajustar saldo com lançamentos: o valor informado é o saldo atual', (t) async {
    await pumpApp(t); // com dados de exemplo (já há movimento)
    await tapVisible(t, find.byKey(const Key('adjustBalance')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('balanceField')), '1000');
    await t.tap(find.byKey(const Key('balanceSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('balance'))).data, 'R\$ 1.000,00');
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx, isNotEmpty); // lançamentos preservados
  });

  testWidgets('Fazer backup compartilha um JSON com os dados', (t) async {
    final io = FakeIo();
    await pumpApp(t, io: io);
    await openAiSheet(t, 'Fazer backup');
    await t.pumpAndSettle();
    expect(io.shared, hasLength(1));
    expect(io.shared.single.$1, matches(RegExp(r'^caminho-backup-\d{4}-\d{2}-\d{2}\.json$')));
    expect(jsonDecode(io.shared.single.$2)['app'], 'caminho-financas');
  });

  testWidgets('Restaurar backup: mostra o resumo, pede confirmação e substitui os dados', (t) async {
    final io = FakeIo();
    await pumpApp(t, io: io); // exemplo
    final backup = (await t.runAsync(() => repo.exportBackup()))!;
    final n = (await t.runAsync(() => repo.loadLedger()))!.tx.length;
    await t.runAsync(() => repo.clearAll());
    await t.pumpAndSettle();
    io.toPick = backup;

    await openAiSheet(t, 'Restaurar backup');
    expect(find.textContaining('$n lançamentos'), findsOneWidget);
    // cancelar não restaura
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isEmpty);

    await openAiSheet(t, 'Restaurar backup');
    await t.tap(find.byKey(const Key('confirmYes')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx.length, n);
    expect(find.text('Backup restaurado'), findsOneWidget);
  });

  testWidgets('Restaurar um arquivo inválido avisa e não mexe nos dados', (t) async {
    final io = FakeIo('{"app":"outro"}');
    await pumpApp(t, io: io);
    final n = (await t.runAsync(() => repo.loadLedger()))!.tx.length;
    await openAiSheet(t, 'Restaurar backup');
    expect(find.textContaining('não é um backup do Caminho Finanças'), findsOneWidget);
    expect(find.byKey(const Key('confirmYes')), findsNothing);
    expect((await t.runAsync(() => repo.loadLedger()))!.tx.length, n);
  });

  testWidgets('Restaurar e cancelar o seletor não faz nada', (t) async {
    final io = FakeIo(null);
    await pumpApp(t, io: io);
    final n = (await t.runAsync(() => repo.loadLedger()))!.tx.length;
    await openAiSheet(t, 'Restaurar backup');
    expect(find.byKey(const Key('confirmYes')), findsNothing);
    expect((await t.runAsync(() => repo.loadLedger()))!.tx.length, n);
  });

  testWidgets('Apagar todos os dados pede confirmação e esvazia o app', (t) async {
    await pumpApp(t);
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Apagar todos os dados'));
    await t.pumpAndSettle();
    // cancelar não apaga
    await t.tap(find.text('Cancelar'));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isNotEmpty);
    // confirmar apaga
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Apagar todos os dados'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('confirmYes')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx, isEmpty);
    expect(l.cards, isEmpty);
    expect(l.openBalanceCents, 0);
    expect(find.byKey(const Key('startCard')), findsOneWidget);
  });

  String todayStr() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
  }

  Future<void> saveAndLeave(WidgetTester t) async {
    await tapVisible(t, find.byKey(const Key('save')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 1200));
    await t.pumpAndSettle();
  }

  testWidgets('Tocar num lançamento mostra os detalhes e permite apagar', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 1234,
          desc: 'Café', cat: 'Alimentação', pay: payAccount);
      id = (await repo.loadLedger()).tx.single.id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('txAmount'))).data, '− R\$ 12,34');
    expect(find.byKey(const Key('txEdit')), findsOneWidget);

    await t.tap(find.byKey(const Key('txDelete')));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancelar')); // cancelar não apaga
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx.length, 1);

    await t.tap(find.byKey(const Key('txDelete')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('delAll')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isEmpty);
    expect(find.byKey(Key('tx_$id')), findsNothing);
  });

  testWidgets('Apagar parcela: oferece só esta parcela ou a compra inteira', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 60000,
          desc: 'Notebook', cat: 'Compras online', pay: c, installments: 3);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.installmentNo == 1).id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.textContaining('Parcela'), findsWidgets);
    expect(find.textContaining('1 de 3'), findsOneWidget);

    // só esta parcela
    await t.tap(find.byKey(const Key('txDelete')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('delOne')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    var l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.map((x) => x.installmentNo).toList()..sort(), [2, 3]);
  });

  testWidgets('Apagar compra inteira remove todas as parcelas', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 60000,
          desc: 'Notebook', cat: 'Compras online', pay: c, installments: 3);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.installmentNo == 1).id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('txDelete')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('delAll')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isEmpty);
  });

  testWidgets('Editar lançamento: abre o formulário preenchido e salva as alterações', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 1234,
          desc: 'Café', cat: 'Alimentação', pay: payAccount);
      id = (await repo.loadLedger()).tx.single.id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('txEdit')));
    await t.pumpAndSettle();

    expect(find.text('Editar lançamento'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('amount'))).data, 'R\$ 12,34');
    expect(t.widget<TextField>(find.byKey(const Key('desc'))).controller!.text, 'Café');
    expect(find.text('Salvar alterações'), findsOneWidget);

    await t.enterText(find.byKey(const Key('desc')), 'Café da manhã');
    await t.tap(find.byKey(const Key('key_5'))); // 12,34 → 12,34 (já tem 2 casas: ignora)
    await saveAndLeave(t);

    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.length, 1); // editou, não duplicou
    expect(l.tx.single.desc, 'Café da manhã');
    expect(l.tx.single.amountCents, 1234);
  });

  testWidgets('Editar compra parcelada: mostra o total e permite mudar o nº de parcelas', (t) async {
    late int id;
    late String cardId;
    await pumpApp(t, seed: false, before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 60000,
          desc: 'Notebook', cat: 'Compras online', pay: cardId, installments: 3);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.installmentNo == 1).id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.text('Editar compra'), findsOneWidget);
    await t.tap(find.byKey(const Key('txEdit')));
    await t.pumpAndSettle();

    expect(t.widget<Text>(find.byKey(const Key('amount'))).data, 'R\$ 600,00'); // total, não a parcela
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '3x de R\$ 200,00 · total R\$ 600,00');

    await tapVisible(t, find.byKey(const Key('inst_6')));
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '6x de R\$ 100,00 · total R\$ 600,00');
    await saveAndLeave(t);

    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.length, 6);
    expect(l.tx.every((x) => x.amountCents == 10000 && x.installmentTotal == 6), isTrue);
  });

  testWidgets('Compra com parcela apagada não pode ser editada, só apagada', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 60000,
          desc: 'Notebook', cat: 'Compras online', pay: c, installments: 3);
      final l = await repo.loadLedger();
      await repo.deleteTxById(l.tx.firstWhere((x) => x.installmentNo == 3).id);
      id = l.tx.firstWhere((x) => x.installmentNo == 1).id;
    });
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('txNoEdit')), findsOneWidget);
    expect(find.byKey(const Key('txEdit')), findsNothing);
    expect(find.byKey(const Key('txDelete')), findsOneWidget);
  });

  testWidgets('Início sem cartões convida a cadastrar e não mostra pendência', (t) async {
    await pumpApp(t);
    expect(find.byKey(const Key('balance')), findsOneWidget);
    expect(find.byKey(const Key('noCards')), findsOneWidget);
    expect(find.textContaining('Faltam dados'), findsNothing);
    expect(find.textContaining('Cartão Azul'), findsNothing);
    expect(find.textContaining('Cartão Roxo'), findsNothing);
  });

  testWidgets('Cadastrar cartão: valida e depois aparece com fechamento e vencimento', (t) async {
    await pumpApp(t);
    await tapVisible(t, find.byKey(const Key('addCard')));
    await t.pumpAndSettle();

    // vazio
    await t.tap(find.byKey(const Key('cardSave')));
    await t.pump();
    expect(find.text('Dê um nome ao cartão.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('cardName')), 'Nubank');
    await t.enterText(find.byKey(const Key('cardClosing')), '32');
    await t.enterText(find.byKey(const Key('cardDue')), '20');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.pump();
    expect(find.text('O fechamento deve ser um dia de 1 a 31.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('cardClosing')), '12');
    await t.enterText(find.byKey(const Key('cardDue')), '32');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.pump();
    expect(find.text('O vencimento deve ser um dia de 1 a 31.'), findsOneWidget);

    await t.enterText(find.byKey(const Key('cardDue')), '20');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();

    expect(find.text('Nubank'), findsOneWidget);
    expect(find.textContaining('Fecha dia 12 · vence'), findsOneWidget);
    expect(find.byKey(const Key('noCards')), findsNothing);
    final cards = (await t.runAsync(() => repo.loadLedger()))!.cards;
    expect((cards.single.name, cards.single.closingDay, cards.single.dueDay),
        ('Nubank', 12, 20));
  });

  testWidgets('Cartão sem vencimento vira pendência e o toque abre o formulário', (t) async {
    await pumpApp(t, before: () async {
      await db.into(db.cards).insert(CardsCompanion.insert(
          id: 'velho', name: 'Banco Velho', closingDay: const Value(10)));
    });
    expect(find.text('Faltam dados do cartão Banco Velho'), findsOneWidget);
    await tapVisible(t, find.text('Faltam dados do cartão Banco Velho'));
    await t.pumpAndSettle();
    expect(find.text('Editar cartão'), findsOneWidget);
    await t.enterText(find.byKey(const Key('cardDue')), '15');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(find.textContaining('Faltam dados'), findsNothing);
  });

  testWidgets('Lançar saída à vista na conta pelo teclado', (t) async {
    await pumpApp(t, location: '/add');
    Text amount() => t.widget<Text>(find.byKey(const Key('amount')));
    expect(amount().data, 'R\$ 0,00');
    for (final k in ['1', '2', ',', '5']) {
      await t.tap(find.byKey(Key('key_$k')));
    }
    await t.pump();
    expect(amount().data, 'R\$ 12,50');

    await tapVisible(t, find.byKey(const Key('save')));
    expect(find.text('Escolha uma categoria.'), findsOneWidget);

    await tapVisible(t, find.text('Lazer'));
    await tapVisible(t, find.byKey(const Key('save')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 1200));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('balance')), findsOneWidget);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect((l.tx.last.amountCents, l.tx.last.cat, l.tx.last.pay), (1250, 'Lazer', payAccount));
  });

  testWidgets('Compra parcelada no cartão: mostra resumo e grava 3 parcelas', (t) async {
    late String cardId;
    late int balanceBefore;
    await pumpApp(t, location: '/add', before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      balanceBefore = (await repo.loadLedger()).balance();
    });
    for (final k in ['6', '0', '0']) {
      await t.tap(find.byKey(Key('key_$k')));
    }
    await t.pump();

    // sem cartão escolhido não há parcelas
    expect(find.byKey(const Key('inst_3')), findsNothing);
    await tapVisible(t, find.byKey(const Key('method_credit')));
    await tapVisible(t, find.byKey(Key('pay_$cardId')));
    expect(find.byKey(const Key('inst_3')), findsOneWidget);
    expect(find.byKey(const Key('instWhere')), findsOneWidget); // fatura em que cai

    await tapVisible(t, find.byKey(const Key('inst_3')));
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '3x de R\$ 200,00 · total R\$ 600,00');

    await tapVisible(t, find.text('Compras online'));
    await tapVisible(t, find.byKey(const Key('save')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 1200));
    await t.pumpAndSettle();

    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final parcels = l.tx.where((x) => x.pay == cardId).toList()
      ..sort((a, b) => a.installmentNo.compareTo(b.installmentNo));
    expect(parcels.map((p) => p.amountCents), [20000, 20000, 20000]);
    expect(parcels.map((p) => p.installmentTotal).toSet(), {3});
    // compra no cartão não mexe no saldo da conta
    expect(l.balance(), balanceBefore);
  });

  testWidgets('Compra de 1x no crédito feita no dia do fechamento: a tela diz que vence na fatura seguinte', (t) async {
    // Fecha dia 30, vence dia 7; compra em 30/10 no dia do fechamento.
    late int id;
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Cartão', closingDay: 30, dueDay: 7);
      await repo.addPurchase(date: '2026-10-30', type: TxType.expense, amountCents: 2500,
          desc: 'Compra no fechamento', cat: 'Outros', pay: c);
      await repo.addPurchase(date: '2026-10-29', type: TxType.expense, amountCents: 1000,
          desc: 'Véspera', cat: 'Outros', pay: c);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.desc == 'Compra no fechamento').id;
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.effectiveDate(l.tx.firstWhere((x) => x.desc == 'Compra no fechamento')), '2026-12-07');
    expect(l.effectiveDate(l.tx.firstWhere((x) => x.desc == 'Véspera')), '2026-11-07');

    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.text('Fatura vence em'), findsOneWidget);
    expect(find.textContaining('7 de dezembro'), findsOneWidget);
    await t.tap(find.byKey(const Key('txEdit')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('instWhere'))).data,
        'Crédito: entra na fatura que vence em 7 dez');
  });

  testWidgets('Parcelas: todas as opções de 1x a 12x, mais 15x, 18x e 24x', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 31, dueDay: 7);
    });
    for (final k in ['6', '3', '0']) {
      await t.tap(find.byKey(Key('key_$k'))); // R\$ 630,00: divide exato em 7 e em 9
    }
    await tapVisible(t, find.byKey(const Key('method_credit')));
    await tapVisible(t, find.byKey(Key('pay_$cardId')));
    for (final n in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 18, 24]) {
      expect(find.byKey(Key('inst_$n')), findsOneWidget, reason: '${n}x');
    }
    expect(find.text('1x'), findsOneWidget); // 1x, e não "À vista"
    await tapVisible(t, find.byKey(const Key('inst_7')));
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '7x de R\$ 90,00 · total R\$ 630,00');
    await tapVisible(t, find.byKey(const Key('inst_9')));
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '9x de R\$ 70,00 · total R\$ 630,00');
  });

  testWidgets('Detalhe de compra no cartão mostra a data da compra e o vencimento da fatura', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Itaú', closingDay: 31, dueDay: 7);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 50000,
          desc: 'Notebook', cat: 'Compras online', pay: c, installments: 5);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.installmentNo == 1).id;
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final due = l.effectiveDate(l.tx.firstWhere((x) => x.id == id));
    expect(due.compareTo(todayStr()) > 0, isTrue); // cai numa fatura futura
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.text('Compra em'), findsOneWidget);
    expect(find.text('Fatura vence em'), findsOneWidget);
    expect(find.text('Parcela'), findsOneWidget);
  });

  testWidgets('Pagamento: débito explica que sai do saldo; crédito diz em que fatura entra', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 31, dueDay: 7);
    });
    // saída: a conta aparece como Débito, com a explicação
    expect(find.text('Débito'), findsOneWidget);
    expect(find.text('Conta'), findsNothing);
    expect(find.byKey(const Key('debitInfo')), findsOneWidget);
    expect(find.byKey(const Key('instWhere')), findsNothing);

    // cartão = crédito: some a explicação do débito e aparece a fatura
    await tapVisible(t, find.byKey(const Key('method_credit')));
    await tapVisible(t, find.byKey(Key('pay_$cardId')));
    expect(find.byKey(const Key('debitInfo')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('instWhere'))).data, startsWith('Crédito: entra na fatura que vence em'));
    await tapVisible(t, find.byKey(const Key('inst_3')));
    expect(t.widget<Text>(find.byKey(const Key('instWhere'))).data,
        startsWith('Crédito: a 1ª parcela entra na fatura que vence em'));

    // entrada: o dinheiro entra na Conta (não é débito)
    await tapVisible(t, find.text('Entrada'));
    expect(find.text('Débito'), findsNothing);
    expect(find.byKey(const Key('debitInfo')), findsNothing);
  });

  testWidgets('Lançamento pela conta aparece como Débito nas listas', (t) async {
    late int id;
    await pumpApp(t, seed: false, before: () async {
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 1234,
          desc: 'Café', cat: 'Alimentação', pay: payAccount);
      await repo.addPurchase(date: todayStr(), type: TxType.income, amountCents: 5000,
          desc: 'Freela', cat: 'Extra', pay: payAccount);
      id = (await repo.loadLedger()).tx.firstWhere((x) => x.desc == 'Café').id;
    });
    expect(find.textContaining('Alimentação · Débito'), findsWidgets);
    expect(find.textContaining('Extra · Conta'), findsWidgets);
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.text('Débito'), findsOneWidget); // "Pago com: Débito"
  });

  testWidgets('Trocar para conta esconde as parcelas e grava à vista', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
    });
    await t.tap(find.byKey(const Key('key_5')));
    await tapVisible(t, find.byKey(const Key('method_credit')));
    await tapVisible(t, find.byKey(Key('pay_$cardId')));
    await tapVisible(t, find.byKey(const Key('inst_6')));
    await tapVisible(t, find.text('Débito'));
    expect(find.byKey(const Key('inst_6')), findsNothing);
    await tapVisible(t, find.text('Lazer'));
    await tapVisible(t, find.byKey(const Key('save')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 1200));
    await t.pumpAndSettle();
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.where((x) => x.desc == 'Lazer' && x.amountCents == 500).length, 1);
  });

  testWidgets('Frase com cartão e parcelas preenche tudo', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 12, dueDay: 20);
    });
    await t.enterText(find.byKey(const Key('phrase')), '600 notebook em 3x no nubank');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('amount'))).data, 'R\$ 600,00');
    expect(t.widget<TextField>(find.byKey(const Key('desc'))).controller!.text, 'Notebook');
    expect(find.byKey(const Key('inst_3')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('instSummary'))).data,
        '3x de R\$ 200,00 · total R\$ 600,00');
    expect(cardId, isNotEmpty);
    // o aviso diz o que foi entendido, e some se o usuário mexer na categoria
    final hint = t.widget<Text>(find.descendant(
        of: find.byKey(const Key('hint')), matching: find.byType(Text)));
    expect(hint.data, 'Entendi: Outros · Nubank · 3x · hoje');
    await tapVisible(t, find.text('Lazer'));
    expect(find.byKey(const Key('hint')), findsNothing);
  });

  testWidgets('Botão fechar volta ao Início sem lançar nada', (t) async {
    await pumpApp(t, location: '/add', seed: false);
    await t.tap(find.byKey(const Key('closeAdd')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('balance')), findsOneWidget);
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isEmpty);
  });

  testWidgets('Frase sem valor avisa', (t) async {
    await pumpApp(t, location: '/add');
    await t.enterText(find.byKey(const Key('phrase')), 'comprei pão');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    expect(find.text('Não achei um valor. Tente "20 café".'), findsOneWidget);
  });

  testWidgets('Detalhe do cartão mostra as faturas com as parcelas futuras', (t) async {
    late String cardId;
    await pumpApp(t, before: () async {
      cardId = await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
      final now = DateTime.now();
      final today =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      await repo.addPurchase(date: today, type: TxType.expense, amountCents: 90000,
          desc: 'Geladeira', cat: 'Casa', pay: cardId, installments: 3);
    });
    await tapVisible(t, find.byKey(Key('card_$cardId')));
    await t.pumpAndSettle();
    String v(String k) => t.widget<Text>(find.byKey(Key(k))).data!;
    expect(v('invoice_0'), 'R\$ 300,00');
    expect(v('invoice_1'), 'R\$ 300,00');
    expect(v('invoice_2'), 'R\$ 300,00');
    expect(v('committed'), 'Em parcelas das faturas seguintes: R\$ 600,00');
    expect(find.textContaining('1/3'), findsWidgets);
  });

  testWidgets('Últimos lançamentos: compra parcelada aparece uma vez, não uma linha por mês', (t) async {
    await pumpApp(t, seed: false, before: () async {
      final c = await repo.addCard(name: 'Cartão', closingDay: 30, dueDay: 7);
      // compra de 5 meses atrás em 6x: as parcelas 2 a 5 já têm data no passado
      final n = DateTime.now();
      final d = DateTime(n.year, n.month - 5, 8);
      await repo.addPurchase(
          date: '${d.year}-${d.month.toString().padLeft(2, '0')}-08',
          type: TxType.expense, amountCents: 60000, desc: 'Compra parcelada',
          cat: 'Compras online', pay: c, installments: 6);
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.length, 6);
    expect(l.recent(10, DateTime.now()).map((x) => x.installmentNo), [1]);
    // na tela: o título aparece na lista dos últimos lançamentos uma única vez
    expect(find.text('Compra parcelada'), findsOneWidget);
  });

  testWidgets('Cartão com fatura fechada: mostra a fechada primeiro e deixa ver as compras de cada fatura', (t) async {
    // Fecha HOJE e vence dia 31: sempre existe uma fatura fechada ainda por vencer,
    // seja qual for o dia em que o teste roda.
    final today = DateTime.now();
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    String d(DateTime x) =>
        '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';
    late String cardId;
    await pumpApp(t, seed: false, before: () async {
      cardId = await repo.addCard(name: 'Cartão', closingDay: today.day, dueDay: 31);
      await repo.addPurchase(date: d(yesterday), type: TxType.expense, amountCents: 4000,
          desc: 'Compra de ontem', cat: 'Transporte', pay: cardId);
      await repo.addPurchase(date: d(today), type: TxType.expense, amountCents: 1000,
          desc: 'Compra de hoje', cat: 'Alimentação', pay: cardId);
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final card = l.cards.single;
    final closed = l.nextToPay(card, today);
    expect(closed, isNotNull);
    expect(closed!.status, isNot(InvoiceStatus.open));
    expect(l.invoiceOf(card, closed.cycle), 4000); // ontem está na fechada
    expect(l.invoice(card, today), 1000); // hoje (dia do fechamento) já é da aberta

    // Início: o cartão mostra a fechada (a que se paga) e a aberta logo abaixo
    expect(t.widget<Text>(find.byKey(Key('invoice_$cardId'))).data, 'R\$ 40,00');
    expect(t.widget<Text>(find.byKey(Key('cardLabel_$cardId'))).data, invoiceStatusText(closed));
    expect(t.widget<Text>(find.byKey(Key('cardOpen_$cardId'))).data, 'Aberta: R\$ 10,00');

    await tapVisible(t, find.byKey(Key('card_$cardId')));
    await t.pumpAndSettle();
    expect(find.text('Fatura fechada'), findsOneWidget);
    expect(find.text('Fatura aberta'), findsOneWidget);
    expect(find.text('Fatura atual'), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('invoice_-1'))).data, 'R\$ 40,00');
    expect(t.widget<Text>(find.byKey(const Key('invoice_0'))).data, 'R\$ 10,00');
    // por padrão lista as compras da fatura fechada (só dentro da folha do cartão)
    Finder inSheet(String text) =>
        find.descendant(of: find.byType(DraggableScrollableSheet), matching: find.text(text));
    expect(inSheet('Compra de ontem'), findsOneWidget);
    expect(inSheet('Compra de hoje'), findsNothing);
    // tocar na aberta troca a lista
    await t.tap(find.byKey(const Key('inv_0')));
    await t.pumpAndSettle();
    expect(inSheet('Compra de hoje'), findsOneWidget);
    expect(inSheet('Compra de ontem'), findsNothing);
  });

  testWidgets('Cartão sem fatura fechada pendente mostra só "Fatura atual"', (t) async {
    // Fecha em 1 e vence dia 1: a última fatura fechada já venceu (ou vence antes de hoje).
    late String cardId;
    await pumpApp(t, seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nu', closingDay: 1, dueDay: 1);
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    if (l.cardInvoices(l.cards.single, DateTime.now()).any((i) => i.offset < 0)) return; // só vale se não houver fechada
    await tapVisible(t, find.byKey(Key('card_$cardId')));
    await t.pumpAndSettle();
    expect(find.text('Fatura atual'), findsOneWidget);
    expect(find.text('Fatura fechada'), findsNothing);
  });

  // Cartão que fecha HOJE e vence dia 31, com uma compra de ontem de R$ 40,00:
  // sempre existe uma fatura fechada a pagar, seja qual for o dia do teste.
  String ymdOf(DateTime x) =>
      '${x.year}-${x.month.toString().padLeft(2, '0')}-${x.day.toString().padLeft(2, '0')}';

  Future<String> setupPendingInvoice({int balance = 100000}) async {
    final today = DateTime.now();
    final c = await repo.addCard(name: 'Cartão', closingDay: today.day, dueDay: 31);
    await repo.setOpenBalance(balance);
    await repo.addPurchase(
        date: ymdOf(DateTime(today.year, today.month, today.day - 1)),
        type: TxType.expense, amountCents: 4000, desc: 'Compra de ontem',
        cat: 'Outros', pay: c);
    return c;
  }

  Future<Key> dueRowKey(WidgetTester t, String cardId) async {
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    return Key('due_${cardId}_${l.pendingInvoices(DateTime.now()).first.cycle.due}');
  }

  Future<void> settleDb(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
  }

  testWidgets('Faturas a pagar: aparece no Início com a situação e o total', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final info = l.pendingInvoices(DateTime.now()).single;
    expect(find.text('Faturas a pagar'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('dueTotal'))).data, 'R\$ 40,00');
    expect(
        t.widget<Text>(find.byKey(Key('dueStatus_${cardId}_${info.cycle.due}'))).data,
        invoiceStatusText(info));
    // o bloco do cartão mostra a mesma situação
    expect(t.widget<Text>(find.byKey(Key('cardLabel_$cardId'))).data, invoiceStatusText(info));
  });

  testWidgets('Pagar a fatura inteira: dá baixa, tira do saldo e some da lista', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    final key = await dueRowKey(t, cardId);
    await tapVisible(t, find.byKey(key));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('payRemaining'))).data, 'R\$ 40,00');
    expect(t.widget<TextField>(find.byKey(const Key('payAmount'))).controller!.text, '40,00');
    expect(find.byKey(const Key('paySourceInfo')), findsOneWidget);
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);

    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.payments.single.amountCents, 4000);
    expect(l.payments.single.source, payAccount);
    expect(l.balance(), 96000); // 1.000,00 − 40,00
    expect(find.byKey(key), findsNothing);
    expect(find.byKey(const Key('dueTotal')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('balance'))).data, 'R\$ 960,00');
    // o cartão passa a mostrar que a fatura foi paga
    expect(find.byKey(Key('cardPaid_$cardId')), findsOneWidget);
  });

  testWidgets('Pagamento parcial: continua pendente com o que falta; depois quita', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    final key = await dueRowKey(t, cardId);
    await tapVisible(t, find.byKey(key));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('payAmount')), '15');
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);
    expect(t.widget<Text>(find.byKey(const Key('dueTotal'))).data, 'R\$ 25,00');
    final status = t.widget<Text>(find.descendant(of: find.byKey(key), matching: find.textContaining('parcial'))).data!;
    expect(status, endsWith('· parcial'));

    await tapVisible(t, find.byKey(key));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('payRemaining'))).data, 'R\$ 25,00');
    expect(find.text('Já pago'), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('payAmount'))).controller!.text, '25,00');
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);
    expect(find.byKey(key), findsNothing);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.payments.map((p) => p.amountCents), [1500, 2500]);
  });

  testWidgets('Pagar com dinheiro não mexe no saldo da conta', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    await tapVisible(t, find.byKey(await dueRowKey(t, cardId)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('paySourceCash')));
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('paySourceInfo'))).data, 'Não mexe no saldo da conta.');
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.payments.single.source, payCash);
    expect(l.balance(), 100000);
  });

  testWidgets('Pagar: valor zero é recusado e nada é gravado', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    await tapVisible(t, find.byKey(await dueRowKey(t, cardId)));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('payAmount')), '0');
    await t.tap(find.byKey(const Key('payConfirm')));
    await t.pump();
    expect(find.text('Digite um valor maior que zero.'), findsOneWidget);
    expect((await t.runAsync(() => repo.loadLedger()))!.payments, isEmpty);
  });

  testWidgets('Pagar a mais avisa (juros ou multa) mas registra', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    await tapVisible(t, find.byKey(await dueRowKey(t, cardId)));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('payAmount')), '42,50');
    await t.pump();
    expect(find.byKey(const Key('payMore')), findsOneWidget);
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.payments.single.amountCents, 4250);
    expect(l.pendingInvoices(DateTime.now()), isEmpty); // quitada
  });

  testWidgets('Folha do cartão: pagar pela fatura, ver os pagamentos e desfazer', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async => cardId = await setupPendingInvoice());
    await tapVisible(t, find.byKey(Key('card_$cardId')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('payInvoiceBtn')), findsOneWidget);
    await t.tap(find.byKey(const Key('payInvoiceBtn')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('payConfirm')));
    await settleDb(t);
    // a folha do cartão continua aberta, agora com o pagamento e a fatura paga
    expect(find.text('Pagamentos'), findsOneWidget);
    expect(find.byKey(const Key('payInvoiceBtn')), findsNothing);
    expect(find.text('Fatura paga'), findsOneWidget);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final id = l.payments.single.id;
    // desfazer devolve a fatura a pendente e o dinheiro ao saldo
    await t.tap(find.byKey(Key('undoPay_$id')));
    await settleDb(t);
    expect((await t.runAsync(() => repo.loadLedger()))!.payments, isEmpty);
    expect(find.byKey(const Key('payInvoiceBtn')), findsOneWidget);
  });

  testWidgets('Fatura vencida: aparece em destaque com "Venceu há N dias"', (t) async {
    late String cardId;
    await pumpApp(t, seed: false, before: () async {
      // acompanha desde 2020 para que uma fatura antiga conte como vencida
      await db.into(db.settings).insertOnConflictUpdate(
          SettingsCompanion(id: const Value(1), trackedFrom: const Value('2020-01-01')));
      final today = DateTime.now();
      cardId = await repo.addCard(name: 'Cartão', closingDay: 15, dueDay: 20);
      await repo.addPurchase(
          date: ymdOf(DateTime(today.year, today.month - 3, 5)),
          type: TxType.expense, amountCents: 9000, desc: 'Compra antiga',
          cat: 'Outros', pay: cardId);
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final info = l.pendingInvoices(DateTime.now()).single;
    expect(info.status, InvoiceStatus.overdue);
    final txt = t.widget<Text>(find.byKey(Key('dueStatus_${cardId}_${info.cycle.due}'))).data!;
    expect(txt, startsWith('Venceu há '));
    expect(txt, contains('dia'));
    expect(t.widget<Text>(find.byKey(const Key('dueTotal'))).data, 'R\$ 90,00');
  });

  testWidgets('Sem fatura fechada pendente, a seção "Faturas a pagar" nem aparece', (t) async {
    await pumpApp(t, seed: false, before: () async {
      await repo.addCard(name: 'Cartão', closingDay: 10, dueDay: 17);
    });
    expect(find.text('Faturas a pagar'), findsNothing);
  });

  Future<void> typeAmount(WidgetTester t, String digits) async {
    for (final k in digits.split('')) {
      await t.tap(find.byKey(Key('key_$k')));
    }
    await t.pump();
  }

  testWidgets('Débito com cartão: sai do saldo, guarda o cartão e não entra em fatura', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.setOpenBalance(10000);
    });
    expect(find.byKey(const Key('debitInfo')), findsOneWidget);
    await typeAmount(t, '25');
    await tapVisible(t, find.byKey(Key('pay_$cardId'))); // débito, com o cartão
    await tapVisible(t, find.text('Alimentação'));
    await saveAndLeave(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    final tx = l.tx.single;
    expect((tx.pay, tx.viaCard, tx.installmentTotal), (payAccount, cardId, 1));
    expect(l.balance(), 7500); // 100,00 − 25,00
    expect(l.invoiceOf(l.cards.single, Ledger.cycleOf(l.cards.single, DateTime.now())), 0);
  });

  testWidgets('Débito: o cartão é opcional e dá para desmarcar', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
    });
    await typeAmount(t, '5');
    await tapVisible(t, find.byKey(Key('pay_$cardId')));
    await tapVisible(t, find.byKey(Key('pay_$cardId'))); // toca de novo: sem cartão
    await tapVisible(t, find.text('Alimentação'));
    await saveAndLeave(t);
    final tx = (await t.runAsync(() => repo.loadLedger()))!.tx.single;
    expect((tx.pay, tx.viaCard), (payAccount, null));
  });

  testWidgets('Dinheiro: conta no mês, não mexe no saldo e não pede cartão nem parcelas', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () async {
      await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.setOpenBalance(10000);
    });
    await typeAmount(t, '1');
    await tapVisible(t, find.byKey(const Key('method_cash')));
    expect(find.byKey(const Key('cashInfo')), findsOneWidget);
    expect(find.byKey(const Key('debitInfo')), findsNothing);
    expect(find.text('Cartão usado (opcional)'), findsNothing);
    expect(find.byKey(const Key('inst_3')), findsNothing);
    await tapVisible(t, find.text('Transporte'));
    await saveAndLeave(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect((l.tx.single.pay, l.tx.single.viaCard), (payCash, null));
    expect(l.balance(), 10000);
    // aparece como Dinheiro no Início
    expect(find.textContaining('Transporte · Dinheiro'), findsWidgets);
  });

  testWidgets('Crédito sem escolher o cartão: avisa e não grava', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () async {
      await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.addCard(name: 'Itaú', closingDay: 12, dueDay: 20);
    });
    await typeAmount(t, '9');
    await tapVisible(t, find.byKey(const Key('method_credit')));
    expect(find.byKey(const Key('pickCard')), findsOneWidget); // com 2 cartões não escolhe sozinho
    await tapVisible(t, find.text('Alimentação'));
    await tapVisible(t, find.byKey(const Key('save')));
    expect(find.text('Escolha o cartão do crédito.'), findsWidgets);
    expect((await t.runAsync(() => repo.loadLedger()))!.tx, isEmpty);
  });

  testWidgets('Crédito com um único cartão: já vem escolhido', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
    });
    await tapVisible(t, find.byKey(const Key('method_credit')));
    expect(find.byKey(const Key('pickCard')), findsNothing);
    expect(find.byKey(const Key('inst_3')), findsOneWidget);
    expect(cardId, isNotEmpty);
  });

  testWidgets('Frase "no débito do nubank" escolhe débito com o cartão', (t) async {
    late String cardId;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
    });
    await t.enterText(find.byKey(const Key('phrase')), '30 lanche no débito do nubank');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    final hint = t.widget<Text>(find.descendant(
        of: find.byKey(const Key('hint')), matching: find.byType(Text)));
    expect(hint.data, 'Entendi: Alimentação · Débito · Nubank · hoje');
    expect(find.byKey(const Key('debitInfo')), findsOneWidget);
    await saveAndLeave(t);
    final tx = (await t.runAsync(() => repo.loadLedger()))!.tx.single;
    expect((tx.pay, tx.viaCard, tx.amountCents), (payAccount, cardId, 3000));
  });

  testWidgets('Frase "no dinheiro" escolhe dinheiro', (t) async {
    await pumpApp(t, location: '/add', seed: false);
    await t.enterText(find.byKey(const Key('phrase')), '50 uber no dinheiro');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('cashInfo')), findsOneWidget);
    await saveAndLeave(t);
    expect((await t.runAsync(() => repo.loadLedger()))!.tx.single.pay, payCash);
  });

  testWidgets('Editar um débito com cartão mantém o cartão', (t) async {
    late String cardId;
    late int id;
    await pumpApp(t, seed: false, before: () async {
      cardId = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.addPurchase(date: todayStr(), type: TxType.expense, amountCents: 2500,
          desc: 'Padaria', cat: 'Alimentação', pay: payAccount, viaCard: cardId);
      id = (await repo.loadLedger()).tx.single.id;
    });
    expect(find.textContaining('Débito · Nubank'), findsWidgets); // subtítulo da lista
    await tapVisible(t, find.byKey(Key('tx_$id')).first);
    await t.pumpAndSettle();
    expect(find.text('Débito · Nubank'), findsOneWidget); // "Pago com"
    await t.tap(find.byKey(const Key('txEdit')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('desc')), 'Padaria nova');
    await saveAndLeave(t);
    final tx = (await t.runAsync(() => repo.loadLedger()))!.tx.single;
    expect((tx.desc, tx.pay, tx.viaCard), ('Padaria nova', payAccount, cardId));
  });

  testWidgets('Gastos: lista por categoria expande as compras', (t) async {
    await pumpApp(t, location: '/spending');
    expect(find.byKey(const Key('monthTotal')), findsOneWidget);
    // O exemplo preenche o mês anterior por inteiro; o mês atual pode estar
    // quase vazio (ex.: dia 1), então o teste olha o anterior para não depender da data.
    await t.tap(find.byIcon(Icons.chevron_left));
    await t.pumpAndSettle();
    final cat = find.byKey(const Key('cat_Casa'));
    expect(cat, findsOneWidget);
    await tapVisible(t, cat);
    expect(find.text('Aluguel'), findsWidgets);
  });

  testWidgets('Repetir todo mês: lança agora, cria a regra e aparece em Lançamentos recorrentes', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () async {
      await repo.setOpenBalance(100000);
    });
    expect(find.byKey(const Key('repeatInfo')), findsNothing);
    await typeAmount(t, '5');
    await tapVisible(t, find.text('Casa'));
    await tapVisible(t, find.byKey(const Key('repeatSwitch')));
    expect(find.byKey(const Key('repeatInfo')), findsOneWidget);
    await saveAndLeave(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.length, 1);
    expect(l.recurrences.length, 1);
    expect(l.tx.single.recurrenceId, l.recurrences.single.id);

    await openAiSheet(t, 'Lançamentos recorrentes');
    final r = l.recurrences.single;
    expect(find.byKey(Key('recAmount_${r.id}')), findsOneWidget);
    expect(find.textContaining('Todo dia ${r.day}'), findsOneWidget);
  });

  testWidgets('Repetir some quando a compra é parcelada', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () async {
      await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
    });
    await typeAmount(t, '9');
    await tapVisible(t, find.byKey(const Key('method_credit')));
    expect(find.byKey(const Key('repeatSwitch')), findsOneWidget);
    await tapVisible(t, find.byKey(const Key('inst_3')));
    expect(find.byKey(const Key('repeatSwitch')), findsNothing);
  });

  testWidgets('Recorrentes vazios mostram "Nenhum ainda" e dá para parar uma regra', (t) async {
    await pumpApp(t, seed: false);
    await openAiSheet(t, 'Lançamentos recorrentes');
    expect(find.byKey(const Key('recEmpty')), findsOneWidget);
    await t.tapAt(const Offset(10, 10)); // fecha a folha
    await t.pumpAndSettle();

    await t.runAsync(() => repo.addRecurring(
        date: todayStr(), type: TxType.expense, amountCents: 3000,
        desc: 'Academia', cat: 'Saúde', pay: payAccount));
    await t.pumpAndSettle();
    await openAiSheet(t, 'Lançamentos recorrentes');
    final id = (await t.runAsync(() => repo.loadLedger()))!.recurrences.single.id;
    await t.tap(find.byKey(Key('recStop_$id')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('recStopYes')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.recurrences, isEmpty);
    expect(l.tx.length, 1); // o já lançado fica
  });

  testWidgets('Ao abrir o app, lança os meses que as regras já devem', (t) async {
    final past = DateTime.now().subtract(const Duration(days: 70));
    await pumpApp(t, seed: false, before: () async {
      await repo.addRecurring(
          date: '${past.year}-${past.month.toString().padLeft(2, '0')}-${past.day.toString().padLeft(2, '0')}', type: TxType.expense, amountCents: 1000,
          desc: 'Antiga', cat: 'Outros', pay: payAccount);
    });
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.length, greaterThanOrEqualTo(3)); // o de origem + os dois meses seguintes
    expect(l.tx.every((x) => x.recurrenceId == l.recurrences.single.id), isTrue);
  });

  testWidgets('Lembretes: pede permissão, liga e agenda os avisos da fatura', (t) async {
    final sch = FakeScheduler();
    await pumpApp(t, seed: false, scheduler: sch, before: () async {
      final id = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.addPurchase(
          date: todayStr(), type: TxType.expense, amountCents: 5000,
          desc: 'x', cat: 'Outros', pay: id);
    });
    expect(sch.plans, isEmpty); // desligado: não mexe no sistema
    await openAiSheet(t, 'Lembretes de fatura (desligados)');
    await t.tap(find.byKey(const Key('remindSwitch')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(sch.asked, 1);
    expect((await t.runAsync(() => repo.loadLedger()))!.reminders.on, isTrue);
    expect(sch.plans, isNotEmpty);
    expect(sch.plans.last, isNotEmpty);
    expect(find.byKey(const Key('remindDays_5')), findsOneWidget);

    // mudar os dias reagenda
    final before = sch.plans.length;
    await t.tap(find.byKey(const Key('remindDays_5')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.reminders.daysBefore, 5);
    expect(sch.plans.length, greaterThan(before));

    // desligar limpa os avisos
    await t.tap(find.byKey(const Key('remindSwitch')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(sch.plans.last, isEmpty);
  });

  testWidgets('Lembretes: sem permissão do iPhone fica desligado e explica', (t) async {
    final sch = FakeScheduler(allow: false);
    await pumpApp(t, seed: false, scheduler: sch);
    await openAiSheet(t, 'Lembretes de fatura (desligados)');
    await t.tap(find.byKey(const Key('remindSwitch')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('remindMsg')), findsOneWidget);
    expect((await t.runAsync(() => repo.loadLedger()))!.reminders.on, isFalse);
    expect(sch.plans, isEmpty);
  });

  testWidgets('Limite do cartão: Início mostra o disponível e o detalhe mostra a barra', (t) async {
    late String id;
    await pumpApp(t, seed: false, before: () async {
      id = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17, limitCents: 100000);
      await repo.addPurchase(
          date: todayStr(), type: TxType.expense, amountCents: 25000,
          desc: 'x', cat: 'Outros', pay: id);
    });
    expect(t.widget<Text>(find.byKey(Key('cardAvail_$id'))).data, 'Disponível R\$ 750,00');
    await tapVisible(t, find.byKey(Key('card_$id')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('limitAvail'))).data, 'R\$ 750,00');
    expect(find.byKey(const Key('limitBar')), findsOneWidget);
    expect(find.textContaining('Limite R\$ 1.000,00'), findsOneWidget);
  });

  testWidgets('Cartão sem limite não mostra disponível', (t) async {
    late String id;
    await pumpApp(t, seed: false, before: () async {
      id = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
    });
    expect(find.byKey(Key('cardAvail_$id')), findsNothing);
  });

  testWidgets('Cartão acima do limite aparece em vermelho com o excesso', (t) async {
    late String id;
    await pumpApp(t, seed: false, before: () async {
      id = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17, limitCents: 10000);
      await repo.addPurchase(
          date: todayStr(), type: TxType.expense, amountCents: 15000,
          desc: 'x', cat: 'Outros', pay: id);
    });
    expect(t.widget<Text>(find.byKey(Key('cardAvail_$id'))).data, 'Acima do limite em R\$ 50,00');
  });

  testWidgets('Formulário do cartão: limite opcional, valida e salva', (t) async {
    await pumpApp(t, seed: false);
    await tapVisible(t, find.byKey(const Key('startCardBtn')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('cardName')), 'Nubank');
    await t.enterText(find.byKey(const Key('cardClosing')), '12');
    await t.enterText(find.byKey(const Key('cardDue')), '20');
    await t.enterText(find.byKey(const Key('cardLimit')), '0');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.pump();
    expect(find.text('O limite deve ser maior que zero (ou deixe em branco).'), findsOneWidget);
    await t.enterText(find.byKey(const Key('cardLimit')), '5.000,50');
    await t.tap(find.byKey(const Key('cardSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.cards.single.limitCents, 500050);
  });

  testWidgets('Lançar no crédito mostra o disponível e avisa quando passa do limite', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () async {
      await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17, limitCents: 10000);
    });
    await tapVisible(t, find.byKey(const Key('method_credit')));
    await typeAmount(t, '50');
    expect(find.byKey(const Key('limitInfo')), findsOneWidget);
    expect(find.textContaining('Disponível no cartão: R\$ 100,00'), findsOneWidget);
    expect(find.byKey(const Key('limitOver')), findsNothing);
    await typeAmount(t, '0'); // 500
    expect(find.byKey(const Key('limitOver')), findsOneWidget);
    expect(find.textContaining('Passa do limite em R\$ 400,00'), findsOneWidget);
  });

  group('Todos os lançamentos', () {
    Future<void> seedList() async {
      await repo.setOpenBalance(0);
      final c = await repo.addCard(name: 'Nubank', closingDay: 10, dueDay: 17);
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 4590,
          desc: 'Café da manhã', cat: 'Alimentação', pay: payAccount);
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 150000,
          desc: 'Aluguel', cat: 'Casa', pay: payCash);
      await repo.addTx(date: todayStr(), type: TxType.income, amountCents: 500000,
          desc: 'Salário', cat: 'Salário', pay: payAccount);
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 32000,
          desc: 'Notebook', cat: 'Compras online', pay: c);
    }

    testWidgets('mostra tudo com o resumo e abre o detalhe ao tocar', (t) async {
      await pumpApp(t, location: '/all', seed: false, before: seedList);
      expect(find.text('Café da manhã'), findsOneWidget);
      expect(find.text('Aluguel'), findsOneWidget);
      expect(find.text('Salário'), findsWidgets);
      expect(t.widget<Text>(find.byKey(const Key('searchSummary'))).data,
          '4 lançamentos · gastos R\$ 1.865,90 · entradas R\$ 5.000,00');
      await tapVisible(t, find.text('Aluguel'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('txAmount')), findsOneWidget);
    });

    testWidgets('busca sem acento, por cartão e por valor', (t) async {
      await pumpApp(t, location: '/all', seed: false, before: seedList);
      await t.enterText(find.byKey(const Key('searchField')), 'cafe');
      await t.pump();
      expect(find.text('Café da manhã'), findsOneWidget);
      expect(find.text('Aluguel'), findsNothing);
      await t.enterText(find.byKey(const Key('searchField')), 'nubank');
      await t.pump();
      expect(find.text('Notebook'), findsOneWidget);
      expect(find.text('Café da manhã'), findsNothing);
      await t.enterText(find.byKey(const Key('searchField')), '1.500');
      await t.pump();
      expect(find.text('Aluguel'), findsOneWidget);
      expect(find.text('Notebook'), findsNothing);
    });

    testWidgets('filtros de tipo, categoria e pagamento; limpar volta tudo', (t) async {
      await pumpApp(t, location: '/all', seed: false, before: seedList);
      await tapVisible(t, find.byKey(const Key('kind_in')));
      expect(find.text('Café da manhã'), findsNothing);
      expect(find.text('Salário'), findsWidgets);
      await tapVisible(t, find.byKey(const Key('kind_all')));

      await tapVisible(t, find.byKey(const Key('catFilter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pick_Casa')));
      await t.pumpAndSettle();
      expect(find.text('Aluguel'), findsOneWidget);
      expect(find.text('Notebook'), findsNothing);
      await tapVisible(t, find.byKey(const Key('clearFilters')));
      expect(find.text('Notebook'), findsOneWidget);
      expect(find.byKey(const Key('clearFilters')), findsNothing);

      await tapVisible(t, find.byKey(const Key('payFilter')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('pick_cash')));
      await t.pumpAndSettle();
      expect(find.text('Aluguel'), findsOneWidget);
      expect(find.text('Café da manhã'), findsNothing);
    });

    testWidgets('nada encontrado avisa; sem lançamentos diz que está vazio', (t) async {
      await pumpApp(t, location: '/all', seed: false, before: seedList);
      await t.enterText(find.byKey(const Key('searchField')), 'zzzz');
      await t.pump();
      expect(find.text('Nada encontrado com esses filtros.'), findsOneWidget);
      expect(t.widget<Text>(find.byKey(const Key('searchSummary'))).data, 'Nenhum lançamento');
    });

    testWidgets('Início tem "Ver todos" que leva para a lista', (t) async {
      await pumpApp(t, seed: false, before: seedList);
      await tapVisible(t, find.byKey(const Key('seeAll')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('searchField')), findsOneWidget);
      await tapVisible(t, find.byKey(const Key('allBack')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('balance')), findsOneWidget);
    });
  });

  testWidgets('Menu não oferece mais carregar dados de exemplo', (t) async {
    await pumpApp(t, seed: false);
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    expect(find.text('Carregar dados de exemplo'), findsNothing);
    expect(find.text('Apagar todos os dados'), findsOneWidget);
    expect(find.text('Orçamento por categoria'), findsOneWidget);
  });

  testWidgets('Editar recorrente: muda valor e dia, e o próximo lançamento usa o novo', (t) async {
    await pumpApp(t, seed: false, before: () async {
      await repo.addRecurring(
          date: todayStr(), type: TxType.expense, amountCents: 150000,
          desc: 'Aluguel', cat: 'Casa', pay: payAccount);
    });
    final id = (await t.runAsync(() => repo.loadLedger()))!.recurrences.single.id;
    await openAiSheet(t, 'Lançamentos recorrentes');
    await t.tap(find.byKey(Key('recEdit_$id')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('recFormInfo')), findsOneWidget);
    await t.enterText(find.byKey(const Key('recAmount')), '1.600,50');
    await t.enterText(find.byKey(const Key('recDay')), '0');
    await t.tap(find.byKey(const Key('recSave')));
    await t.pump();
    expect(find.text('O dia deve ser de 1 a 31.'), findsOneWidget); // inválido não grava
    await t.enterText(find.byKey(const Key('recDay')), '12');
    await t.tap(find.byKey(const Key('recPay_cash')));
    await t.tap(find.byKey(const Key('recSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    final r = (await t.runAsync(() => repo.loadLedger()))!.recurrences.single;
    expect((r.amountCents, r.day, r.pay), (160050, 12, payCash));
    expect(t.widget<Text>(find.byKey(Key('recAmount_$id'))).data, '− R\$ 1.600,50');
  });

  testWidgets('Orçamento: define pela folha, mostra em Gastos e avisa no Início ao passar de 80%', (t) async {
    await pumpApp(t, seed: false, before: () async {
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 9000,
          desc: 'Mercado', cat: 'Alimentação', pay: payAccount);
    });
    expect(find.byKey(const Key('budgetAlert')), findsNothing);

    await openAiSheet(t, 'Orçamento por categoria');
    expect(t.widget<Text>(find.byKey(const Key('budgetVal_Alimentação'))).data, 'Definir');
    await t.tap(find.byKey(const Key('budget_Alimentação')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('budgetField')), '0');
    await t.tap(find.byKey(const Key('budgetSave')));
    await t.pump();
    expect(find.byKey(const Key('budgetError')), findsOneWidget);
    await t.enterText(find.byKey(const Key('budgetField')), '100,00');
    await t.tap(find.byKey(const Key('budgetSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('budgetVal_Alimentação'))).data, 'R\$ 100,00');
    expect((await t.runAsync(() => repo.loadLedger()))!.budgets, {'Alimentação': 10000});

    await t.tapAt(const Offset(10, 10)); // fecha a folha
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('alertText_Alimentação'))).data, 'Restam R\$ 10,00');
  });

  testWidgets('Gastos mostra as barras de orçamento, inclusive estourado e sem gasto', (t) async {
    await pumpApp(t, location: '/spending', seed: false, before: () async {
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 15000,
          desc: 'Cinema', cat: 'Lazer', pay: payAccount);
      await repo.setBudget('Lazer', 10000);
      await repo.setBudget('Saúde', 20000);
    });
    expect(t.widget<Text>(find.byKey(const Key('budgetText_Lazer'))).data, 'Passou R\$ 50,00');
    expect(t.widget<Text>(find.byKey(const Key('budgetText_Saúde'))).data, 'Restam R\$ 200,00');
    expect(find.byKey(const Key('budgetEdit')), findsOneWidget);
  });

  testWidgets('Gastos sem orçamento oferece definir; remover volta ao estado inicial', (t) async {
    await pumpApp(t, location: '/spending', seed: false, before: () async {
      await repo.addTx(date: todayStr(), type: TxType.expense, amountCents: 1500,
          desc: 'x', cat: 'Lazer', pay: payAccount);
    });
    await tapVisible(t, find.byKey(const Key('budgetStart')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('budget_Lazer')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('budgetField')), '50');
    await t.tap(find.byKey(const Key('budgetSave')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('budget_Lazer')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('budgetClear')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pumpAndSettle();
    expect((await t.runAsync(() => repo.loadLedger()))!.budgets, isEmpty);
  });

  testWidgets('O ano: totais, média, meses e categorias; escolher um mês abre em Gastos', (t) async {
    final y = DateTime.now().year;
    await pumpApp(t, location: '/year', seed: false, before: () async {
      await repo.addTx(date: '$y-01-10', type: TxType.expense, amountCents: 10000,
          desc: 'a', cat: 'Casa', pay: payAccount);
      await repo.addTx(date: '$y-01-12', type: TxType.income, amountCents: 50000,
          desc: 'b', cat: 'Salário', pay: payAccount);
      await repo.addTx(date: '$y-02-03', type: TxType.expense, amountCents: 30000,
          desc: 'c', cat: 'Lazer', pay: payAccount);
    });
    expect(t.widget<Text>(find.byKey(const Key('yearOut'))).data, 'R\$ 400,00');
    expect(t.widget<Text>(find.byKey(const Key('yearIn'))).data, 'R\$ 500,00');
    expect(t.widget<Text>(find.byKey(const Key('yearNet'))).data, 'R\$ 100,00');
    expect(find.textContaining('Mês que mais gastou: fevereiro'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('yearCat_Lazer'))).data, 'R\$ 300,00');
    expect(find.byKey(const Key('yearSel')), findsNothing);

    await tapVisible(t, find.byKey(const Key('yearMonth_1')));
    expect(t.widget<Text>(find.byKey(const Key('yearSelText'))).data,
        'Gastos R\$ 100,00 · Entradas R\$ 500,00');
    await tapVisible(t, find.byKey(const Key('yearMonth_1'))); // de novo fecha
    expect(find.byKey(const Key('yearSel')), findsNothing);

    await tapVisible(t, find.byKey(const Key('yearMonth_2')));
    await tapVisible(t, find.byKey(const Key('yearOpenMonth')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('monthTotal'))).data, 'R\$ 300,00');
  });

  testWidgets('O ano: navegar entre anos e ano sem gastos', (t) async {
    final y = DateTime.now().year;
    await pumpApp(t, location: '/year', seed: false);
    expect(t.widget<Text>(find.byKey(const Key('yearLabel'))).data, '$y');
    expect(find.byKey(const Key('yearEmpty')), findsOneWidget);
    await tapVisible(t, find.byKey(const Key('yearPrev')));
    expect(t.widget<Text>(find.byKey(const Key('yearLabel'))).data, '${y - 1}');
    await tapVisible(t, find.byKey(const Key('yearNext')));
    await tapVisible(t, find.byKey(const Key('yearNext')));
    expect(t.widget<Text>(find.byKey(const Key('yearLabel'))).data, '${y + 1}');
    expect(t.widget<Text>(find.byKey(const Key('yearAvg'))).data, 'R\$ 0,00'); // ano futuro não tem média
  });

  testWidgets('Gastos tem o atalho "Ver o ano" e o ano volta para Gastos', (t) async {
    await pumpApp(t, location: '/spending', seed: false);
    await tapVisible(t, find.byKey(const Key('seeYear')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('yearLabel')), findsOneWidget);
    await tapVisible(t, find.byKey(const Key('yearBack')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('monthTotal')), findsOneWidget);
  });

  testWidgets('Minhas categorias: criar, usar ao lançar e apagar', (t) async {
    await pumpApp(t, seed: false);
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Minhas categorias'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('catEmpty')), findsOneWidget);

    await t.enterText(find.byKey(const Key('catName')), 'Salário');
    await tapVisible(t, find.byKey(const Key('catAdd')));
    expect(find.byKey(const Key('catError')), findsOneWidget); // já existe

    await t.enterText(find.byKey(const Key('catName')), 'Pets');
    await tapVisible(t, find.byKey(const Key('catAdd')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cat_Pets')), findsOneWidget);
    expect(find.byKey(const Key('catEmpty')), findsNothing);

    await tapVisible(t, find.byKey(const Key('catDel_Pets')));
    await tapVisible(t, find.byKey(const Key('catDeleteConfirm')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('cat_Pets')), findsNothing);
  });

  testWidgets('categoria própria aparece nas categorias do lançamento', (t) async {
    await pumpApp(t, location: '/add', seed: false, before: () => repo.addCategory('Pets', TxType.expense));
    expect(find.text('Pets'), findsOneWidget);
  });

  testWidgets('Bloqueio: ligar confirma, tranca ao voltar e destranca com Face ID', (t) async {
    final auth = FakeAuth();
    await pumpApp(t, seed: false, auth: auth);
    expect(find.byKey(const Key('lockScreen')), findsNothing);

    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Bloqueio com Face ID (desligado)'));
    await t.pumpAndSettle();
    expect(auth.calls, 1);
    expect(find.text('Bloqueio ligado. O app pede Face ID ao abrir.'), findsOneWidget);
    expect(find.byKey(const Key('lockScreen')), findsNothing); // já está aberto

    // vai para segundo plano e volta: tranca e pede Face ID
    auth.result = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lockScreen')), findsOneWidget); // não reconheceu

    auth.result = true;
    await t.tap(find.byKey(const Key('unlockBtn')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lockScreen')), findsNothing);
  });

  testWidgets('Bloqueio ligado: o app já abre trancado', (t) async {
    final auth = FakeAuth(result: false);
    await pumpApp(t, seed: false, auth: auth, before: () => repo.setLock(true));
    expect(find.byKey(const Key('lockScreen')), findsOneWidget);
    expect(auth.calls, greaterThan(0));
    auth.result = true;
    await t.tap(find.byKey(const Key('unlockBtn')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lockScreen')), findsNothing);
  });

  testWidgets('Bloqueio: sem Face ID/código no aparelho não liga', (t) async {
    await pumpApp(t, seed: false, auth: FakeAuth(available: false));
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Bloqueio com Face ID (desligado)'));
    await t.pumpAndSettle();
    expect(find.textContaining('não tem Face ID'), findsOneWidget);
    expect((await t.runAsync(() => repo.loadLedger()))!.lockOn, isFalse);
  });

  testWidgets('Contas: criar, transferir e ver o saldo de cada uma', (t) async {
    await pumpApp(t, seed: false, before: () => repo.setOpenBalance(100000));
    await tapVisible(t, find.byKey(const Key('moreMenu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Contas e transferências'));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('acctBal_main'))).data, 'R\$ 1.000,00');

    await t.ensureVisible(find.byKey(const Key('acctNameField')));
    await t.enterText(find.byKey(const Key('acctNameField')), 'Conta principal');
    await tapVisible(t, find.byKey(const Key('acctAdd')));
    expect(find.byKey(const Key('acctError')), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('acctNameField')));
    await t.enterText(find.byKey(const Key('acctNameField')), 'Poupança');
    await t.ensureVisible(find.byKey(const Key('acctOpenField')));
    await t.enterText(find.byKey(const Key('acctOpenField')), '500,00');
    await tapVisible(t, find.byKey(const Key('acctAdd')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('acctError')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('acctTotal'))).data, 'R\$ 1.500,00');

    await t.ensureVisible(find.byKey(const Key('trfAmount')));
    await t.enterText(find.byKey(const Key('trfAmount')), '200,00');
    await tapVisible(t, find.byKey(const Key('trfDo'))); // principal → poupança (padrão)
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('acctBal_main'))).data, 'R\$ 800,00');
    expect(t.widget<Text>(find.byKey(const Key('acctTotal'))).data, 'R\$ 1.500,00');

    await tapVisible(t, find.byKey(const Key('trfFrom_main')));
    await tapVisible(t, find.byKey(const Key('trfTo_main')));
    await t.ensureVisible(find.byKey(const Key('trfAmount')));
    await t.enterText(find.byKey(const Key('trfAmount')), '1,00');
    await tapVisible(t, find.byKey(const Key('trfDo')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('trfError')), findsOneWidget); // mesma conta
  });

  testWidgets('Lançar entrada numa conta extra', (t) async {
    late String acc;
    await pumpApp(t, location: '/add', seed: false, before: () async {
      acc = await repo.addAccount('Poupança');
    });
    await tapVisible(t, find.text('Entrada'));
    expect(find.byKey(const Key('acct_main')), findsOneWidget);
    await tapVisible(t, find.byKey(Key('acct_$acc')));
    await typeAmount(t, '25');
    await tapVisible(t, find.text('Extra'));
    await saveAndLeave(t);
    final l = (await t.runAsync(() => repo.loadLedger()))!;
    expect(l.tx.single.accountId, acc);
    expect(l.accountBalance(acc), 2500);
    expect(l.accountBalance(null), 0);
  });
}
