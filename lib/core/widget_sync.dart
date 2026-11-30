import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

import '../domain/ledger.dart';
import 'dates.dart' as dates;
import 'money.dart';
import 'providers.dart';

/// Identificadores compartilhados com o código Swift (ios/CaminhoWidget).
const widgetAppGroup = 'group.br.app.caminho';
const widgetKind = 'CaminhoWidget';

class WidgetSnapshot {
  const WidgetSnapshot({required this.balance, required this.monthSpend, required this.monthLabel});
  final String balance; // "R$ 5.493,30"
  final String monthSpend; // "R$ 3.572,72"
  final String monthLabel; // "novembro de 2026"

  static WidgetSnapshot fromLedger(Ledger l, DateTime now) {
    final ym = dates.ymd(now).substring(0, 7);
    return WidgetSnapshot(
      balance: brl(l.balance()),
      monthSpend: brl(l.summary(ym).totalCents),
      monthLabel: dates.monthLabel(ym),
    );
  }

  @override
  bool operator ==(Object o) =>
      o is WidgetSnapshot &&
      o.balance == balance &&
      o.monthSpend == monthSpend &&
      o.monthLabel == monthLabel;
  @override
  int get hashCode => Object.hash(balance, monthSpend, monthLabel);
}

abstract class WidgetBridge {
  Future<void> push(WidgetSnapshot s);
}

/// Grava no App Group e pede ao iOS para recarregar o widget. Se o App Group
/// não estiver disponível (ex.: assinatura gratuita), ignora silenciosamente:
/// o widget continua mostrando o botão "Lançar".
class HomeWidgetBridge implements WidgetBridge {
  @override
  Future<void> push(WidgetSnapshot s) async {
    try {
      await HomeWidget.setAppGroupId(widgetAppGroup);
      await HomeWidget.saveWidgetData<String>('balance', s.balance);
      await HomeWidget.saveWidgetData<String>('monthSpend', s.monthSpend);
      await HomeWidget.saveWidgetData<String>('monthLabel', s.monthLabel);
      await HomeWidget.updateWidget(iOSName: widgetKind);
    } catch (_) {}
  }
}

final widgetBridgeProvider = Provider<WidgetBridge>((ref) => HomeWidgetBridge());

/// Envolve o app e envia um novo snapshot sempre que o saldo/gasto mudar.
class WidgetSync extends ConsumerStatefulWidget {
  const WidgetSync({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<WidgetSync> createState() => _WidgetSyncState();
}

class _WidgetSyncState extends ConsumerState<WidgetSync> {
  WidgetSnapshot? _last;

  @override
  Widget build(BuildContext context) {
    ref.listen(ledgerProvider, (_, next) {
      final l = next.value;
      if (l == null) return;
      final s = WidgetSnapshot.fromLedger(l, DateTime.now());
      if (s == _last) return;
      _last = s;
      ref.read(widgetBridgeProvider).push(s);
    });
    return widget.child;
  }
}
