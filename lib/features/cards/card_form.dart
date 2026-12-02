import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/models.dart';

/// Abre o formulário para criar ([card] nulo) ou editar um cartão.
/// Retorna o id do cartão salvo, ou null se cancelado.
Future<String?> showCardForm(BuildContext context, {CardAccount? card}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _CardForm(card: card),
    );

class _CardForm extends ConsumerStatefulWidget {
  const _CardForm({this.card});
  final CardAccount? card;
  @override
  ConsumerState<_CardForm> createState() => _CardFormState();
}

class _CardFormState extends ConsumerState<_CardForm> {
  late final _name = TextEditingController(text: widget.card?.name ?? '');
  late final _closing = TextEditingController(text: widget.card?.closingDay?.toString() ?? '');
  late final _due = TextEditingController(text: widget.card?.dueDay?.toString() ?? '');
  late final _limit = TextEditingController(
      text: widget.card?.limitCents == null ? '' : fieldFromCents(widget.card!.limitCents!));
  late int _color = widget.card?.color ?? cardColors[0];
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _closing.dispose();
    _due.dispose();
    _limit.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
        labelStyle: body(13, color: AppColors.muted),
        hintStyle: body(15, color: AppColors.muted),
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

  Future<void> _save() async {
    final repo = ref.read(repositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final closing = int.tryParse(_closing.text);
      final due = int.tryParse(_due.text);
      final limitText = _limit.text.replaceAll('.', '').trim();
      final limit = limitText.isEmpty ? null : centsFromTyped(limitText);
      final String id;
      if (widget.card == null) {
        id = await repo.addCard(
            name: _name.text, closingDay: closing ?? 0, dueDay: due ?? 0, color: _color,
            limitCents: limit);
      } else {
        id = widget.card!.id;
        await repo.updateCard(id,
            name: _name.text, closingDay: closing ?? 0, dueDay: due ?? 0, color: _color,
            limitCents: limit);
      }
      if (mounted) Navigator.pop(context, id);
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await ref.read(repositoryProvider).deleteCard(widget.card!.id);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _error = 'Este cartão tem compras e não pode ser apagado.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.card != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(editing ? 'Editar cartão' : 'Novo cartão', style: display(20)),
          const SizedBox(height: 4),
          Text('Use o nome que você reconhece, como "Nubank" ou "Itaú Platinum".',
              style: body(13, color: AppColors.muted)),
          const SizedBox(height: 16),
          TextField(
            key: const Key('cardName'),
            controller: _name,
            maxLength: 30,
            textCapitalization: TextCapitalization.words,
            style: body(16),
            decoration: _dec('Nome do cartão'),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                key: const Key('cardClosing'),
                controller: _closing,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 2,
                style: body(16),
                decoration: _dec('Fecha dia', hint: '1 a 31'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('cardDue'),
                controller: _due,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                maxLength: 2,
                style: body(16),
                decoration: _dec('Vence dia', hint: '1 a 31'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          TextField(
            key: const Key('cardLimit'),
            controller: _limit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            style: body(16),
            decoration: _dec('Limite (opcional)', hint: 'Ex.: 5.000,00').copyWith(prefixText: 'R\$ '),
          ),
          const SizedBox(height: 16),
          Text('Cor', style: body(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in cardColors)
              Semantics(
                button: true,
                selected: _color == c,
                label: 'Cor do cartão',
                child: GestureDetector(
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: _color == c ? AppColors.text : Colors.transparent, width: 3),
                    ),
                  ),
                ),
              ),
          ]),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, key: const Key('cardError'), style: body(13, color: AppColors.out)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('cardSave'),
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: AppColors.accentInk,
                  padding: const EdgeInsets.all(15),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: Text(editing ? 'Salvar' : 'Adicionar cartão',
                  style: body(16, w: FontWeight.w700, color: AppColors.accentInk)),
            ),
          ),
          if (editing)
            Center(
              child: TextButton(
                key: const Key('cardDelete'),
                onPressed: _delete,
                child: Text('Apagar cartão', style: body(14, color: AppColors.out)),
              ),
            ),
        ]),
      ),
    );
  }
}
