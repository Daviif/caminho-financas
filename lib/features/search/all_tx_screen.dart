import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/models.dart';
import '../../domain/search.dart';

/// Todos os lançamentos, com busca e filtros.
class AllTxScreen extends ConsumerStatefulWidget {
  const AllTxScreen({super.key});
  @override
  ConsumerState<AllTxScreen> createState() => _AllTxScreenState();
}

class _AllTxScreenState extends ConsumerState<AllTxScreen> {
  final _search = TextEditingController();
  TxFilter _f = const TxFilter();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(TxFilter f) => setState(() => _f = f);

  static const _periodNames = {
    PeriodFilter.all: 'Tudo',
    PeriodFilter.thisMonth: 'Este mês',
    PeriodFilter.lastMonth: 'Mês passado',
    PeriodFilter.last30: '30 dias',
    PeriodFilter.thisYear: 'Este ano',
  };

  Widget _chip(String t, bool on, VoidCallback f, Key k) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          key: k,
          onTap: f,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: on ? AppColors.surface2 : AppColors.surface,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: on ? AppColors.accent : AppColors.line),
            ),
            child: Text(t, style: body(13)),
          ),
        ),
      );

  Widget _row(List<Widget> kids) => SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, children: kids),
      );

  Future<void> _pickCategory() async {
    final led = ref.read(ledgerProvider).value;
    final names = [...(led?.expenseCats ?? expenseCategories), ...(led?.incomeCats ?? incomeCategories)]
        .map((c) => c.name)
        .toSet()
        .toList();
    final v = await _pickFrom('Categoria', [for (final n in names) (n, n)], _f.category);
    if (v == null) return;
    _set(v == '' ? _f.copyWith(clearCategory: true) : _f.copyWith(category: v));
  }

  Future<void> _pickPay(List<CardAccount> cards) async {
    final v = await _pickFrom('Pagamento', [
      ('Conta (débito)', payAccount),
      ('Dinheiro', payCash),
      for (final c in cards) (c.name, c.id),
    ], _f.pay);
    if (v == null) return;
    _set(v == '' ? _f.copyWith(clearPay: true) : _f.copyWith(pay: v));
  }

  /// Devolve o valor escolhido, '' para limpar o filtro, ou null se fechar.
  Future<String?> _pickFrom(String title, List<(String, String)> options, String? current) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (ctx) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .7),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              shrinkWrap: true,
              children: [
                Text(title, style: display(18)),
                const SizedBox(height: 8),
                ListTile(
                  key: const Key('pickAny'),
                  contentPadding: EdgeInsets.zero,
                  title: Text('Todos', style: body(15, w: current == null ? FontWeight.w700 : FontWeight.w400)),
                  onTap: () => Navigator.pop(ctx, ''),
                ),
                for (final (label, value) in options)
                  ListTile(
                    key: Key('pick_$value'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(label,
                        style: body(15, w: current == value ? FontWeight.w700 : FontWeight.w400)),
                    trailing: current == value
                        ? const Icon(Icons.check, color: AppColors.accent, size: 18)
                        : null,
                    onTap: () => Navigator.pop(ctx, value),
                  ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = ref.watch(ledgerProvider).value;
    if (l == null) return const Center(child: CircularProgressIndicator());
    final now = DateTime.now();
    final res = searchTx(l, _f, now);
    final spent = res.where((t) => t.isExpense).fold(0, (s, t) => s + t.amountCents);
    final got = res.where((t) => t.type == TxType.income).fold(0, (s, t) => s + t.amountCents);
    final payName = _f.pay == null
        ? 'Pagamento'
        : _f.pay == payAccount
            ? 'Conta (débito)'
            : _f.pay == payCash
                ? 'Dinheiro'
                : l.cards.where((c) => c.id == _f.pay).firstOrNull?.name ?? 'Pagamento';

    // linhas: cabeçalho de mês + lançamentos
    final items = <Object>[];
    String? lastYm;
    for (final t in res) {
      final ym = ymOf(l.purchaseDate(t));
      if (ym != lastYm) {
        items.add(ym);
        lastYm = ym;
      }
      items.add(t);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 20, 0),
        child: Row(children: [
          IconButton(
            key: const Key('allBack'),
            tooltip: 'Voltar',
            onPressed: () => context.go('/'),
            icon: const Icon(Icons.arrow_back, color: AppColors.muted),
          ),
          Text('Todos os lançamentos', style: display(20)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: TextField(
          key: const Key('searchField'),
          controller: _search,
          style: body(15),
          textInputAction: TextInputAction.search,
          onChanged: (v) => _set(_f.copyWith(query: v)),
          decoration: InputDecoration(
            hintText: 'Buscar por nome, categoria, cartão ou valor',
            hintStyle: body(14, color: AppColors.muted),
            prefixIcon: const Icon(Icons.search, color: AppColors.muted, size: 20),
            suffixIcon: _f.query.isEmpty
                ? null
                : IconButton(
                    key: const Key('searchClear'),
                    tooltip: 'Limpar busca',
                    icon: const Icon(Icons.close, size: 18, color: AppColors.muted),
                    onPressed: () {
                      _search.clear();
                      _set(_f.copyWith(query: ''));
                    }),
            filled: true,
            fillColor: AppColors.surface,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.line)),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.accent)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Padding(
        padding: const EdgeInsets.only(left: 20),
        child: _row([
          _chip('Todos', _f.kind == KindFilter.all, () => _set(_f.copyWith(kind: KindFilter.all)), const Key('kind_all')),
          _chip('Gastos', _f.kind == KindFilter.expense, () => _set(_f.copyWith(kind: KindFilter.expense)), const Key('kind_out')),
          _chip('Entradas', _f.kind == KindFilter.income, () => _set(_f.copyWith(kind: KindFilter.income)), const Key('kind_in')),
          _chip(_f.category ?? 'Categoria', _f.category != null, _pickCategory, const Key('catFilter')),
          _chip(payName, _f.pay != null, () => _pickPay(l.cards), const Key('payFilter')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 20),
        child: _row([
          for (final e in _periodNames.entries)
            _chip(e.value, _f.period == e.key, () => _set(_f.copyWith(period: e.key)), Key('per_${e.key.name}')),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
        child: Row(children: [
          Expanded(
            child: Text(
                res.isEmpty
                    ? 'Nenhum lançamento'
                    : '${res.length} ${res.length == 1 ? 'lançamento' : 'lançamentos'}'
                        '${spent > 0 ? ' · gastos ${brl(spent)}' : ''}'
                        '${got > 0 ? ' · entradas ${brl(got)}' : ''}',
                key: const Key('searchSummary'),
                style: body(12, color: AppColors.muted)),
          ),
          if (!_f.isEmpty)
            TextButton(
              key: const Key('clearFilters'),
              onPressed: () {
                _search.clear();
                _set(const TxFilter());
              },
              child: Text('Limpar filtros', style: body(12, w: FontWeight.w700, color: AppColors.accent)),
            ),
        ]),
      ),
      Expanded(
        child: res.isEmpty
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                    l.tx.isEmpty ? 'Você ainda não lançou nada.' : 'Nada encontrado com esses filtros.',
                    key: const Key('searchEmpty'),
                    style: body(14, color: AppColors.muted)),
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final it = items[i];
                  if (it is String) {
                    final name = monthLabel(it);
                    return Padding(
                      padding: const EdgeInsets.only(top: 14, bottom: 6),
                      child: Text('${name[0].toUpperCase()}${name.substring(1)}',
                          key: Key('month_$it'), style: body(13, w: FontWeight.w700, color: AppColors.muted)),
                    );
                  }
                  final t = it as Tx;
                  final firstOfGroup = i > 0 && items[i - 1] is String;
                  return TxRowView(
                    tx: t,
                    cards: l.cards,
                    first: firstOfGroup,
                    dateText: l.dateLabel(t, now),
                  );
                },
              ),
      ),
    ]);
  }
}
