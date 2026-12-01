import '../core/dates.dart';
import 'models.dart';

/// Máximo de meses gerados de uma vez (se o app ficou muito tempo sem abrir).
const maxCatchUpMonths = 36;

/// Data do lançamento no mês [ym]: o dia da regra, ou o último dia do mês
/// quando ele é mais curto (dia 31 em fevereiro cai em 28/29).
String recurrenceDate(String ym, int day) {
  final d = day > daysIn(ym) ? daysIn(ym) : day;
  return '$ym-${d.toString().padLeft(2, '0')}';
}

/// Meses (YYYY-MM) cujo lançamento já deveria existir hoje e ainda não foi
/// gerado. Um mês só entra quando o dia dele já chegou: não cria lançamento
/// futuro.
List<String> dueMonths(Recurrence r, DateTime today) {
  final now = ymd(today);
  final out = <String>[];
  var ym = addMonths(r.lastMonth, 1);
  while (out.length < maxCatchUpMonths && recurrenceDate(ym, r.day).compareTo(now) <= 0) {
    out.add(ym);
    ym = addMonths(ym, 1);
  }
  return out;
}

/// Data do próximo lançamento que o app vai criar.
String nextDate(Recurrence r) => recurrenceDate(addMonths(r.lastMonth, 1), r.day);
