import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';

/// Folha para dar baixa numa fatura: valor (a fatura inteira por padrão, ou
/// parcial), data e de onde saiu o dinheiro.
Future<void> showPayInvoiceSheet(BuildContext context, InvoiceInfo info) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _PayInvoiceSheet(info: info),
    );

class _PayInvoiceSheet extends ConsumerStatefulWidget {
  const _PayInvoiceSheet({required this.info});
  final InvoiceInfo info;
  @override
  ConsumerState<_PayInvoiceSheet> createState() => _PayInvoiceSheetState();
}

class _PayInvoiceSheetState extends ConsumerState<_PayInvoiceSheet> {
  late final TextEditingController _amount =
      TextEditingController(text: _field(widget.info.remaining));
  String _date = ymd(DateTime.now());
  String _source = payAccount;
  String? _account;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// 16050 → "160,50" (sempre com duas casas, para não parecer 160,5).
  static String _field(int c) => '${c ~/ 100},${(c % 100).toString().padLeft(2, '0')}';

  int get _cents => centsFromTyped(_amount.text.replaceAll('.', ''));

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: parseYmd(_date),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _date = ymd(d));
  }

  Future<void> _save() async {
    final cents = _cents;
    if (cents <= 0) {
      setState(() => _error = 'Digite um valor maior que zero.');
      return;
    }
    final i = widget.info;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).payInvoice(
            cardId: i.card.id,
            dueDate: i.cycle.due!,
            amountCents: cents,
            paidDate: _date,
            source: _source,
            accountId: _account,
          );
      if (!mounted) return;
      final quitou = cents >= i.remaining;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(quitou ? 'Fatura marcada como paga' : 'Pagamento parcial registrado')));
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(ledgerProvider).value?.accounts ?? const <Account>[];
    final i = widget.info;
    final more = _cents > i.remaining && i.remaining > 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 26, height: 18,
                decoration: BoxDecoration(color: Color(i.card.color), borderRadius: BorderRadius.circular(5))),
            const SizedBox(width: 10),
            Expanded(child: Text('Pagar fatura · ${i.card.name}', style: display(19), overflow: TextOverflow.ellipsis)),
          ]),
          const SizedBox(height: 6),
          Text(invoiceStatusText(i),
              key: const Key('payStatus'),
              style: body(13, w: FontWeight.w500, color: invoiceStatusColor(i))),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(14)),
            child: Column(children: [
              _sumRow('Total da fatura', brl(i.total)),
              if (i.paid > 0) _sumRow('Já pago', brl(i.paid)),
              _sumRow('Falta pagar', brl(i.remaining), bold: true, key: const Key('payRemaining')),
            ]),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('payAmount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            onChanged: (_) => setState(() => _error = null),
            style: body(20),
            decoration: InputDecoration(
              labelText: 'Valor pago',
              labelStyle: body(13, color: AppColors.muted),
              prefixText: 'R\$ ',
              filled: true,
              fillColor: AppColors.bg,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
          if (more) ...[
            const SizedBox(height: 6),
            Text('Maior que o que falta (juros ou multa?). Tudo bem, fica registrado.',
                key: const Key('payMore'), style: body(12, color: AppColors.muted)),
          ],
          const SizedBox(height: 12),
          Text('Pago com', style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            _chip('Débito (da conta)', _source == payAccount,
                () => setState(() => _source = payAccount), const Key('paySourceAcc')),
            _chip('Dinheiro', _source == payCash,
                () => setState(() => _source = payCash), const Key('paySourceCash')),
          ]),
          if (_source == payAccount && accounts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              _chip('Conta principal', _account == null, () => setState(() => _account = null),
                  const Key('payAcct_main')),
              for (final ac in accounts)
                _chip(ac.name, _account == ac.id, () => setState(() => _account = ac.id),
                    Key('payAcct_${ac.id}')),
            ]),
          ],
          const SizedBox(height: 6),
          Text(
              _source == payAccount
                  ? 'Sai do saldo da conta.'
                  : 'Não mexe no saldo da conta.',
              key: const Key('paySourceInfo'),
              style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text('Data do pagamento', style: body(12, color: AppColors.muted)),
            TextButton.icon(
              key: const Key('payDateBtn'),
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_outlined, size: 14, color: AppColors.muted),
              label: Text(friendlyDate(_date, DateTime.now()) == 'hoje'
                  ? 'Hoje, ${dayMonthShort(_date)}'
                  : dayMonthShort(_date), style: body(13, w: FontWeight.w500)),
            ),
          ]),
          if (_error != null) ...[
            Text(_error!, key: const Key('payError'), style: body(13, color: AppColors.out)),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('payConfirm'),
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.accentInk,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: Text('Confirmar pagamento',
                style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
          ),
        ]),
      ),
    );
  }

  Widget _sumRow(String k, String v, {bool bold = false, Key? key}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: body(13, color: AppColors.muted)),
          Text(v, key: key, style: body(bold ? 16 : 14, w: bold ? FontWeight.w700 : FontWeight.w500)),
        ]),
      );
}
