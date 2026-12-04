import 'dart:typed_data';

/// Um PDF pronto para salvar ou compartilhar.
class GeneratedPdf {
  const GeneratedPdf({required this.bytes, required this.fileName});

  final Uint8List bytes;

  /// Nome sugerido do arquivo, com a extensão `.pdf`.
  final String fileName;

  int get sizeInBytes => bytes.lengthInBytes;
}
