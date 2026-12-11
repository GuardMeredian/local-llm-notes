/// Тема приложения. Пациентская часть — крупная и контрастная,
/// кабинет куратора — плотная табличная.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

/// Базовая палитра: медицинский сине-зелёный, без «детских» цветов.
abstract final class DpColors {
  static const seed = Color(0xFF0F6E8C);
  static const ink = Color(0xFF16202A);
  static const muted = Color(0xFF5A6470);
  static const surface = Color(0xFFF6F8FA);
  static const card = Colors.white;
  static const line = Color(0xFFDCE3E9);

  static const green = Color(0xFF2E7D32);
  static const greenSoft = Color(0xFFE8F5E9);
  static const amber = Color(0xFFB26A00);
  static const amberSoft = Color(0xFFFFF4E0);
  static const red = Color(0xFFB3261E);
  static const redSoft = Color(0xFFFDE7E6);

  static const bpLine = Color(0xFF0D47A1);
  static const bpLine2 = Color(0xFF4527A0);
  static const gluLine = Color(0xFF006064);
}

ThemeData dpTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: DpColors.seed,
    brightness: Brightness.light,
    error: DpColors.red,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: DpColors.surface,
    appBarTheme: const AppBarTheme(
      backgroundColor: DpColors.card,
      surfaceTintColor: Colors.transparent,
      foregroundColor: DpColors.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: DpColors.ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: DpColors.card,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: DpColors.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: DpColors.line),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DpColors.card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DpColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DpColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
    ),
    dividerTheme: const DividerThemeData(color: DpColors.line, thickness: 1, space: 1),
    textTheme: base.textTheme.apply(bodyColor: DpColors.ink, displayColor: DpColors.ink),
  );
}

/// Material-цвета зоны: общий источник для бейджей, карточек и графиков.
extension ZoneColors on Zone {
  Color get fg => switch (this) {
        Zone.green => DpColors.green,
        Zone.yellow => DpColors.amber,
        Zone.red => DpColors.red,
      };

  Color get bg => switch (this) {
        Zone.green => DpColors.greenSoft,
        Zone.yellow => DpColors.amberSoft,
        Zone.red => DpColors.redSoft,
      };

  IconData get icon => switch (this) {
        Zone.green => Icons.check_circle_outline_rounded,
        Zone.yellow => Icons.visibility_outlined,
        Zone.red => Icons.emergency_outlined,
      };
}

/// Точка останова для больших экранов: кабинет куратора — десктопный.
const double wideBreakpoint = 1000;

bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= wideBreakpoint;
