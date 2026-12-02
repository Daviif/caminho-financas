import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/installments.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../cards/card_form.dart';

/// Forma de pagamento da saída: crédito (cartão, vai para a fatura), débito
/// (sai da conta na hora, com ou sem cartão) ou dinheiro em mãos.
enum _Method { credit, debit, cash }

class AddScreen extends ConsumerStatefulWidget {
  const AddScreen({super.key, this.editing});

  /// Compra a editar; nulo para um lançamento novo.
  final PurchaseRef? editing;
  @override
  ConsumerState<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends ConsumerState<AddScreen> {
  TxType _type = TxType.expense;
  String _amt = '';
  String? _cat;
  _Method _method = _Method.debit;
  String? _account; // conta principal = null
  String? _card; // cartão do crédito (obrigatório) ou do débito (opcional)

  /// Valor gravado em `pay`: conta, dinheiro ou o id do cartão (crédito).
  String get _pay => switch (_method) {
        _Method.cash => payCash,
        _Method.debit => payAccount,
        _Method.credit => _card ?? '',
      };
  String? get _viaCard => _method == _Method.debit ? _card : null;
  int _inst = 1; // parcelas (só no cartão)
  bool _repeat = false; // repetir todo mês
  String? _hint; // "Entendi: ..." depois de preencher por frase
  String _date = ymd(DateTime.now());
  final _desc = TextEditingController();
  final _phrase = TextEditingController();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _type = e.type;
      _amt = typedFromCents(e.totalCents);
      _cat = e.cat;
      if (e.pay == payCash) {
        _method = _Method.cash;
      } else if (e.pay == payAccount) {
        _method = _Method.debit;
        _card = e.viaCard;
      } else {
        _method = _Method.credit;
        _card = e.pay;
      }
      _date = e.date;
      _account = e.accountId;
      _inst = e.installments;
      _desc.text = e.desc;
    }
  }

  @override
  void dispose() {
    _desc.dispose();
    _phrase.dispose();
    super.dispose();
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), duration: const Duration(seconds: 2)));

  void _key(String k) {
    var s = _amt;
    if (k == 'back') {
      s = s.isEmpty ? s : s.substring(0, s.length - 1);
    } else if (k == ',') {
      if (!s.contains(',')) s = '${s.isEmpty ? '0' : s},';
    } else {
      final dec = s.contains(',') ? s.split(',')[1] : null;
      if ((dec == null || dec.length < 2) && s.replaceAll(',', '').length < 9) s += k;
    }
    setState(() => _amt = s);
  }

  void _setType(TxType t) => setState(() {
        _type = t;
        _cat = null;
        _method = _Method.debit;
        _card = null;
        _inst = 1;
        _hint = null;
      });

  Future<void> _fromPhrase() async {
    final cards = ref.read(ledgerProvider).value?.cards ?? const [];
    final r = await ref.read(phraseParserProvider).parse(_phrase.text, cards);
    if (!mounted) return;
    if (r == null) {
      _toast('Não achei um valor. Tente "20 café".');
      return;
    }
    final cents = r.amountCents;
    final s = '${cents ~/ 100}${cents % 100 == 0 ? '' : ',${(cents % 100).toString().padLeft(2, '0')}'}';
    setState(() {
      _type = r.type;
      _amt = s.endsWith('0') && s.contains(',') ? s.substring(0, s.length - 1) : s;
      _desc.text = r.desc;
      _cat = r.cat;
      if (r.pay == payCash) {
        _method = _Method.cash;
        _card = null;
      } else if (r.pay == payAccount) {
        _method = _Method.debit;
        _card = r.viaCard;
      } else {
        _method = _Method.credit;
        _card = r.pay;
      }
      _date = r.date;
      _inst = r.installments;
      final cardName = cards.where((c) => c.id == (r.viaCard ?? r.pay)).firstOrNull?.name;
      final payName = r.type == TxType.income
          ? 'Conta'
          : r.pay == payCash
              ? 'Dinheiro'
              : r.pay == payAccount
                  ? (cardName != null ? 'Débito · $cardName' : 'Débito')
                  : (cardName ?? 'Cartão');
      _hint = 'Entendi: ${r.cat} · $payName'
          '${r.installments > 1 ? ' · ${r.installments}x' : ''} · ${friendlyDate(r.date, DateTime.now())}';
    });
    _toast('Confira e toque em Lançar');
  }

  Future<void> _save() async {
    final cents = centsFromTyped(_amt);
    if (cents <= 0) return _toast('Digite um valor maior que zero.');
    if (_cat == null) return _toast('Escolha uma categoria.');
    final repo = ref.read(repositoryProvider);
    final desc = _desc.text.trim().isEmpty ? _cat! : _desc.text.trim();
    final out = _type == TxType.expense;
    if (out && _method == _Method.credit && _card == null) {
      return _toast('Escolha o cartão do crédito.');
    }
    final pay = out ? _pay : payAccount;
    final inst = out && _method == _Method.credit ? _inst : 1;
    final via = out ? _viaCard : null;
    if (widget.editing != null) {
      await repo.replacePurchase(widget.editing!,
          date: _date, type: _type, amountCents: cents, desc: desc,
          cat: _cat!, pay: pay, installments: inst, viaCard: via, accountId: _account);
    } else if (_repeat && inst == 1) {
      await repo.addRecurring(
          date: _date, type: _type, amountCents: cents, desc: desc,
          cat: _cat!, pay: pay, viaCard: via, accountId: _account);
    } else {
      await repo.addPurchase(
          date: _date, type: _type, amountCents: cents, desc: desc,
          cat: _cat!, pay: pay, installments: inst, viaCard: via, accountId: _account);
    }
    ref.read(monthProvider.notifier).set(ymOf(_date));
    setState(() => _done = true);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    if (!mounted) return;
    _toast(widget.editing != null ? 'Lançamento atualizado' : 'Transação adicionada');
    context.go('/');
  }

  static const _instOptions = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 18, 24];

  List<Widget> _installmentsSection(List<CardAccount> cards) {
    final cents = centsFromTyped(_amt);
    final card = cards.where((c) => c.id == _card).firstOrNull;
    String? summary;
    String? where;
    if (_inst > 1 && cents > 0) {
      final parts = splitInstallments(cents, _inst);
      final equal = parts.every((p) => p == parts.first);
      summary = equal
          ? '${_inst}x de ${brl(parts.first)} · total ${brl(cents)}'
          : '1ª de ${brl(parts.first)} + ${_inst - 1}x de ${brl(parts.last)} · total ${brl(cents)}';
    }
    if (card != null && card.closingDay != null && card.dueDay != null) {
      final due = Ledger.cycleOf(card, parseYmd(_date)).due;
      if (due != null) {
        where = _inst > 1
            ? 'Crédito: a 1ª parcela entra na fatura que vence em ${dayMonthShort(due)}'
            : 'Crédito: entra na fatura que vence em ${dayMonthShort(due)}';
      }
    }
    // Limite do cartão: ao editar, a própria compra já está contada no usado.
    int? avail;
    final l = ref.read(ledgerProvider).value;
    if (l != null && card != null) {
      avail = l.cardAvailable(card, DateTime.now());
      final e = widget.editing;
      if (avail != null && e != null && e.pay == card.id) avail += e.totalCents;
    }
    return [
      const SizedBox(height: 16),
      Text('Parcelas', style: body(12, color: AppColors.muted)),
      const SizedBox(height: 8),
      SizedBox(
        height: 40,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final n in _instOptions)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _chip('${n}x', _inst == n, () => setState(() => _inst = n),
                    key: Key('inst_$n')),
              ),
          ]),
        ),
      ),
      if (summary != null) ...[
        const SizedBox(height: 8),
        Text(summary, key: const Key('instSummary'),
            style: body(13, w: FontWeight.w500, color: AppColors.accent)),
      ],
      if (where != null) ...[
        const SizedBox(height: 4),
        Text(where, key: const Key('instWhere'), style: body(12, color: AppColors.muted)),
      ],
      if (avail != null) ...[
        const SizedBox(height: 4),
        if (cents > avail)
          Text(
              avail < 0
                  ? 'Cartão já acima do limite em ${brl(-avail)}. Esta compra passa mais ${brl(cents)}.'
                  : 'Passa do limite em ${brl(cents - avail)} (disponível ${brl(avail)}).',
              key: const Key('limitOver'),
              style: body(12, w: FontWeight.w500, color: AppColors.out))
        else
          Text('Disponível no cartão: ${brl(avail)}',
              key: const Key('limitInfo'), style: body(12, color: AppColors.muted)),
      ],
    ];
  }

  Widget _dateButton() {
    final f = friendlyDate(_date, DateTime.now());
    final label = f == 'hoje'
        ? 'Hoje, ${dayMonthShort(_date)}'
        : f == 'ontem'
            ? 'Ontem, ${dayMonthShort(_date)}'
            : dayMonthShort(_date);
    return TextButton.icon(
      key: const Key('dateBtn'),
      onPressed: _pickDate,
      icon: const Icon(Icons.calendar_today_outlined, size: 14, color: AppColors.muted),
      label: Text(label, style: body(12, w: FontWeight.w500)),
      style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
    );
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: parseYmd(_date),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = ymd(d));
  }

  @override
  Widget build(BuildContext context) {
    final led = ref.watch(ledgerProvider).value;
    final cards = led?.cards ?? const <CardAccount>[];
    final out = _type == TxType.expense;
    final cats = out ? (led?.expenseCats ?? expenseCategories) : (led?.incomeCats ?? incomeCategories);

    return Stack(children: [
      ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(widget.editing != null ? 'Editar lançamento' : 'Novo lançamento',
                style: display(21)),
            IconButton(
              key: const Key('closeAdd'),
              tooltip: 'Fechar',
              onPressed: () => context.go('/'),
              icon: const Icon(Icons.close, color: AppColors.muted),
            ),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('phrase'),
                controller: _phrase,
                style: body(15),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _fromPhrase(),
                decoration: _dec('Ex.: 600 notebook em 3x no cartão').copyWith(
                    prefixIcon: const Icon(Icons.auto_awesome, size: 18, color: AppColors.accent)),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              key: const Key('phraseBtn'),
              onPressed: _fromPhrase,
              style: OutlinedButton.styleFrom(
                  backgroundColor: AppColors.surface2,
                  side: const BorderSide(color: AppColors.line),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: Text('Preencher',
                  style: body(14, w: FontWeight.w700, color: AppColors.accent)),
            ),
          ]),
          const SizedBox(height: 14),
          _seg(),
          const SizedBox(height: 18),
          Center(
              child: Text('QUANTO FOI?',
                  style: body(12, color: AppColors.muted).copyWith(letterSpacing: 1))),
          const SizedBox(height: 2),
          Center(
            child: Text(brl(centsFromTyped(_amt)),
                key: const Key('amount'),
                style: display(54, color: out ? AppColors.text : AppColors.inn)),
          ),
          if (_hint != null)
            Center(
              child: Container(
                key: const Key('hint'),
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0x1AF2B84B),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: const Color(0x4DF2B84B)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.check, size: 13, color: AppColors.accent),
                  const SizedBox(width: 6),
                  Flexible(
                      child: Text(_hint!,
                          style: body(12, w: FontWeight.w500, color: AppColors.accent))),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('desc'),
            controller: _desc,
            style: body(15),
            decoration: _dec(out ? 'O que foi? Ex.: almoço' : 'O que foi? Ex.: salário'),
          ),
          const SizedBox(height: 16),
          Text('Categoria', style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final c in cats)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _chip(c.name, _cat == c.name,
                      () => setState(() {
                            _cat = c.name;
                            _hint = null;
                          }),
                      dot: c.color),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(out ? 'Pagamento' : 'Recebido em', style: body(12, color: AppColors.muted)),
            _dateButton(),
          ]),
          if (out) ...[
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip('Crédito', _method == _Method.credit,
                  () => setState(() {
                        _method = _Method.credit;
                        _hint = null;
                        if (_card == null && cards.length == 1) _card = cards.single.id;
                      }),
                  key: const Key('method_credit')),
              _chip('Débito', _method == _Method.debit,
                  () => setState(() {
                        _method = _Method.debit;
                        _inst = 1;
                        _hint = null;
                      }),
                  key: const Key('method_debit')),
              _chip('Dinheiro', _method == _Method.cash,
                  () => setState(() {
                        _method = _Method.cash;
                        _card = null;
                        _inst = 1;
                        _hint = null;
                      }),
                  key: const Key('method_cash')),
            ]),
            if (_method != _Method.cash) ...[
              const SizedBox(height: 14),
              Text(_method == _Method.credit ? 'Cartão' : 'Cartão usado (opcional)',
                  style: body(12, color: AppColors.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final c in cards)
                  _chip(c.name, _card == c.id,
                      () => setState(() {
                            // no débito o cartão é opcional: tocar de novo desmarca
                            _card = (_method == _Method.debit && _card == c.id) ? null : c.id;
                            _hint = null;
                          }),
                      dot: c.color, key: Key('pay_${c.id}')),
                _chip('+ Cartão', false, () async {
                  final id = await showCardForm(context);
                  if (id != null && mounted) setState(() => _card = id);
                }, key: const Key('payNewCard')),
              ]),
            ],
            if (_method == _Method.debit) ...[
              const SizedBox(height: 8),
              Text('Débito sai do saldo agora e conta neste mês.',
                  key: const Key('debitInfo'), style: body(12, color: AppColors.muted)),
            ],
            if (_method == _Method.cash) ...[
              const SizedBox(height: 8),
              Text('Dinheiro conta neste mês e não mexe no saldo da conta.',
                  key: const Key('cashInfo'), style: body(12, color: AppColors.muted)),
            ],
            if (_method == _Method.credit && _card == null) ...[
              const SizedBox(height: 8),
              Text('Escolha o cartão do crédito.',
                  key: const Key('pickCard'), style: body(12, color: AppColors.muted)),
            ],
            if (_method == _Method.credit && _card != null) ..._installmentsSection(cards),
          ],
          if ((led?.accounts.isNotEmpty ?? false) && (!out || _method == _Method.debit)) ...[
            const SizedBox(height: 12),
            Text(out ? 'Sai de qual conta' : 'Entra em qual conta',
                style: body(12, color: AppColors.muted)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip('Conta principal', _account == null, () => setState(() => _account = null),
                  key: const Key('acct_main')),
              for (final ac in led!.accounts)
                _chip(ac.name, _account == ac.id, () => setState(() => _account = ac.id),
                    key: Key('acct_${ac.id}')),
            ]),
          ],
          if (widget.editing == null && !(out && _method == _Method.credit && _inst > 1)) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('repeatSwitch'),
              contentPadding: EdgeInsets.zero,
              activeThumbColor: AppColors.accent,
              title: Text('Repetir todo mês', style: body(14, w: FontWeight.w500)),
              subtitle: _repeat
                  ? Text('Lança sozinho todo dia ${parseYmd(_date).day} (nos meses curtos, no último dia).',
                      key: const Key('repeatInfo'), style: body(12, color: AppColors.muted))
                  : Text('Aluguel, assinatura, salário...', style: body(12, color: AppColors.muted)),
              value: _repeat,
              onChanged: (v) => setState(() => _repeat = v),
            ),
          ],
          const SizedBox(height: 16),
          _keypad(),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('save'),
            onPressed: _done ? null : _save,
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent, foregroundColor: AppColors.accentInk,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Text(widget.editing != null ? 'Salvar alterações' : out ? 'Lançar gasto' : 'Lançar entrada',
                style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
          ),
        ],
      ),
      if (_done) const _DoneOverlay(),
    ]);
  }

  InputDecoration _dec(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: body(15, color: AppColors.muted),
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.accent)),
      );

  Widget _seg() {
    Widget b(String t, TxType v, Color bg, Color fg) {
      final on = _type == v;
      return Expanded(
        child: GestureDetector(
          onTap: () => _setType(v),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: on ? bg : Colors.transparent, borderRadius: BorderRadius.circular(9)),
            alignment: Alignment.center,
            child: Text(t, style: body(15, w: FontWeight.w500, color: on ? fg : AppColors.muted)),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line)),
      child: Row(children: [
        b('Saída', TxType.expense, AppColors.out, const Color(0xFF2B0D08)),
        b('Entrada', TxType.income, AppColors.inn, const Color(0xFF06241B)),
      ]),
    );
  }

  Widget _chip(String t, bool on, VoidCallback f, {int? dot, IconData? icon, Key? key}) => GestureDetector(
        key: key,
        onTap: f,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: on ? AppColors.surface2 : AppColors.surface,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: on ? AppColors.accent : AppColors.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (dot != null) ...[Dot(dot), const SizedBox(width: 6)],
            if (icon != null) ...[Icon(icon, size: 14, color: AppColors.muted), const SizedBox(width: 6)],
            Text(t, style: body(13)),
          ]),
        ),
      );

  Widget _keypad() {
    Widget k(String label, String v, {String? sem}) => Semantics(
          button: true,
          label: sem ?? label,
          child: GestureDetector(
            onTap: () => _key(v),
            child: Container(
              key: Key('key_$v'),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.line)),
              child: Text(label, style: display(22, w: FontWeight.w500)),
            ),
          ),
        );
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.1,
      children: [
        for (var i = 1; i <= 9; i++) k('$i', '$i'),
        k(',', ','),
        k('0', '0'),
        Semantics(
          button: true,
          label: 'Apagar',
          child: GestureDetector(
            onTap: () => _key('back'),
            child: Container(
              key: const Key('key_back'),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.line)),
              child: const Icon(Icons.backspace_outlined, color: AppColors.muted, size: 22),
            ),
          ),
        ),
      ],
    );
  }
}

