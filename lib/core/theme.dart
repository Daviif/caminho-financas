import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  static const bg = Color(0xFF12151C);
  static const surface = Color(0xFF1B212C);
  static const surface2 = Color(0xFF232B39);
  static const line = Color(0xFF2C3547);
  static const text = Color(0xFFE9ECF3);
  static const muted = Color(0xFF8E99AD);
  static const accent = Color(0xFFF2B84B);
  static const accentInk = Color(0xFF2A1D02);
  static const out = Color(0xFFF2735F);
  static const inn = Color(0xFF4CC3A0);
}

const tabular = [FontFeature.tabularFigures()];

/// Estilo de títulos e números (Bricolage Grotesque).
TextStyle display(double size, {FontWeight w = FontWeight.w700, Color? color}) {
  final base = TextStyle(
      fontSize: size, fontWeight: w, color: color ?? AppColors.text,
      fontFeatures: tabular, letterSpacing: size >= 30 ? -0.02 * size : 0);
  return _useFonts ? GoogleFonts.bricolageGrotesque(textStyle: base) : base;
}

/// Estilo de texto corrido (DM Sans).
TextStyle body(double size, {FontWeight w = FontWeight.w400, Color? color}) {
  final base = TextStyle(
      fontSize: size, fontWeight: w, color: color ?? AppColors.text,
      fontFeatures: tabular);
  return _useFonts ? GoogleFonts.dmSans(textStyle: base) : base;
}

bool _useFonts = true;

/// Desliga as fontes baixadas (usado em testes, sem rede).
void disableWebFonts() => _useFonts = false;

ThemeData buildTheme() {
  final scheme = const ColorScheme.dark(
    surface: AppColors.surface,
    primary: AppColors.accent,
    onPrimary: AppColors.accentInk,
    error: AppColors.out,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    canvasColor: AppColors.bg,
    splashFactory: NoSplash.splashFactory,
    textTheme: ThemeData.dark().textTheme.apply(
        bodyColor: AppColors.text, displayColor: AppColors.text),
  );
}
