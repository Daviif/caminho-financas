import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';

/// Coluna única de celular com barra inferior: Início, + (Lançar), Gastos.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440), child: child),
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
            color: AppColors.bg,
            border: Border(top: BorderSide(color: AppColors.line))),
        padding: EdgeInsets.fromLTRB(
            16, 8, 16, 10 + MediaQuery.of(context).padding.bottom * .6),
        child: Row(children: [
          Expanded(
              child: _Tab(
                  icon: Icons.home_outlined,
                  label: 'Início',
                  on: location == '/',
                  onTap: () => context.go('/'))),
          Semantics(
            button: true,
            label: 'Lançar transação',
            child: GestureDetector(
              onTap: () => context.go('/add'),
              child: Container(
                width: 54,
                height: 54,
                transform: Matrix4.translationValues(0, -14, 0),
                decoration: const BoxDecoration(
                  color: AppColors.accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(color: Color(0x52F2B84B), blurRadius: 22, offset: Offset(0, 8)),
                    BoxShadow(color: AppColors.bg, spreadRadius: 6),
                  ],
                ),
                child: const Icon(Icons.add, color: AppColors.accentInk, size: 28),
              ),
            ),
          ),
          Expanded(
              child: _Tab(
                  icon: Icons.donut_large,
                  label: 'Gastos',
                  on: location == '/spending' || location == '/year',
                  onTap: () => context.go('/spending'))),
        ]),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.icon, required this.label, required this.on, required this.onTap});
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = on ? AppColors.accent : AppColors.muted;
    return InkResponse(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: c, size: 24),
          const SizedBox(height: 3),
          Text(label, style: body(11, color: c)),
        ]),
      ),
    );
  }
}
