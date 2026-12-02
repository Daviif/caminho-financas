import '../core/dates.dart';
import 'ledger.dart';

/// Configuração dos lembretes de fatura (fica só neste aparelho).
class ReminderConfig {
  const ReminderConfig({this.on = false, this.daysBefore = 2});
  final bool on;
  final int daysBefore; // avisa N dias antes do vencimento (0 a 7)

  /// Escolhas oferecidas na tela.
  static const dayOptions = [1, 2, 3, 5, 7];

  @override
  bool operator ==(Object o) => o is ReminderConfig && o.on == on && o.daysBefore == daysBefore;
  @override
  int get hashCode => Object.hash(on, daysBefore);
}

/// Hora do dia em que os lembretes tocam.
const reminderHour = 9;

/// Um aviso a agendar no iPhone.
class Reminder {
  const Reminder({required this.id, required this.when, required this.title, required this.body});
  final int id;
  final DateTime when;
  final String title;
  final String body;

  @override
  bool operator ==(Object o) =>
      o is Reminder && o.id == id && o.when == when && o.title == title && o.body == body;
  @override
  int get hashCode => Object.hash(id, when, title, body);
}

/// iOS guarda no máximo 64 avisos agendados por app.
const maxReminders = 60;

int _id(String key) {
  // hash estável (String.hashCode muda entre execuções)
  var h = 0x811c9dc5;
  for (final c in key.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

/// Avisos das faturas fechadas ainda a pagar: [daysBefore] dias antes, no dia
/// do vencimento e no dia seguinte se continuar sem pagar. Só avisos que
/// ainda vão acontecer. O texto não leva valores, porque aparece na tela
/// bloqueada.
List<Reminder> planReminders(Ledger l, DateTime now, ReminderConfig cfg) {
  if (!cfg.on) return const [];
  final out = <Reminder>[];
  DateTime at(String ymdStr, int plusDays) {
    final d = parseYmd(ymdStr);
    return DateTime(d.year, d.month, d.day + plusDays, reminderHour);
  }

  void add(String key, DateTime when, String title, String body) {
    if (!when.isAfter(now)) return;
    out.add(Reminder(id: _id(key), when: when, title: title, body: body));
  }

  // A fatura aberta também entra: ela fecha e vence mesmo que o app não seja
  // aberto até lá, e os avisos precisam já estar agendados.
  final invoices = [
    ...l.pendingInvoices(now),
    for (final c in l.cards)
      if (!c.isIncomplete)
        if (l.invoiceInfo(c, Ledger.cycleOf(c, now), now) case final o
            when o.status == InvoiceStatus.open && o.total > 0 && o.cycle.due != null)
          o,
  ];
  for (final i in invoices) {
    final due = i.cycle.due!;
    final name = i.card.name;
    final k = '${i.card.id}|$due';
    final label = dayMonthShort(due);
    final before = cfg.daysBefore;
    if (before > 0) {
      add('$k|before', at(due, -before), 'Fatura $name',
          'Vence ${before == 1 ? 'amanhã' : 'em $before dias'} ($label).');
    }
    add('$k|due', at(due, 0), 'Fatura $name vence hoje', 'Não esqueça de pagar ($label).');
    add('$k|late', at(due, 1), 'Fatura $name venceu', 'Venceu em $label e ainda não foi paga.');
  }
  out.sort((a, b) => a.when.compareTo(b.when));
  return out.length > maxReminders ? out.sublist(0, maxReminders) : out;
}
