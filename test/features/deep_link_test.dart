import 'package:caminho_financas/app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('links do widget/Atalhos viram rotas internas', () {
    expect(routeForLink(Uri.parse('caminho://app/add')), '/add');
    expect(routeForLink(Uri.parse('caminho://add')), '/add');
    expect(routeForLink(Uri.parse('caminho://app/spending')), '/spending');
    expect(routeForLink(Uri.parse('caminho://app')), '/');
    expect(routeForLink(Uri.parse('caminho://app/add/')), '/add');
  });
  test('rotas internas válidas não são alteradas; desconhecidas vão ao Início', () {
    expect(routeForLink(Uri.parse('/add')), isNull);
    expect(routeForLink(Uri.parse('/')), isNull);
    expect(routeForLink(Uri.parse('/spending')), isNull);
    expect(routeForLink(Uri.parse('/qualquer-coisa')), '/');
    expect(routeForLink(Uri.parse('caminho://app/hack')), '/');
  });
}
