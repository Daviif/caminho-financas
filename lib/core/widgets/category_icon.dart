import 'package:flutter/material.dart';

import '../../domain/models.dart';

/// Ícone de cada categoria (traço fino, como no design).
IconData categoryIcon(String cat) => switch (cat) {
      'Alimentação' => Icons.local_cafe_outlined,
      'Casa' => Icons.home_outlined,
      'Compras online' => Icons.shopping_bag_outlined,
      'Vestuário' => Icons.sell_outlined,
      'Transporte' => Icons.directions_car_outlined,
      'Lazer' => Icons.confirmation_number_outlined,
      'Assinaturas' => Icons.autorenew,
      'Serviços' => Icons.build_outlined,
      'Saúde' => Icons.add,
      'Investimentos' => Icons.trending_up,
      'Transferência' => Icons.swap_horiz,
      'Impostos e taxas' => Icons.receipt_long_outlined,
      'Salário' => Icons.payments_outlined,
      'Extra' => Icons.add_circle_outline,
      'Rendimentos' => Icons.trending_up,
      _ => Icons.more_horiz,
    };

/// Quadrado arredondado com o ícone da categoria na cor dela.
class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.cat, {super.key, this.size = 40});
  final String cat;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = Color(categoryColor(cat));
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          color: c.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(size * .35)),
      child: Icon(categoryIcon(cat), color: c, size: size * .5, semanticLabel: cat),
    );
  }
}
