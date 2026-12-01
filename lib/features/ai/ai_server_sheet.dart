import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/ai_config.dart';
import '../../domain/claude_phrase_parser.dart';
import '../../domain/phrase_parser.dart';

/// Folha para configurar o servidor de IA (a frase interpretada pela Claude).
/// Fica só neste aparelho: nada vai para o código nem para o GitHub.
Future<void> showAiServerSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => const _AiServerSheet(),
    );

class _AiServerSheet extends ConsumerStatefulWidget {
  const _AiServerSheet();
  @override
  ConsumerState<_AiServerSheet> createState() => _AiServerSheetState();
}

class _AiServerSheetState extends ConsumerState<_AiServerSheet> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  String? _msg;
  bool _msgOk = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final c = ref.read(aiConfigProvider);
    _url = TextEditingController(text: c?.url ?? '');
    _token = TextEditingController(text: c?.token ?? '');
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: body(13, color: AppColors.muted),
        hintStyle: body(14, color: AppColors.muted),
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

  void _say(String m, {bool ok = false}) => setState(() {
        _msg = m;
        _msgOk = ok;
      });

  Future<void> _test() async {
    final err = validateAiUrl(_url.text);
    if (err != null) return _say(err);
    setState(() {
      _busy = true;
      _msg = null;
    });
    final cards = ref.read(ledgerProvider).value?.cards ?? const [];
    final r = await ClaudePhraseParser(
      endpoint: Uri.parse(_url.text.trim()),
      token: _token.text.trim(),
      fallback: RulePhraseParser(),
      client: ref.read(httpClientProvider),
      timeout: const Duration(seconds: 10),
    ).check(cards);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      final p = r.sample!;
      _say('Funcionou: "20 café" virou ${brl(p.amountCents)} em ${p.cat}.', ok: true);
    } else {
      _say(r.message);
    }
  }

  Future<void> _save() async {
    try {
      await ref.read(repositoryProvider).saveAiConfig(_url.text, _token.text);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Servidor de IA ligado')));
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _off() async {
    await ref.read(repositoryProvider).clearAiConfig();
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('IA desligada: só as regras locais')));
  }

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(aiConfigProvider) != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Servidor de IA', style: display(20))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                  color: AppColors.surface2, borderRadius: BorderRadius.circular(99)),
              child: Text(on ? 'Ligado' : 'Desligado',
                  key: const Key('aiState'),
                  style: body(12, w: FontWeight.w700, color: on ? AppColors.inn : AppColors.muted)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(
            'Opcional. Com um servidor seu, a Claude entende frases mais livres no campo "Lançar por frase". '
            'Sem ele, o app usa as regras locais e funciona offline.',
            style: body(13, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('aiUrl'),
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            style: body(15),
            decoration: _dec('Endereço do servidor', hint: 'https://meu-servidor.workers.dev'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('aiToken'),
            controller: _token,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            style: body(15),
            decoration: _dec('Token (se você configurou um)'),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppColors.bg, borderRadius: BorderRadius.circular(12)),
            child: Text(
              'Privacidade: ao ligar, o texto da frase e os nomes dos seus cartões são enviados ao SEU servidor, '
              'que os repassa à Claude API. Valores e saldos nunca são enviados. '
              'O endereço e o token ficam só neste aparelho.',
              style: body(12, color: AppColors.muted),
            ),
          ),
          if (_msg != null) ...[
            const SizedBox(height: 12),
            Text(_msg!,
                key: const Key('aiResult'),
                style: body(13, w: FontWeight.w500, color: _msgOk ? AppColors.inn : AppColors.out)),
          ],
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('aiTest'),
                onPressed: _busy ? null : _test,
                style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.line),
                    padding: const EdgeInsets.all(14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                child: Text(_busy ? 'Testando…' : 'Testar conexão',
                    style: body(14, w: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                key: const Key('aiSave'),
                onPressed: _busy ? null : _save,
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.accent,
                    foregroundColor: AppColors.accentInk,
                    padding: const EdgeInsets.all(14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                child: Text('Salvar', style: body(14, w: FontWeight.w700, color: AppColors.accentInk)),
              ),
            ),
          ]),
          if (on)
            Center(
              child: TextButton(
                key: const Key('aiOff'),
                onPressed: _off,
                child: Text('Desligar a IA', style: body(14, color: AppColors.out)),
              ),
            ),
        ]),
      ),
    );
  }
}
