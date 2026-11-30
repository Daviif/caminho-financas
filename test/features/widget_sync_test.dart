import 'package:caminho_financas/app.dart';
import 'package:caminho_financas/core/providers.dart';
import 'package:caminho_financas/core/widget_sync.dart';
import 'package:caminho_financas/data/db.dart';
import 'package:caminho_financas/data/repository.dart';
import 'package:caminho_financas/domain/ledger.dart';
import 'package:caminho_financas/domain/models.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fonts.dart';

class FakeBridge implements WidgetBridge {
  final pushed = <WidgetSnapshot>[];
  @override
  Future<void> push(WidgetSnapshot s) async => pushed.add(s);
}

void main() {
  setUpAll(loadTestFonts);

  test('snapshot formata saldo e gasto do mês', () {
    final l = Ledger(openBalanceCents: 100000, cards: const [], tx: [
      const Tx(id: 1, date: '2026-03-02', type: TxType.expense, amountCents: 25050,
          desc: 'a', cat: 'Lazer', pay: payAccount),
    ]);
    final s = WidgetSnapshot.fromLedger(l, DateTime(2026, 3, 20));
    expect(s.balance, 'R\$ 749,50');
    expect(s.monthSpend, 'R\$ 250,50');
    expect(s.monthLabel, 'março de 2026');
  });

  testWidgets('envia snapshot ao abrir e de novo só quando muda', (t) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final bridge = FakeBridge();
    await t.runAsync(() => LedgerRepository(db).seedIfEmpty());
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        widgetBridgeProvider.overrideWithValue(bridge),
      ],
      child: const CaminhoApp(),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    expect(bridge.pushed.length, 1);

    await t.runAsync(() => LedgerRepository(db).addTx(
        date: '2020-01-01', type: TxType.expense, amountCents: 100,
        desc: 'antigo', cat: 'Outros', pay: payAccount));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await t.pump();
    expect(bridge.pushed.length, 2); // saldo mudou
  });
}
