import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Cores do design system (PROJECT_SPEC.md, seção 5.1) usadas nos PDFs do
/// CareSync. Os PDFs são sempre claros, independentemente do tema do app.
abstract final class PdfBrand {
  static const primary = PdfColor.fromInt(0xFF2F80ED);

  /// `primary` a 20% sobre branco, opaco (transparência não é garantida em
  /// todos os leitores de PDF), para trilhos de barras de progresso.
  static const primaryTrack = PdfColor.fromInt(0xFFD5E6FB);
  static const foreground = PdfColor.fromInt(0xFF333333);
  static const muted = PdfColor.fromInt(0xFF666666);
  static const success = PdfColor.fromInt(0xFF27AE60);
  static const accent = PdfColor.fromInt(0xFF56CCF2);
  static const warning = PdfColor.fromInt(0xFFF2994A);
  static const destructive = PdfColor.fromInt(0xFFEB5757);
  static const surface = PdfColor.fromInt(0xFFF2F2F2);
  static const tint = PdfColor.fromInt(0xFFEAF6FF);
  static const border = PdfColor.fromInt(0xFFE0E0E0);
}

/// A fonte Inter (a mesma do app), embutida em `assets/fonts/` para que a
/// geração funcione sem internet e os acentos saiam corretos.
class PdfFonts {
  const PdfFonts({
    required this.regular,
    required this.semiBold,
    required this.bold,
  });

  final pw.Font regular;
  final pw.Font semiBold;
  final pw.Font bold;

  static Future<PdfFonts> load({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    Future<pw.Font> font(String file) async =>
        pw.Font.ttf(await assets.load('assets/fonts/$file'));
    return PdfFonts(
      regular: await font('Inter-Regular.ttf'),
      semiBold: await font('Inter-SemiBold.ttf'),
      bold: await font('Inter-Bold.ttf'),
    );
  }

  /// Tema base dos documentos: Inter 10pt em `foreground`.
  pw.ThemeData get theme =>
      pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        italic: regular,
        boldItalic: bold,
      ).copyWith(
        defaultTextStyle: pw.TextStyle(
          font: regular,
          fontBold: bold,
          fontSize: 10,
          color: PdfBrand.foreground,
        ),
      );
}
