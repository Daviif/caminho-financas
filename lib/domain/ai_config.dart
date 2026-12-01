/// Servidor de IA que o usuário configurou no próprio aparelho.
class AiConfig {
  const AiConfig({required this.url, this.token = ''});
  final String url;
  final String token;
}

bool _isLocalHost(String h) =>
    h == 'localhost' ||
    h == '127.0.0.1' ||
    h == '10.0.2.2' ||
    h.startsWith('192.168.') ||
    h.startsWith('10.') ||
    RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(h);

/// Valida o endereço do servidor. Exige HTTPS (o token e as frases passam por
/// ele); HTTP só vale para rede local, para quem testa em casa.
/// Retorna a mensagem de erro, ou null se estiver ok.
String? validateAiUrl(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return 'Cole o endereço do seu servidor.';
  final u = Uri.tryParse(s);
  if (u == null || !u.hasScheme || u.host.isEmpty) {
    return 'Endereço inválido. Exemplo: https://meu-servidor.workers.dev';
  }
  if (u.scheme == 'https') return null;
  if (u.scheme == 'http') {
    return _isLocalHost(u.host)
        ? null
        : 'Use https://. Com http, o token e suas frases viajariam sem proteção.';
  }
  return 'O endereço deve começar com https://';
}
