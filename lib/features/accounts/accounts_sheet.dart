import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';

/// Suas contas: saldo de cada uma, criar conta nova e transferir entre elas.
Future<void> showAccountsSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _AccountsSheet(),
    );

class _AccountsSheet extends ConsumerStatefulWidget {
  const _AccountsSheet();
  @override
  ConsumerState<_AccountsSheet> createState() => _AccountsSheetState();
}

class _AccountsSheetState extends ConsumerState<_AccountsSheet> {
  final _name = TextEditingController();
  final _open = TextEditingController();
  final _amount = TextEditingController();
  String? _from; // principal = null
  String? _to;
  bool _fromSet = false;
  String? _error;
  String? _trfError;

  @override
  void dispose() {
    _name.dispose();
    _open.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    try {
      await ref
          .read(repositoryProvider)
          .addAccount(
            _name.text,
            openBalanceCents: _open.text.trim().isEmpty
                ? 0
                : centsFromTyped(_open.text.replaceAll('.', '').trim()),
          );
      if (!mounted) return;
      setState(() {
        _name.clear();
        _open.clear();
        _error = null;
      });
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    }
  }

  Future<void> _delete(String id) async {
    try {
      await ref.read(repositoryProvider).deleteAccount(id);
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    }
  }

  Future<void> _transfer() async {
    final cents = centsFromTyped(_amount.text.replaceAll('.', '').trim());
    try {
      await ref
          .read(repositoryProvider)
          .addTransfer(
            date: ymd(DateTime.now()),
            from: _from,
            to: _to,
            amountCents: cents,
          );
      if (!mounted) return;
      setState(() {
        _amount.clear();
        _trfError = null;
      });
    } on ArgumentError catch (e) {
      setState(() => _trfError = e.message.toString());
    }
  }

  Widget _chip(String t, bool on, VoidCallback f, Key k) => Padding(
    padding: const EdgeInsets.only(right: 8, bottom: 6),
    child: GestureDetector(
      key: k,
      onTap: f,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: on ? AppColors.surface2 : AppColors.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: on ? AppColors.accent : AppColors.line),
        ),
        child: Text(t, style: body(13)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(ledgerProvider).value;
    final accounts = l?.accounts ?? const <Account>[];
    final ids = <String?>[null, for (final a in accounts) a.id];
    String name(String? id) => l?.accountName(id) ?? 'Conta principal';
    String key(String? id) => id ?? 'main';
    // padrão: de principal para a primeira conta extra
    if (!_fromSet && accounts.isNotEmpty) {
      _fromSet = true;
      _to = accounts.first.id;
    }
    if (_from != null && !ids.contains(_from)) _from = null;
    if (_to != null && !ids.contains(_to)) _to = null;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * .88,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Contas', style: display(20)),
                const SizedBox(height: 4),
                Text(
                  'Use mais de uma conta (corrente, poupança, carteira...). O saldo do início é a soma de todas.',
                  style: body(12, color: AppColors.muted),
                ),
                const SizedBox(height: 8),
                for (final id in ids)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            name(id),
                            key: Key('acctName_${key(id)}'),
                            style: body(15, w: FontWeight.w500),
                          ),
                        ),
                        Text(
                          brl(l?.accountBalance(id) ?? 0),
                          key: Key('acctBal_${key(id)}'),
                          style: body(15, w: FontWeight.w600),
                        ),
                        if (id != null)
                          IconButton(
                            key: Key('acctDel_$id'),
                            tooltip: 'Apagar ${name(id)}',
                            onPressed: () => _delete(id),
                            icon: const Icon(
                              Icons.delete_outline,
                              color: AppColors.muted,
                            ),
                          )
                        else
                          const SizedBox(width: 48),
                      ],
                    ),
                  ),
                if (accounts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Total',
                            style: body(13, color: AppColors.muted),
                          ),
                        ),
                        Text(
                          brl(l?.balance() ?? 0),
                          key: const Key('acctTotal'),
                          style: body(14, w: FontWeight.w700),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ),
                const Divider(height: 28, color: AppColors.line),
                Text('Nova conta', style: body(14, w: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        key: const Key('acctNameField'),
                        controller: _name,
                        maxLength: 30,
                        onChanged: (_) => setState(() => _error = null),
                        style: body(15),
                        decoration: InputDecoration(
                          labelText: 'Nome',
                          counterText: '',
                          labelStyle: body(13, color: AppColors.muted),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: const Key('acctOpenField'),
                        controller: _open,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        style: body(15),
                        decoration: InputDecoration(
                          labelText: 'Saldo atual',
                          prefixText: 'R\$ ',
                          labelStyle: body(13, color: AppColors.muted),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('acctAdd'),
                    onPressed: _add,
                    child: const Text('Criar conta'),
                  ),
                ),
                if (_error != null)
                  Text(
                    _error!,
                    key: const Key('acctError'),
                    style: body(13, color: AppColors.out),
                  ),
                if (accounts.isNotEmpty) ...[
                  const Divider(height: 28, color: AppColors.line),
                  Text('Transferir', style: body(14, w: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text('De', style: body(12, color: AppColors.muted)),
                  Wrap(
                    children: [
                      for (final id in ids)
                        _chip(
                          name(id),
                          _from == id,
                          () => setState(() => _from = id),
                          Key('trfFrom_${key(id)}'),
                        ),
                    ],
                  ),
                  Text('Para', style: body(12, color: AppColors.muted)),
                  Wrap(
                    children: [
                      for (final id in ids)
                        _chip(
                          name(id),
                          _to == id,
                          () => setState(() => _to = id),
                          Key('trfTo_${key(id)}'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const Key('trfAmount'),
                          controller: _amount,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[0-9.,]'),
                            ),
                          ],
                          onChanged: (_) => setState(() => _trfError = null),
                          style: body(15),
                          decoration: InputDecoration(
                            labelText: 'Valor',
                            prefixText: 'R\$ ',
                            labelStyle: body(13, color: AppColors.muted),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const Key('trfDo'),
                        onPressed: _transfer,
                        child: const Text('Transferir'),
                      ),
                    ],
                  ),
                  if (_trfError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _trfError!,
                        key: const Key('trfError'),
                        style: body(13, color: AppColors.out),
                      ),
                    ),
                  if ((l?.transfers ?? const <Transfer>[]).isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Últimas transferências',
                      style: body(12, color: AppColors.muted),
                    ),
                    for (final t in (l!.transfers.reversed.take(8)))
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${dayMonthShort(t.date)} · ${name(t.from)} → ${name(t.to)}',
                              style: body(13),
                            ),
                          ),
                          Text(
                            brl(t.amountCents),
                            style: body(13, w: FontWeight.w600),
                          ),
                          IconButton(
                            key: Key('trfDel_${t.id}'),
                            tooltip: 'Desfazer transferência',
                            onPressed: () => ref
                                .read(repositoryProvider)
                                .deleteTransfer(t.id),
                            icon: const Icon(
                              Icons.close,
                              size: 18,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
