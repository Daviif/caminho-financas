import 'package:caminho_financas/app.dart';
import 'package:caminho_financas/core/providers.dart';
import '../support/fonts.dart';
import 'package:caminho_financas/data/db.dart';
import 'package:caminho_financas/data/repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(loadTestFonts);

  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
  });

  Future<void> pumpApp(WidgetTester t, {String location = '/'}) async {
    await t.binding.setSurfaceSize(const Size(400, 1400));
    await t.runAsync(() => LedgerRepository(db).seedIfEmpty());
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: CaminhoApp(initialLocation: location),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
  }

  testWidgets('Início mostra saldo, pendência e cartões', (t) async {
    await pumpApp(t);
    expect(find.byKey(const Key('balance')), findsOneWidget);
    expect(find.text('Falta a data de fechamento de Cartão Roxo'), findsOneWidget);
    expect(find.text('Cartão Azul'), findsOneWidget);
    expect(find.text('Fecha dia 12'), findsOneWidget);
  });

  testWidgets('Informar fechamento remove a pendência', (t) async {
    await pumpApp(t);
    await t.tap(find.text('Falta a data de fechamento de Cartão Roxo'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('closingDay')), '40');
    await t.tap(find.text('Salvar'));
    await t.pump();
    expect(find.text('Use um dia entre 1 e 28.'), findsOneWidget);
    await t.enterText(find.byKey(const Key('closingDay')), '20');
    await t.tap(find.text('Salvar'));
    await t.pumpAndSettle();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    expect(find.text('Nenhuma pendência. Tudo certo por aqui.'), findsOneWidget);
    expect(find.text('Fecha dia 20'), findsOneWidget);
  });

  testWidgets('Lançar saída digitando no teclado e escolhendo categoria', (t) async {
    await pumpApp(t, location: '/add');
    Text amount() => t.widget<Text>(find.byKey(const Key('amount')));
    expect(amount().data, 'R\$ 0,00');

    await t.tap(find.byKey(const Key('key_1')));
    await t.tap(find.byKey(const Key('key_2')));
    await t.tap(find.byKey(const Key('key_,')));
    await t.tap(find.byKey(const Key('key_5')));
    await t.pump();
    expect(amount().data, 'R\$ 12,50');

    // sem categoria: bloqueia
    await t.ensureVisible(find.byKey(const Key('save')));
    await t.tap(find.byKey(const Key('save')));
    await t.pump();
    expect(find.text('Escolha uma categoria.'), findsOneWidget);

    await t.tap(find.text('Lazer'));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('save')));
    await t.tap(find.byKey(const Key('save')));
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump(const Duration(milliseconds: 1200));
    await t.pumpAndSettle();
    // voltou ao Início
    expect(find.byKey(const Key('balance')), findsOneWidget);
    final ledger = await t.runAsync(() => LedgerRepository(db).loadLedger());
    expect(ledger!.tx.last.amountCents, 1250);
    expect(ledger.tx.last.cat, 'Lazer');
  });

  testWidgets('Lançamento por frase preenche valor, categoria e cartão', (t) async {
    await pumpApp(t, location: '/add');
    await t.enterText(find.byKey(const Key('phrase')), '20 café no cartão azul');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    expect(t.widget<Text>(find.byKey(const Key('amount'))).data, 'R\$ 20,00');
    expect(t.widget<TextField>(find.byKey(const Key('desc'))).controller!.text, 'Café');
  });

  testWidgets('Frase sem valor avisa', (t) async {
    await pumpApp(t, location: '/add');
    await t.enterText(find.byKey(const Key('phrase')), 'comprei pão');
    await t.tap(find.byKey(const Key('phraseBtn')));
    await t.pump();
    await t.pump();
    expect(find.text('Não achei um valor. Tente "20 café".'), findsOneWidget);
  });

  testWidgets('Gastos: lista por categoria expande as compras', (t) async {
    await pumpApp(t, location: '/spending');
    expect(find.byKey(const Key('monthTotal')), findsOneWidget);
    expect(find.text('Por categoria'), findsOneWidget);
    final cat = find.byKey(const Key('cat_Casa'));
    expect(cat, findsOneWidget);
    await t.ensureVisible(cat);
    await t.tap(cat);
    await t.pump();
    expect(find.text('Aluguel'), findsWidgets);
  });
}
