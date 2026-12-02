import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/category_icon.dart';
import '../../domain/models.dart';

/// Suas categorias: cria novas (gasto ou entrada) e apaga as que criou.
Future<void> showCategoriesSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _CategoriesSheet(),
    );

class _CategoriesSheet extends ConsumerStatefulWidget {
  const _CategoriesSheet();
  @override
  ConsumerState<_CategoriesSheet> createState() => _CategoriesSheetState();
}

class _CategoriesSheetState extends ConsumerState<_CategoriesSheet> {
  final _name = TextEditingController();
  TxType _type = TxType.expense;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    try {
      await ref.read(repositoryProvider).addCategory(_name.text, _type);
      if (!mounted) return;
      setState(() {
        _name.clear();
        _error = null;
      });
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    }
  }

  Future<void> _delete(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('Apagar "$name"?', style: display(18)),
        content: Text(
            'Os lançamentos dessa categoria passam para "Outros" (gastos) ou "Extra" (entradas). '
            'O orçamento dela é removido.',
            style: body(13, color: AppColors.muted)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
              key: const Key('catDeleteConfirm'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Apagar')),
        ],
      ),
    );
    if (ok == true) await ref.read(repositoryProvider).deleteCategory(name);
  }

  @override
  Widget build(BuildContext context) {
    final mine = ref.watch(ledgerProvider).value?.customCategories ?? const <CustomCategory>[];
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            shrinkWrap: true,
            children: [
              Text('Minhas categorias', style: display(20)),
              const SizedBox(height: 4),
              Text('Crie categorias além das do app. Elas aparecem ao lançar, filtrar e no orçamento.',
                  style: body(12, color: AppColors.muted)),
              const SizedBox(height: 12),
              Row(children: [
                ChoiceChip(
                  key: const Key('catTypeOut'),
                  label: const Text('Gasto'),
                  selected: _type == TxType.expense,
                  onSelected: (_) => setState(() => _type = TxType.expense),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  key: const Key('catTypeIn'),
                  label: const Text('Entrada'),
                  selected: _type == TxType.income,
                  onSelected: (_) => setState(() => _type = TxType.income),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextField(
                    key: const Key('catName'),
                    controller: _name,
                    maxLength: 24,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    onChanged: (_) => setState(() => _error = null),
                    style: body(15),
                    decoration: InputDecoration(
                        labelText: 'Nome da categoria',
                        counterText: '',
                        labelStyle: body(13, color: AppColors.muted)),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(key: const Key('catAdd'), onPressed: _add, child: const Text('Criar')),
              ]),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(_error!, key: const Key('catError'), style: body(13, color: AppColors.out)),
                ),
              const SizedBox(height: 12),
              if (mine.isEmpty)
                Text('Você ainda não criou nenhuma.',
                    key: const Key('catEmpty'), style: body(13, color: AppColors.muted)),
              for (final c in mine)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    CategoryBadge(c.name),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text(c.name, key: Key('cat_${c.name}'), style: body(15, w: FontWeight.w500))),
                    Text(c.type == TxType.income ? 'Entrada' : 'Gasto',
                        style: body(12, color: AppColors.muted)),
                    IconButton(
                      key: Key('catDel_${c.name}'),
                      tooltip: 'Apagar ${c.name}',
                      onPressed: () => _delete(c.name),
                      icon: const Icon(Icons.delete_outline, color: AppColors.muted),
                    ),
                  ]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
