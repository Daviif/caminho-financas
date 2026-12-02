import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/category_icon.dart';
import '../../domain/models.dart';

/// Define quanto você quer gastar por mês em cada categoria.
Future<void> showBudgetSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _BudgetSheet(),
    );

class _BudgetSheet extends ConsumerWidget {
  const _BudgetSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final led = ref.watch(ledgerProvider).value;
    final budgets = led?.budgets ?? const <String, int>{};
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          shrinkWrap: true,
          children: [
            Text('Orçamento por categoria', style: display(20)),
            const SizedBox(height: 4),
            Text('Quanto você quer gastar por mês em cada categoria. O app mostra o quanto já foi usado '
                'e avisa ao chegar perto do limite.',
                style: body(12, color: AppColors.muted)),
            const SizedBox(height: 8),
            for (final c in led?.expenseCats ?? expenseCategories)
              InkWell(
                key: Key('budget_${c.name}'),
                onTap: () => _edit(context, ref, c.name, budgets[c.name]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(children: [
                    CategoryBadge(c.name),
                    const SizedBox(width: 12),
                    Expanded(child: Text(c.name, style: body(15, w: FontWeight.w500))),
                    Text(
                        budgets[c.name] == null ? 'Definir' : brl(budgets[c.name]!),
                        key: Key('budgetVal_${c.name}'),
                        style: body(14,
                            w: budgets[c.name] == null ? FontWeight.w700 : FontWeight.w500,
                            color: budgets[c.name] == null ? AppColors.accent : AppColors.text)),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, String cat, int? current) async {
    final repo = ref.read(repositoryProvider);
    final result = await showDialog<_BudgetResult>(
      context: context,
      builder: (_) => _BudgetDialog(cat: cat, current: current),
    );
    if (result == null) return;
    await repo.setBudget(cat, result.cents);
  }
}

class _BudgetResult {
  const _BudgetResult(this.cents);
  final int? cents; // nulo = remover
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({required this.cat, required this.current});
  final String cat;
  final int? current;
  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final _c = TextEditingController(
      text: widget.current == null ? '' : fieldFromCents(widget.current!));
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _save() {
    final cents = centsFromTyped(_c.text.replaceAll('.', '').trim());
    if (cents <= 0) {
      setState(() => _error = 'Digite um valor maior que zero.');
      return;
    }
    Navigator.pop(context, _BudgetResult(cents));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Orçamento · ${widget.cat}', style: display(18)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            key: const Key('budgetField'),
            controller: _c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            onChanged: (_) => setState(() => _error = null),
            style: body(18),
            decoration: InputDecoration(
              labelText: 'Por mês',
              labelStyle: body(13, color: AppColors.muted),
              prefixText: 'R\$ ',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, key: const Key('budgetError'), style: body(13, color: AppColors.out)),
          ],
        ]),
        actions: [
          if (widget.current != null)
            TextButton(
                key: const Key('budgetClear'),
                onPressed: () => Navigator.pop(context, const _BudgetResult(null)),
                child: Text('Remover', style: body(14, color: AppColors.out))),
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Cancelar', style: body(14, color: AppColors.muted))),
          TextButton(
              key: const Key('budgetSave'),
              onPressed: _save,
              child: Text('Salvar', style: body(14, w: FontWeight.w700, color: AppColors.accent))),
        ],
      );
}