class _DoneOverlay extends StatelessWidget {
  const _DoneOverlay();
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return Positioned.fill(
      child: Container(
        color: const Color(0xF012151C),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: reduce ? 1 : 0, end: 1),
              duration: const Duration(milliseconds: 700),
              builder: (_, t, __) => CustomPaint(size: const Size(96, 96), painter: _CheckPainter(t)),
            ),
            const SizedBox(height: 14),
            Text('Registrado', style: display(22)),
          ]),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = AppColors.inn
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final c = Offset(s.width / 2, s.height / 2);
    final circleT = (t / 0.55).clamp(0.0, 1.0);
    canvas.drawArc(Rect.fromCircle(center: c, radius: s.width * .46), -1.5708,
        6.28318 * circleT, false, p);
    final checkT = ((t - 0.45) / 0.55).clamp(0.0, 1.0);
    if (checkT > 0) {
      final a = Offset(s.width * .30, s.height * .52);
      final b = Offset(s.width * .44, s.height * .66);
      final d = Offset(s.width * .71, s.height * .36);
      final path = Path()..moveTo(a.dx, a.dy);
      if (checkT < .4) {
        final q = checkT / .4;
        path.lineTo(a.dx + (b.dx - a.dx) * q, a.dy + (b.dy - a.dy) * q);
      } else {
        path.lineTo(b.dx, b.dy);
        final q = (checkT - .4) / .6;
        path.lineTo(b.dx + (d.dx - b.dx) * q, b.dy + (d.dy - b.dy) * q);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_CheckPainter o) => o.t != t;
}
