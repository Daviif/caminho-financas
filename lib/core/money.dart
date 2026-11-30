/// Formata centavos como moeda pt-BR: "R$ 1.234,56". Sem depender de locale.
String brl(int cents) {
  final neg = cents < 0;
  final abs = cents.abs();
  final reais = (abs ~/ 100).toString();
  final cs = (abs % 100).toString().padLeft(2, '0');
  final buf = StringBuffer();
  for (var i = 0; i < reais.length; i++) {
    if (i > 0 && (reais.length - i) % 3 == 0) buf.write('.');
    buf.write(reais[i]);
  }
  return '${neg ? '-' : ''}R\$ $buf,$cs';
}

/// Converte "12,5" ou "12,50" (digitado no teclado) em centavos.
int centsFromTyped(String s) {
  if (s.isEmpty) return 0;
  final parts = s.split(',');
  final whole = int.tryParse(parts[0].isEmpty ? '0' : parts[0]) ?? 0;
  var frac = parts.length > 1 ? parts[1] : '';
  frac = frac.padRight(2, '0').substring(0, 2);
  return whole * 100 + (int.tryParse(frac) ?? 0);
}

/// Converte o valor extraído de uma frase ("1.250,50", "3.000", "45,9", "20")
/// em centavos. Retorna null se inválido.
int? centsFromPhraseAmount(String raw) {
  String norm;
  if (raw.contains(',')) {
    norm = raw.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(raw)) {
    norm = raw.replaceAll('.', '');
  } else {
    norm = raw;
  }
  final v = double.tryParse(norm);
  if (v == null) return null;
  return (v * 100).round();
}
