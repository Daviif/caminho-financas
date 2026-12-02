import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_lock.dart';
import '../../core/backup_io.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/backup.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../ai/ai_server_sheet.dart';
import '../cards/card_detail.dart';
import '../cards/card_form.dart';
import '../accounts/accounts_sheet.dart';
import '../budget/budget_sheet.dart';
import '../categories/categories_sheet.dart';
import '../cards/pay_invoice_sheet.dart';
import '../recurring/recurring_sheet.dart';
import '../reminders/reminder_sheet.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late String _selDay = ymd(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final ym = ref.watch(monthProvider);
    final async = ref.watch(ledgerProvider);
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Erro: $e')),
      data: (l) => _body(l, ym),
    );
  }

  Widget _body(Ledger l, String ym) {
    final mt = l.monthTx(ym);
    final tin = Ledger.sum(mt.where((t) => t.type == TxType.income));
    final tout = Ledger.sum(mt.where((t) => t.isExpense));
    final pend = l.cards.where((c) => c.isIncomplete).toList();
    final now = DateTime.now();
    final dayTx = l.txOn(_selDay);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            const BrandMark(size: 24),
            const SizedBox(width: 8),
            Text('Caminho', style: display(18)),
          ]),
          PopupMenuButton<String>(
            key: const Key('moreMenu'),
            tooltip: 'Mais opções',
            color: AppColors.surface2,
            icon: const Icon(Icons.more_horiz, color: AppColors.muted),
            onSelected: (v) {
              if (v == 'ai') {
                showAiServerSheet(context);
              } else if (v == 'budget') {
                showBudgetSheet(context);
              } else if (v == 'accounts') {
                showAccountsSheet(context);
              } else if (v == 'lock') {
                _toggleLock(context, ref);
              } else if (v == 'categories') {
                showCategoriesSheet(context);
              } else if (v == 'remind') {
                showReminderSheet(context);
              } else if (v == 'recurring') {
                showRecurringSheet(context);
              } else if (v == 'backup') {
                _exportBackup();
              } else if (v == 'restore') {
                _restoreBackup();
              } else if (v == 'csv') {
                _exportCsv();
              } else if (v == 'clear') {
                _confirm(
                  'Apagar todos os dados?',
                  'Lançamentos, cartões e saldo serão apagados deste aparelho. Não dá para desfazer.',
                  'Apagar tudo',
                  () => ref.read(repositoryProvider).clearAll(),
                  'Dados apagados',
                );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'ai',
                  child: Text(
                      ref.read(aiConfigProvider) == null
                          ? 'Servidor de IA (desligado)'
                          : 'Servidor de IA (ligado)',
                      style: body(14))),
              PopupMenuItem(value: 'budget', child: Text('Orçamento por categoria', style: body(14))),
              PopupMenuItem(value: 'accounts', child: Text('Contas e transferências', style: body(14))),
              PopupMenuItem(
                  value: 'lock',
                  child: Text(
                      ref.read(ledgerProvider).value?.lockOn == true
                          ? 'Bloqueio com Face ID (ligado)'
                          : 'Bloqueio com Face ID (desligado)',
                      style: body(14))),
              PopupMenuItem(value: 'categories', child: Text('Minhas categorias', style: body(14))),
              PopupMenuItem(
                  value: 'remind',
                  child: Text(
                      ref.read(ledgerProvider).value?.reminders.on == true
                          ? 'Lembretes de fatura (ligados)'
                          : 'Lembretes de fatura (desligados)',
                      style: body(14))),
              PopupMenuItem(value: 'recurring', child: Text('Lançamentos recorrentes', style: body(14))),
              PopupMenuItem(value: 'backup', child: Text('Fazer backup', style: body(14))),
              PopupMenuItem(value: 'restore', child: Text('Restaurar backup', style: body(14))),
              PopupMenuItem(value: 'csv', child: Text('Exportar planilha (CSV)', style: body(14))),
              PopupMenuItem(
                  value: 'clear',
                  child: Text('Apagar todos os dados', style: body(14, color: AppColors.out))),
            ],
          ),
        ]),
        const SizedBox(height: 16),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('Saldo em conta', style: body(13, color: AppColors.muted)),
              TextButton(
                key: const Key('adjustBalance'),
                onPressed: () => _askBalance(l),
                child: Text('Ajustar', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
              ),
            ]),
            Text(brl(l.balance()), key: const Key('balance'), style: display(46)),
            const SizedBox(height: 18),
            _flowBar(tin, tout),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              _flowStat('Entradas', brl(tin), AppColors.inn, CrossAxisAlignment.start),
              _flowStat('Saídas', brl(tout), AppColors.out, CrossAxisAlignment.end),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        ..._budgetAlert(l, ym),
        if (l.tx.isEmpty && l.cards.isEmpty && l.openBalanceCents == 0) ...[
          AppCard(
            title: 'Comece por aqui',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Seus dados ficam só neste aparelho. Em três passos o app já faz sentido:',
                  key: const Key('startCard'), style: body(13, color: AppColors.muted)),
              const SizedBox(height: 12),
              _stepButton('1. Informar meu saldo', () => _askBalance(l), const Key('startBalance')),
              const SizedBox(height: 8),
              _stepButton('2. Adicionar um cartão', () => showCardForm(context), const Key('startCardBtn')),
              const SizedBox(height: 8),
              _stepButton('3. Lançar meu primeiro gasto', () => context.go('/add'), const Key('startAdd')),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        ..._dueSection(l, now),
        for (final c in pend) _pending(c),
        const SizedBox(height: 16),
        _sectionHeader(
          'Seus cartões',
          TextButton(
            key: const Key('addCard'),
            onPressed: () => showCardForm(context),
            child: Text('+ Adicionar', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
          ),
        ),
        const SizedBox(height: 8),
        if (l.cards.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
                'Cadastre seu cartão de crédito para acompanhar a fatura e lançar compras parceladas.',
                key: const Key('noCards'),
                style: body(13, color: AppColors.muted)),
          )
        else
          for (var i = 0; i < l.cards.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _cardTile(l, l.cards[i], now)),
                const SizedBox(width: 12),
                Expanded(
                    child: i + 1 < l.cards.length
                        ? _cardTile(l, l.cards[i + 1], now)
                        : const SizedBox.shrink()),
              ]),
            ),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('addCardBtn'),
            onPressed: () => showCardForm(context),
            icon: const Icon(Icons.add, size: 18, color: AppColors.accent),
            label: Text('Adicionar cartão', style: body(14, w: FontWeight.w700, color: AppColors.accent)),
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                side: const BorderSide(color: Color(0xFF3A4560)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
          ),
        ),
        const SizedBox(height: 28),
        AppCard(
          title: 'Gastos por dia',
          trailing: MonthNav(
              ym: ym,
              onChange: (v) {
                ref.read(monthProvider.notifier).set(v);
                setState(() => _selDay = '$v-01');
              }),
          child: _calendar(l, ym, dayTx),
        ),
        const SizedBox(height: 28),
        _sectionHeader(
            'Últimos lançamentos',
            TextButton(
              key: const Key('seeAll'),
              onPressed: () => context.go('/all'),
              child: Text('Ver todos', style: body(13, w: FontWeight.w700, color: AppColors.accent)),
            )),
        const SizedBox(height: 4),
        TxList(txs: l.recent(5, now), cards: l.cards, empty: 'Nenhum lançamento ainda.'),
      ],
    );
  }

  /// Categorias que já usaram 80% ou mais do orçamento do mês.
  List<Widget> _budgetAlert(Ledger l, String ym) {
    final warn = l.budgetStatuses(ym).where((b) => b.warn).take(3).toList();
    if (warn.isEmpty) return const [];
    return [
      InkWell(
        key: const Key('budgetAlert'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.go('/spending'),
        child: AppCard(
          title: 'Orçamento do mês',
          child: Column(children: [
            for (var i = 0; i < warn.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(warn[i].cat, style: body(14, w: FontWeight.w500))),
                    Text(budgetText(warn[i]),
                        key: Key('alertText_${warn[i].cat}'),
                        style: body(12, w: FontWeight.w700, color: budgetColor(warn[i]))),
                  ]),
                  const SizedBox(height: 6),
                  BudgetBar(warn[i]),
                ]),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget _sectionHeader(String t, Widget? trailing) =>
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(t, style: display(17)),
        if (trailing != null) trailing,
      ]);

  /// Barra com a proporção entre entradas e saídas do mês.
  Widget _flowBar(int tin, int tout) {
    final total = tin + tout;
    if (total == 0) {
      return Container(
          height: 8,
          decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(99)));
    }
    final inFlex = (tin * 1000 / total).round().clamp(0, 1000);
    return Semantics(
      label: 'Entradas ${(tin * 100 / total).round()}% e saídas ${(tout * 100 / total).round()}% do movimento do mês',
      child: Row(children: [
        if (inFlex > 0)
          Expanded(
              flex: inFlex,
              child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                      color: AppColors.inn,
                      borderRadius: BorderRadius.horizontal(
                          left: const Radius.circular(99),
                          right: Radius.circular(inFlex == 1000 ? 99 : 4))))),
        if (inFlex > 0 && inFlex < 1000) const SizedBox(width: 4),
        if (inFlex < 1000)
          Expanded(
              flex: 1000 - inFlex,
              child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                      color: AppColors.out,
                      borderRadius: BorderRadius.horizontal(
                          right: const Radius.circular(99),
                          left: Radius.circular(inFlex == 0 ? 99 : 4))))),
      ]),
    );
  }

  Widget _flowStat(String label, String value, Color c, CrossAxisAlignment align) =>
      Column(crossAxisAlignment: align, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: body(12, color: AppColors.muted)),
        ]),
        const SizedBox(height: 2),
        Text(value, style: body(16, w: FontWeight.w700, color: c)),
      ]);

  /// Aviso de uma linha para cartão sem fechamento ou vencimento.
  Widget _pending(CardAccount c) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => showCardForm(context, card: c),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(
              color: const Color(0x1AF2B84B),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0x59F2B84B)),
            ),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(color: Color(0x2EF2B84B), shape: BoxShape.circle),
                child: const Icon(Icons.error_outline, color: AppColors.accent, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Faltam dados do cartão ${c.name}', style: body(14, w: FontWeight.w500)),
                  Text('Informe fechamento e vencimento', style: body(12, color: AppColors.muted)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: AppColors.accent),
            ]),
          ),
        ),
      );

  /// Faturas fechadas ainda não pagas, de todos os cartões: vencidas primeiro.
  List<Widget> _dueSection(Ledger l, DateTime now) {
    final due = l.pendingInvoices(now);
    if (due.isEmpty) return const [];
    final total = due.fold(0, (s, i) => s + i.remaining);
    return [
      const SizedBox(height: 4),
      _sectionHeader(
        'Faturas a pagar',
        Text(brl(total),
            key: const Key('dueTotal'),
            style: body(14, w: FontWeight.w700, color: AppColors.accent)),
      ),
      const SizedBox(height: 8),
      for (final i in due)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            key: Key('due_${i.card.id}_${i.cycle.due}'),
            borderRadius: BorderRadius.circular(18),
            onTap: () => showPayInvoiceSheet(context, i),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: i.status == InvoiceStatus.overdue
                        ? const Color(0x80F2735F)
                        : i.status == InvoiceStatus.dueToday || i.status == InvoiceStatus.dueSoon
                            ? const Color(0x80F2B84B)
                            : AppColors.line),
              ),
              child: Row(children: [
                Container(
                    width: 22, height: 15,
                    decoration: BoxDecoration(color: Color(i.card.color), borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i.card.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: body(15, w: FontWeight.w500)),
                    Text('${invoiceStatusText(i)}${i.partial ? ' · parcial' : ''}',
                        key: Key('dueStatus_${i.card.id}_${i.cycle.due}'),
                        style: body(12, w: FontWeight.w500, color: invoiceStatusColor(i))),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(brl(i.remaining), style: display(17)),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ]),
            ),
          ),
        ),
      const SizedBox(height: 8),
    ];
  }

  /// Cartão com a fatura que precisa ser paga primeiro (ou, se não há nenhuma,
  /// a aberta) e a situação dela.
  Widget _cardTile(Ledger l, CardAccount c, DateTime now) {
    final incomplete = c.isIncomplete;
    final open = Ledger.cycleOf(c, now);
    final pending = l.nextToPay(c, now);
    final prev = incomplete ? null : l.invoiceInfo(c, Ledger.cycleOf(c, now, offset: -1), now, offset: -1);
    final prevPaid = prev != null && pending == null && prev.status == InvoiceStatus.paid;
    final label = incomplete
        ? 'Fatura estimada'
        : pending != null
            ? invoiceStatusText(pending)
            : 'Aberta · fecha ${dayMonthShort(open.closing ?? open.end)}';
    final value = pending != null ? pending.remaining : l.invoice(c, now);
    final sub = incomplete
        ? 'Informar fechamento e vencimento'
        : 'Fecha dia ${c.closingDay} · vence dia ${c.dueDay}';
    return InkWell(
      key: Key('card_${c.id}'),
      borderRadius: BorderRadius.circular(20),
      onTap: () => showCardDetail(context, c.id),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: incomplete ? const Color(0x80F2B84B) : AppColors.line),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 22, height: 15,
                decoration: BoxDecoration(color: Color(c.color), borderRadius: BorderRadius.circular(4))),
            const SizedBox(width: 8),
            Expanded(
                child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: body(14, w: FontWeight.w500))),
          ]),
          const SizedBox(height: 12),
          Text(label, key: Key('cardLabel_${c.id}'), maxLines: 2, overflow: TextOverflow.ellipsis,
              style: body(12, w: pending != null ? FontWeight.w700 : FontWeight.w400,
                  color: pending != null ? invoiceStatusColor(pending) : AppColors.muted)),
          Text(brl(value), key: Key('invoice_${c.id}'), style: display(24)),
          const SizedBox(height: 8),
          if (pending != null)
            Text('Aberta: ${brl(l.invoice(c, now))}',
                key: Key('cardOpen_${c.id}'), style: body(12, color: AppColors.muted))
          else
            Container(
              height: 6,
              decoration: BoxDecoration(color: AppColors.surface2, borderRadius: BorderRadius.circular(99)),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: incomplete ? 0 : open.progress(now),
                child: Container(
                    decoration: BoxDecoration(
                        color: AppColors.accent, borderRadius: BorderRadius.circular(99))),
              ),
            ),
          if (prevPaid) ...[
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.check_circle, size: 14, color: AppColors.inn),
              const SizedBox(width: 4),
              Expanded(
                child: Text('Fatura de ${dayMonthShort(prev.cycle.due!)} paga',
                    key: Key('cardPaid_${c.id}'),
                    style: body(12, color: AppColors.inn)),
              ),
            ]),
          ],
          if (c.limitCents != null) ...[
            const SizedBox(height: 6),
            Builder(builder: (_) {
              final av = l.cardAvailable(c, now)!;
              return Text(
                  av < 0 ? 'Acima do limite em ${brl(-av)}' : 'Disponível ${brl(av)}',
                  key: Key('cardAvail_${c.id}'),
                  style: body(12, w: FontWeight.w500, color: av < 0 ? AppColors.out : AppColors.muted));
            }),
          ],
          const SizedBox(height: 6),
          Text(sub,
              maxLines: 2,
              style: body(12,
                  w: incomplete ? FontWeight.w700 : FontWeight.w400,
                  color: incomplete ? AppColors.accent : AppColors.muted)),
        ]),
      ),
    );
  }

  Widget _calendar(Ledger l, String ym, List<Tx> dayTx) {
    final spend = l.dailySpend(ym);
    final maxV = spend.values.fold<int>(1, (a, b) => b > a ? b : a);
    final today = ymd(DateTime.now());
    final first = DateTime(int.parse(ym.substring(0, 4)), int.parse(ym.substring(5, 7)), 1).weekday % 7;
    final cells = <Widget>[
      for (final w in ['D', 'S', 'T', 'Q', 'Q', 'S', 'S'])
        Center(child: Text(w, style: body(11, color: AppColors.muted))),
      for (var i = 0; i < first; i++) const SizedBox.shrink(),
    ];
    for (var d = 1; d <= daysIn(ym); d++) {
      final date = '$ym-${d.toString().padLeft(2, '0')}';
      final v = spend[date] ?? 0;
      final future = date.compareTo(today) > 0;
      final sel = date == _selDay;
      cells.add(Semantics(
        button: true,
        label: '$d, gasto ${brl(v)}',
        child: GestureDetector(
          onTap: () => setState(() => _selDay = date),
          child: Container(
            decoration: BoxDecoration(
              color: v > 0
                  ? AppColors.out.withValues(alpha: 0.18 + 0.72 * v / maxV)
                  : AppColors.surface2,
              borderRadius: BorderRadius.circular(10),
              border: sel
                  ? Border.all(color: AppColors.accent, width: 2)
                  : date == today
                      ? Border.all(color: AppColors.text, width: 1.5)
                      : null,
            ),
            alignment: Alignment.center,
            child: Opacity(
                opacity: future ? .5 : 1,
                child: Text('$d',
                    style: body(12, color: v > 0 ? Colors.white : (future ? AppColors.muted : AppColors.text)))),
          ),
        ),
      ));
    }
    final daySpend = Ledger.sum(dayTx.where((t) => t.isExpense));
    final label = dayLabel(_selDay);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      GridView.count(
        crossAxisCount: 7,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 4,
        crossAxisSpacing: 4,
        children: cells,
      ),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('menos gasto', style: body(11, color: AppColors.muted)),
        Row(children: [
          for (final a in [0.0, 0.3, 0.55, 0.9])
            Container(
              width: 18,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                  color: a == 0 ? AppColors.surface2 : AppColors.out.withValues(alpha: a),
                  borderRadius: BorderRadius.circular(4)),
            ),
        ]),
        Text('mais gasto', style: body(11, color: AppColors.muted)),
      ]),
      Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(
                child: Text(
                    _selDay == today ? 'Hoje, ${label.split(', ').last}' : '${label[0].toUpperCase()}${label.substring(1)}',
                    style: body(13, w: FontWeight.w500))),
            Text(brl(daySpend), style: body(13, color: AppColors.muted)),
          ]),
          const SizedBox(height: 8),
          TxList(
              txs: dayTx,
              cards: l.cards,
              empty: 'Nenhum lançamento neste dia.',
              dateLabel: (t) => l.dateLabel(t, DateTime.now())),
        ]),
      ),
    ]);
  }

  /// Liga/desliga o bloqueio; sempre confirma com Face ID/código antes.
  Future<void> _toggleLock(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authenticatorProvider);
    final repo = ref.read(repositoryProvider);
    final on = ref.read(ledgerProvider).value?.lockOn ?? false;
    if (!on && !await auth.isAvailable()) {
      _toast('Este aparelho não tem Face ID, Touch ID ou código configurado.');
      return;
    }
    final ok = await auth.authenticate(on ? 'Desligar o bloqueio' : 'Ligar o bloqueio');
    if (!ok) {
      _toast('Não foi possível confirmar que é você.');
      return;
    }
    await repo.setLock(!on);
    _toast(on ? 'Bloqueio desligado.' : 'Bloqueio ligado. O app pede Face ID ao abrir.');
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Widget _stepButton(String t, VoidCallback f, Key k) => SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          key: k,
          onPressed: f,
          style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              side: const BorderSide(color: AppColors.line),
              backgroundColor: AppColors.surface2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          child: Text(t, style: body(14, w: FontWeight.w500)),
        ),
      );

  Future<void> _exportBackup() async {
    final repo = ref.read(repositoryProvider);
    final io = ref.read(backupIoProvider);
    try {
      final text = await repo.exportBackup();
      await io.share(fileName: 'caminho-backup-${ymd(DateTime.now())}.json', content: text);
    } on Object {
      if (mounted) _toast('Não consegui gerar o backup');
    }
  }

  Future<void> _exportCsv() async {
    final repo = ref.read(repositoryProvider);
    final io = ref.read(backupIoProvider);
    try {
      final text = await repo.exportCsv();
      await io.share(fileName: 'caminho-lancamentos-${ymd(DateTime.now())}.csv', content: text);
    } on Object {
      if (mounted) _toast('Não consegui gerar a planilha');
    }
  }

  Future<void> _restoreBackup() async {
    final repo = ref.read(repositoryProvider);
    final io = ref.read(backupIoProvider);
    final String? text;
    try {
      text = await io.pickJson();
    } on Object {
      if (mounted) _toast('Não consegui abrir o arquivo');
      return;
    }
    if (text == null) return;
    final BackupSummary sum;
    try {
      sum = repo.summarizeBackup(text);
    } on FormatException catch (e) {
      if (mounted) _toast(e.message);
      return;
    }
    if (!mounted) return;
    await _confirm(
      'Restaurar este backup?',
      'O backup tem ${sum.transactions} lançamentos, ${sum.cards} cartões e ${sum.payments} pagamentos de fatura. '
          'Tudo o que está no app agora será substituído.',
      'Restaurar',
      () => repo.restoreBackup(text!),
      'Backup restaurado',
    );
  }

  Future<void> _confirm(String title, String msg, String action,
      Future<void> Function() run, String done) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(title, style: display(18)),
        content: Text(msg, style: body(14, color: AppColors.muted)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Cancelar', style: body(14, color: AppColors.muted))),
          TextButton(
              key: const Key('confirmYes'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: body(14, w: FontWeight.w700, color: AppColors.out))),
        ],
      ),
    );
    if (ok == true) {
      await run();
      if (mounted) _toast(done);
    }
  }

  /// Pergunta o saldo ATUAL da conta e ajusta o saldo inicial para que o saldo
  /// calculado fique igual a esse valor, sem mexer nos lançamentos.
  Future<void> _askBalance(Ledger l) async {
    final cents = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _BalanceSheet(),
    );
    if (cents != null) {
      // saldo = inicial + movimento  →  inicial = desejado − movimento
      final movement = l.balance() - l.openBalanceCents;
      await ref.read(repositoryProvider).setOpenBalance(cents - movement);
      if (mounted) _toast('Saldo atualizado');
    }
  }
}

