import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';
import '../../domain/recurrence.dart';

/// Edita um lançamento recorrente. A mudança vale para os próximos meses; o
/// que já foi lançado não muda.
Future<void> showRecurrenceForm(BuildContext context, Recurrence rule) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _RecurrenceForm(rule: rule),
    );

class _RecurrenceForm extends ConsumerStatefulWidget {
  const _RecurrenceForm({required this.rule});
  final Recurrence rule;
  @override
  ConsumerState<_RecurrenceForm> createState() => _RecurrenceFormState();
}

class _RecurrenceFormState extends ConsumerState<_RecurrenceForm> {
  late final _desc = TextEditingController(text: widget.rule.desc);
  late final _amount = TextEditingController(text: fieldFromCents(widget.rule.amountCents));
  late final _day = TextEditingController(text: widget.rule.day.toString());
  late String _cat = widget.rule.cat;
  late String _pay = widget.rule.pay;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _desc.dispose();
    _amount.dispose();
    _day.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        counterText: '',
        labelStyle: body(13, color: AppColors.muted),
        filled: true,
        fillColor: AppColors.bg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: AppColors.accent)),
      );

  Widget _chip(String t, bool on, VoidCallback f, Key k) => GestureDetector(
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
      );

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).updateRecurrence(
            widget.rule.id,
            amountCents: centsFromTyped(_amount.text.replaceAll('.', '').trim()),
            desc: _desc.text,
            cat: _cat,
            pay: _pay,
            viaCard: widget.rule.viaCard,
            day: int.tryParse(_day.text) ?? 0,
          );
      if (mounted) Navigator.pop(context);
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Data do próximo lançamento com o dia digitado, como "05/03".
  String _nextText() {
    final r = widget.rule;
    final day = int.tryParse(_day.text);
    if (day == null || day < 1 || day > 31) return 'informe o dia';
    final d = nextDate(Recurrence(
        id: r.id, type: r.type, amountCents: r.amountCents, desc: r.desc, cat: r.cat,
        pay: r.pay, day: day, startMonth: r.startMonth, lastMonth: r.lastMonth));
    return '${d.substring(8, 10)}/${d.substring(5, 7)}';
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.rule;
    final income = r.type == TxType.income;
    final cards = ref.watch(ledgerProvider).value?.cards ?? const <CardAccount>[];
    final led = ref.watch(ledgerProvider).value;
    final cats = (income ? (led?.incomeCats ?? incomeCategories) : (led?.expenseCats ?? expenseCategories))
        .map((c) => c.name)
        .toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Editar recorrente', style: display(20)),
          const SizedBox(height: 4),
          Text('Vale a partir do próximo lançamento (${_nextText()}). O que já foi lançado não muda.',
              key: const Key('recFormInfo'), style: body(12, color: AppColors.muted)),
          const SizedBox(height: 16),
          TextField(
            key: const Key('recDesc'),
            controller: _desc,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            style: body(16),
            decoration: _dec('Nome'),
          ),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('recAmount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                style: body(16),
                decoration: _dec('Valor').copyWith(prefixText: 'R\$ '),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 110,
              child: TextField(
                key: const Key('recDay'),
                controller: _day,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 2,
                onChanged: (_) => setState(() {}),
                style: body(16),
                decoration: _dec('Todo dia'),
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Text('Categoria', style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in cats) _chip(c, _cat == c, () => setState(() => _cat = c), Key('recCat_$c')),
          ]),
          if (!income) ...[
            const SizedBox(height: 16),
            Text('Pago com', style: body(12, color: AppColors.muted)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              _chip('Débito', _pay == payAccount, () => setState(() => _pay = payAccount), const Key('recPay_acc')),
              _chip('Dinheiro', _pay == payCash, () => setState(() => _pay = payCash), const Key('recPay_cash')),
              for (final c in cards)
                _chip('${c.name} (crédito)', _pay == c.id, () => setState(() => _pay = c.id), Key('recPay_${c.id}')),
            ]),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, key: const Key('recError'), style: body(13, color: AppColors.out)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('recSave'),
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.accentInk,
                  padding: const EdgeInsets.all(15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text('Salvar', style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
            ),
          ),
        ]),
      ),
    );
  }
}
