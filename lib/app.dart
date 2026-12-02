import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'core/app_lock.dart';
import 'core/providers.dart';
import 'core/reminder_service.dart';

import 'core/theme.dart';
import 'core/widget_sync.dart';
import 'domain/models.dart';
import 'features/add/add_screen.dart';
import 'features/home/home_screen.dart';
import 'features/search/all_tx_screen.dart';
import 'features/shell.dart';
import 'features/spending/spending_screen.dart';
import 'features/year/year_screen.dart';

const _knownPaths = {'/', '/add', '/spending', '/all', '/year'};

/// Converte links como `caminho://app/add` (widget, Atalhos, Toque nas Costas)
/// ou `caminho://add` em uma rota interna. Retorna null se nada a mudar.
/// Qualquer destino desconhecido vira o Início.
String? routeForLink(Uri u) {
  var path = u.path;
  if (u.scheme == 'caminho') {
    path = (u.host.isEmpty || u.host == 'app') ? u.path : '/${u.host}${u.path}';
  }
  if (path.length > 1 && path.endsWith('/')) path = path.substring(0, path.length - 1);
  if (path.isEmpty) path = '/';
  if (!_knownPaths.contains(path)) path = '/';
  return path == u.path && u.scheme != 'caminho' ? null : path;
}

GoRouter buildRouter({String initialLocation = '/'}) => GoRouter(
      initialLocation: initialLocation,
      redirect: (context, state) => routeForLink(state.uri),
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              AppShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/', pageBuilder: (c, s) => _page(s, const HomeScreen())),
            GoRoute(
                path: '/add',
                pageBuilder: (c, s) => _page(
                    s,
                    AddScreen(
                        editing: s.extra is PurchaseRef ? s.extra as PurchaseRef : null))),
            GoRoute(path: '/year', pageBuilder: (c, s) => _page(s, const YearScreen())),
            GoRoute(path: '/all', pageBuilder: (c, s) => _page(s, const AllTxScreen())),
            GoRoute(
                path: '/spending',
                pageBuilder: (c, s) => _page(s, const SpendingScreen())),
          ],
        ),
      ],
    );

Page<void> _page(GoRouterState s, Widget w) =>
    NoTransitionPage<void>(key: s.pageKey, child: w);

class CaminhoApp extends StatefulWidget {
  const CaminhoApp({super.key, this.initialLocation = '/'});
  final String initialLocation;

  @override
  State<CaminhoApp> createState() => _CaminhoAppState();
}

class _CaminhoAppState extends State<CaminhoApp> with WidgetsBindingObserver {
  late final GoRouter _router = buildRouter(initialLocation: widget.initialLocation);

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

  /// O app pode ficar dias aberto em segundo plano: ao voltar, lança o que
  /// as regras recorrentes já devem.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final c = ProviderScope.containerOf(context, listen: false);
    c.read(repositoryProvider).applyRecurrences().ignore();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'Caminho Finanças',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        routerConfig: _router,
        builder: (context, child) => AppLockGate(
          child: WidgetSync(
            child: ReminderSync(
              child: DefaultTextStyle(
                  style: body(15), child: child ?? const SizedBox.shrink()),
            ),
          ),
        ),
      );
}

