import 'dart:io';
import 'dart:typed_data';

import 'package:caminho_financas/core/theme.dart';
import 'package:flutter/services.dart';

/// Em teste não há rede nem fontes do app; usa Cartão do sistema no lugar do
/// Ahem (cujos glifos são quadrados largos e geram overflow falso).
Future<void> loadTestFonts() async {
  disableWebFonts();
  final loader = FontLoader('Roboto');
  for (final f in ['Regular', 'Medium', 'Bold']) {
    final file = File('/usr/share/fonts/opentype/card/Cartão-$f.otf');
    if (file.existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(Uint8List.fromList(file.readAsBytesSync()))));
    }
  }
  await loader.load();
}
