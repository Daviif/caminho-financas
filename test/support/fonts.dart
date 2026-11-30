import 'dart:io';
import 'dart:typed_data';

import 'package:caminho_financas/core/theme.dart';
import 'package:flutter/services.dart';

/// Em teste não há rede nem as fontes do app, e a fonte padrão (Ahem) tem
/// glifos quadrados largos que geram overflow falso. Usa a Roboto que vem
/// dentro do próprio SDK do Flutter, então o resultado é o mesmo em qualquer
/// máquina e no CI.
Future<void> loadTestFonts() async {
  disableWebFonts();
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final dir = '$root/bin/cache/artifacts/material_fonts';

  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    var any = false;
    for (final f in files) {
      final file = File('$dir/$f');
      if (file.existsSync()) {
        any = true;
        loader.addFont(
            Future.value(ByteData.sublistView(Uint8List.fromList(file.readAsBytesSync()))));
      }
    }
    if (any) await loader.load();
  }

  await load('Roboto', ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}
