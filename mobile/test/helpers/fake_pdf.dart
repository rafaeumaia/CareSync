import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/pdf/generated_pdf.dart';
import 'package:caresync/core/pdf/pdf_file_exporter.dart';

/// Registra o que seria salvo/compartilhado. [onSave] e [onShare] simulam
/// cancelamento, demora ou falha.
class FakePdfExporter implements PdfFileExporter {
  final saved = <GeneratedPdf>[];
  final shared = <GeneratedPdf>[];
  Future<bool> Function()? onSave;
  Future<void> Function()? onShare;

  @override
  Future<bool> save(GeneratedPdf pdf) async {
    saved.add(pdf);
    return onSave == null ? true : await onSave!();
  }

  @override
  Future<void> share(GeneratedPdf pdf) async {
    shared.add(pdf);
    await onShare?.call();
  }
}

/// No lugar do `PdfPreview` (que depende da renderização nativa): mostra o
/// nome do arquivo.
Widget fakePdfPageView(BuildContext context, GeneratedPdf pdf) =>
    Center(child: Text('Pré-visualização: ${pdf.fileName}'));

bool isPdf(List<int> bytes) =>
    bytes.length > 8 &&
    latin1.decode(bytes.take(5).toList()) == '%PDF-' &&
    latin1.decode(bytes.skip(bytes.length - 8).toList()).contains('%%EOF');

/// Toca em [finder] e espera a geração real do PDF (fontes e montagem são
/// assíncronas e precisam de tempo real). Com [settle] `false`, não espera
/// as animações (indicadores de carregamento giram sem parar).
Future<void> tapAndGenerate(
  WidgetTester tester,
  Finder finder, {
  bool settle = true,
}) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    await tester.tap(finder);
    for (var i = 0; i < 50; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await tester.pump();
    }
  });
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}
