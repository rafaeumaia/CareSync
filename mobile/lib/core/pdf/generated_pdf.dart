import 'dart:typed_data';

/// Um PDF pronto para salvar ou compartilhar.
class GeneratedPdf {
  const GeneratedPdf({required this.bytes, required this.fileName});

  final Uint8List bytes;

  /// Nome sugerido do arquivo, com a extensão `.pdf`.
  final String fileName;

  int get sizeInBytes => bytes.lengthInBytes;
}

/// Nome de arquivo seguro a partir de [title] (sem acentos, minúsculo,
/// palavras separadas por hífen), seguido de [date] (`aaaa-mm-dd`) e `.pdf`.
String pdfFileName(String title, DateTime date) {
  const accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', //
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', //
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', //
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', //
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', //
    'ç': 'c', 'ñ': 'n',
  };
  final plain = title
      .toLowerCase()
      .split('')
      .map((c) => accents[c] ?? c)
      .join();
  final slug = plain
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${date.year}-${two(date.month)}-${two(date.day)}';
  return '${slug.isEmpty ? 'relatorio' : slug}-$stamp.pdf';
}
