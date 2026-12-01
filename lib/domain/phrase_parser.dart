import '../core/dates.dart';
import '../core/money.dart';
import 'installments.dart';
import 'models.dart';

class ParsedPhrase {
  const ParsedPhrase({
    required this.type,
    required this.amountCents,
    required this.cat,
    required this.pay,
    required this.date,
    required this.desc,
    this.installments = 1,
    this.viaCard,
  });
  final TxType type;
  final int amountCents;
  final String cat;
  final String pay;
  final String date;
  final String desc;
  final int installments; // 1 = à vista
  final String? viaCard; // débito feito com este cartão
}

/// Interface para trocar a implementação (regras → IA) sem tocar na UI.
abstract class PhraseParser {
  Future<ParsedPhrase?> parse(String text, List<CardAccount> cards);
}

class RulePhraseParser implements PhraseParser {
  RulePhraseParser({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;

  @override
  Future<ParsedPhrase?> parse(String text, List<CardAccount> cards) async =>
      parseSync(text, cards);

  static final _keywords = <(String, RegExp)>[
    ('Alimentação', RegExp(r'mercado|restaurante|almo[cç]o|jantar|caf[eé]|lanche|ifood|padaria|pizza|hamb[uú]rguer|a[cç]ougue|sorvete')),
    ('Transporte', RegExp(r'uber|\b99\b|gasolina|combust[ií]vel|[oô]nibus|estacionamento|ped[aá]gio|metr[oô]')),
    ('Assinaturas', RegExp(r'netflix|spotify|assinatura|prime|disney|youtube premium|icloud')),
    ('Casa', RegExp(r'\bluz\b|[aá]gua|internet|aluguel|condom[ií]nio|g[aá]s|reforma')),
    ('Compras online', RegExp(r'amazon|shopee|mercado livre|aliexpress|shein|compra online')),
    ('Vestuário', RegExp(r'roupa|t[eê]nis|camisa|cal[cç]a|sapato|vestido')),
    ('Lazer', RegExp(r'cinema|\bbar\b|show|jogo|viagem|festa|balada|ingresso')),
    ('Saúde', RegExp(r'farm[aá]cia|rem[eé]dio|consulta|exame|dentista|academia')),
    ('Investimentos', RegExp(r'investi|cdb|tesouro|aporte|a[cç][aã]o|fii')),
    ('Transferência', RegExp(r'\bpix\b|transferi|transfer[eê]ncia|\bted\b')),
    ('Impostos e taxas', RegExp(r'imposto|taxa|iptu|ipva|multa|tarifa')),
    ('Serviços', RegExp(r'barbeiro|cabeleireiro|lavanderia|conserto|encanador|diarista|servi[cç]o')),
  ];
  static final _incomeWords =
      RegExp(r'recebi|sal[aá]rio|ganhei|entrou|rendimento|dividendo|freela|reembolso');
  static final _amountRe = RegExp(r'\d[\d.]*,\d{1,2}|\d[\d.]*');
  // "3x", "em 3 vezes", "10 parcelas", "parcelado em 6x"
  static final _installRe =
      RegExp(r'(?:parcelad[oa]\s+)?(?:em\s+)?(\d{1,2})\s*(?:x|vezes|parcelas?)\b');

  ParsedPhrase? parseSync(String text, List<CardAccount> cards) {
    var t = text.toLowerCase().trim();
    // Tira "em 3x" antes de procurar o valor, para "3x" não virar R$ 3.
    var installments = 1;
    final im = _installRe.firstMatch(t);
    if (im != null) {
      final n = int.parse(im.group(1)!);
      if (n >= 1 && n <= maxInstallments) installments = n;
      t = t.replaceFirst(im.group(0)!, ' ');
    }
    final m = _amountRe.firstMatch(t);
    if (m == null) return null;
    final raw = m.group(0)!;
    final cents = centsFromPhraseAmount(raw);
    if (cents == null || cents <= 0) return null;

    final type = _incomeWords.hasMatch(t) ? TxType.income : TxType.expense;
    var cat = 'Outros';
    if (type == TxType.income) {
      cat = RegExp(r'sal[aá]rio').hasMatch(t)
          ? 'Salário'
          : RegExp(r'rendimento|dividendo').hasMatch(t)
              ? 'Rendimentos'
              : 'Extra';
    } else {
      for (final (c, re) in _keywords) {
        if (re.hasMatch(t)) {
          cat = c;
          break;
        }
      }
    }

    // Forma de pagamento. Cartão citado pelo nome (ou "cartão"/"crédito" soltos).
    String? cardId;
    for (final c in cards) {
      if (t.contains(c.name.toLowerCase())) cardId = c.id;
    }
    final mentionsCard = RegExp(r'cart[aã]o|cr[eé]dito').hasMatch(t);
    if (cardId == null && mentionsCard && cards.isNotEmpty) cardId = cards.first.id;
    final isDebit = RegExp(r'd[eé]bito').hasMatch(t);
    final isCash = RegExp(r'dinheiro|esp[eé]cie|em m[aã]os').hasMatch(t);

    var pay = payAccount;
    String? viaCard;
    if (type == TxType.expense) {
      if (isCash) {
        pay = payCash;
      } else if (isDebit) {
        pay = payAccount; // débito sai da conta; guarda o cartão, se citado
        viaCard = cardId;
      } else if (cardId != null) {
        pay = cardId; // crédito
      }
    }

    var date = ymd(_clock());
    if (t.contains('ontem')) {
      final n = _clock();
      date = ymd(DateTime(n.year, n.month, n.day - 1));
    }

    var desc = t
        .replaceFirst(raw, ' ')
        .replaceAll(RegExp(r'r\$|reais|real|ontem|hoje'), ' ');
    // Nome do cartão primeiro (pode ter acento, que \w não cobre), com o
    // "no/na/do/da" e o "cartão" que o antecedem.
    for (final c in cards) {
      desc = desc.replaceAll(
          RegExp('(?:(?:no|na|do|da)\\s+)?(?:cart[aã]o\\s+)?${RegExp.escape(c.name.toLowerCase())}'),
          ' ');
    }
    desc = desc.replaceAll(RegExp(r'(no|na|do|da)?\s*cart[aã]o\s*\w*'), ' ');
    desc = desc
        .replaceAll(
            RegExp(r'\b(gastei|paguei|comprei|recebi|ganhei|parcelado|parcelada|d[eé]bito|cr[eé]dito|dinheiro|com|em|no|na|de|do|da|um|uma|o|a|por|pra|para|e)\b'),
            ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    desc = desc.isEmpty ? cat : desc[0].toUpperCase() + desc.substring(1);

    // Só compra no cartão pode ser parcelada.
    if (type == TxType.income || pay == payAccount || pay == payCash) installments = 1;
    return ParsedPhrase(
        type: type,
        amountCents: cents,
        cat: cat,
        pay: pay,
        date: date,
        desc: desc,
        installments: installments,
        viaCard: viaCard);
  }
}
