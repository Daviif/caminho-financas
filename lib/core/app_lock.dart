import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'providers.dart';
import 'theme.dart';

/// Confirma que é você (Face ID, Touch ID ou código do aparelho).
/// Fica atrás de uma interface para os testes.
abstract class AppAuthenticator {
  /// O aparelho tem Face ID, Touch ID ou código configurado?
  Future<bool> isAvailable();

  /// true = você foi reconhecido.
  Future<bool> authenticate(String reason);
}

class DeviceAuthenticator implements AppAuthenticator {
  final _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      // Aceita o código do aparelho quando o Face ID não reconhece.
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }
}

final authenticatorProvider = Provider<AppAuthenticator>((ref) => DeviceAuthenticator());

/// Cobre o app com a tela de bloqueio enquanto o bloqueio estiver ligado e
/// você não tiver se identificado; volta a bloquear ao ir para segundo plano.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  bool _unlocked = false;
  bool _prompting = false;
  bool _promptedOnce = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // O pedido do Face ID só deixa o app "inativo"; só o segundo plano tranca.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _promptedOnce = false;
      if (_unlocked) setState(() => _unlocked = false);
    } else if (state == AppLifecycleState.resumed) {
      _prompt();
    }
  }

  Future<void> _prompt() async {
    final on = ref.read(ledgerProvider).value?.lockOn ?? false;
    if (!on || _unlocked || _prompting) return;
    _prompting = true;
    final ok = await ref.read(authenticatorProvider).authenticate('Abrir o Caminho Finanças');
    _prompting = false;
    if (!mounted) return;
    if (ok) setState(() => _unlocked = true);
  }

  @override
  Widget build(BuildContext context) {
    final led = ref.watch(ledgerProvider);
    // Acabou de ligar o bloqueio (já confirmou com Face ID): não tranca na hora.
    ref.listen(ledgerProvider, (prev, next) {
      final was = prev?.value;
      if (was != null && !was.lockOn && next.value?.lockOn == true) _unlocked = true;
    });
    final on = led.value?.lockOn ?? false;
    // Enquanto os dados não carregam não dá para saber: não mostra nada.
    final loading = led.value == null;
    final locked = loading || (on && !_unlocked);
    if (on && !_unlocked && !_promptedOnce && !loading) {
      _promptedOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _prompt());
    }
    return Stack(children: [
      Positioned.fill(child: widget.child),
      if (locked)
        Positioned.fill(
          child: Container(
            key: const Key('lockScreen'),
            color: AppColors.bg,
            alignment: Alignment.center,
            child: loading
                ? const SizedBox.shrink()
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.lock_outline, size: 44, color: AppColors.accent),
                    const SizedBox(height: 16),
                    DefaultTextStyle(
                        style: display(20), child: const Text('Caminho Finanças')),
                    const SizedBox(height: 20),
                    FilledButton(
                        key: const Key('unlockBtn'),
                        onPressed: _prompt,
                        child: const Text('Desbloquear')),
                  ]),
          ),
        ),
    ]);
  }
}
