import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'core/theme.dart';
import 'features/add/add_screen.dart';
import 'features/home/home_screen.dart';
import 'features/shell.dart';
import 'features/spending/spending_screen.dart';

GoRouter buildRouter({String initialLocation = '/'}) => GoRouter(
      initialLocation: initialLocation,
      routes: [
        ShellRoute(
          builder: (context, state, child) =>
              AppShell(location: state.uri.path, child: child),
          routes: [
            GoRoute(path: '/', pageBuilder: (c, s) => _page(s, const HomeScreen())),
            GoRoute(path: '/add', pageBuilder: (c, s) => _page(s, const AddScreen())),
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

class _CaminhoAppState extends State<CaminhoApp> {
  late final GoRouter _router = buildRouter(initialLocation: widget.initialLocation);

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'Caminho Finanças',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        routerConfig: _router,
        builder: (context, child) => DefaultTextStyle(
            style: body(15), child: child ?? const SizedBox.shrink()),
      );
}