/// Folha que pergunta o saldo atual. Tem o próprio ciclo de vida para o
/// controlador de texto só ser descartado depois da animação de fechamento.
class _BalanceSheet extends StatefulWidget {
  const _BalanceSheet();
  @override
  State<_BalanceSheet> createState() => _BalanceSheetState();
}

class _BalanceSheetState extends State<_BalanceSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _save() {
    final raw = _ctrl.text.trim();
    final neg = raw.startsWith('-');
    final digits = raw.replaceAll('-', '').replaceAll('.', '');
    if (digits.isEmpty || digits == ',') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Digite um valor.')));
      return;
    }
    final v = centsFromTyped(digits);
    Navigator.pop(context, neg ? -v : v);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Qual é o saldo da sua conta hoje?', style: display(20)),
        const SizedBox(height: 4),
        Text('O app soma e subtrai os lançamentos a partir daqui.',
            style: body(13, color: AppColors.muted)),
        const SizedBox(height: 16),
        TextField(
          key: const Key('balanceField'),
          controller: _ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]'))],
          style: body(20),
          decoration: const InputDecoration(
              prefixText: 'R\$ ', hintText: '0,00', filled: true,
              fillColor: AppColors.bg, border: OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('balanceSave'),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentInk,
                padding: const EdgeInsets.all(15)),
            onPressed: _save,
            child: Text('Salvar', style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
          ),
        ),
      ]),
    );
  }
}
