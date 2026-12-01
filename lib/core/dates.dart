String _p(int n) => n.toString().padLeft(2, '0');

String ymd(DateTime d) => '${d.year}-${_p(d.month)}-${_p(d.day)}';
String ymOf(String date) => date.substring(0, 7);

DateTime parseYmd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1], p[2]);
}

String addMonths(String ym, int k) {
  final p = ym.split('-').map(int.parse).toList();
  final d = DateTime(p[0], p[1] + k, 1);
  return '${d.year}-${_p(d.month)}';
}

int daysIn(String ym) {
  final p = ym.split('-').map(int.parse).toList();
  return DateTime(p[0], p[1] + 1, 0).day;
}

const _months = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'
];
const _weekdays = [
  'segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira',
  'sexta-feira', 'sábado', 'domingo'
];

String monthLabel(String ym) {
  final p = ym.split('-').map(int.parse).toList();
  return '${_months[p[1] - 1]} de ${p[0]}';
}

String dayLabel(String date) {
  final d = parseYmd(date);
  return '${_weekdays[d.weekday - 1]}, ${d.day} de ${_months[d.month - 1]}';
}

const _monthsShort = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez'
];

/// "2026-12-20" → "20 dez".
String dayMonthShort(String date) {
  final d = parseYmd(date);
  return '${d.day} ${_monthsShort[d.month - 1]}';
}

/// "hoje", "ontem" ou "29 nov", para listas de lançamentos.
String friendlyDate(String date, DateTime now) {
  final today = ymd(now);
  if (date == today) return 'hoje';
  if (date == ymd(DateTime(now.year, now.month, now.day - 1))) return 'ontem';
  return dayMonthShort(date);
}
