import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Entrada e saída de arquivos do backup (folha de compartilhar e seletor de
/// arquivos do iPhone). Fica atrás de uma interface para os testes trocarem.
abstract class BackupIo {
  /// Abre a folha de compartilhar com o arquivo (Arquivos, AirDrop, iCloud...).
  Future<void> share({required String fileName, required String content});

  /// Deixa escolher um arquivo .json e devolve o texto; nulo se cancelar.
  Future<String?> pickJson();
}

class DeviceBackupIo implements BackupIo {
  @override
  Future<void> share({required String fileName, required String content}) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$fileName');
    await f.writeAsString(content, flush: true);
    try {
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: fileName));
    } finally {
      // o backup tem dados financeiros: não deixa cópia no cache do app
      if (await f.exists()) await f.delete();
    }
  }

  @override
  Future<String?> pickJson() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['json']);
    final path = file?.path;
    if (path == null) return null;
    // só lê: o arquivo escolhido pode ser o original do usuário
    return File(path).readAsString();
  }
}

final backupIoProvider = Provider<BackupIo>((ref) => DeviceBackupIo());
