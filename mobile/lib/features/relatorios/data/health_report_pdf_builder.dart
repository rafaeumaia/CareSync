import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/pdf/pdf_theme.dart';
import '../../consultas/domain/consulta.dart';
import '../domain/health_report.dart';
import 'health_report_content.dart';

/// Monta o PDF de um relatório de saúde (A4, retrato) a partir de
/// [HealthReportData]:
/// - cabeçalho em todas as páginas (coração e "CareSync" em azul, título à
///   direita) e rodapé com a data de geração e "Página x de y";
/// - título, bloco de identificação (paciente, quando houver; quem gerou;
///   quando; o que contém);
/// - uma seção por assunto, com a faixa lateral na cor do domínio no app
///   (indicadores em vermelho, consultas em azul, medicamentos em verde,
///   alimentação em laranja, hidratação em azul-claro), tabelas e, quando
///   não há registros, uma mensagem no lugar da tabela.
/// - nenhum valor é classificado como normal ou alterado.
///
/// Não depende de Flutter nem de backend: recebe os dados prontos.
class HealthReportPdfBuilder {
  HealthReportPdfBuilder({Future<PdfFonts> Function()? loadFonts})
    : _loadFonts = loadFonts ?? PdfFonts.load;

  final Future<PdfFonts> Function() _loadFonts;
  Future<PdfFonts>? _fonts;

  /// Coração do lucide (o mesmo do app), preenchido.
  static const _heartSvg =
      '<svg viewBox="0 0 24 24" xmlns="http://www.w3.org/2000/svg">'
      '<path fill="#2F80ED" stroke="#2F80ED" stroke-width="2" '
      'stroke-linejoin="round" d="M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 '
      '16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 '
      '2.3 1.5 4.05 3 5.5l7 7Z"/></svg>';

  static PdfColor _sectionColor(SecaoRelatorio secao) => switch (secao) {
    SecaoRelatorio.indicadores => PdfBrand.destructive,
    SecaoRelatorio.consultas => PdfBrand.primary,
    SecaoRelatorio.medicacoes => PdfBrand.success,
    SecaoRelatorio.alimentacao => PdfBrand.warning,
    SecaoRelatorio.hidratacao => PdfBrand.accent,
  };

  Future<Uint8List> build(HealthReportData data) async {
    final fonts = await (_fonts ??= _loadFonts());
    final s = _Styles(fonts);
    final doc = pw.Document(
      title: data.title,
      author: data.generatedBy ?? 'CareSync',
      creator: 'CareSync',
      subject: 'Relatório de saúde',
      theme: fonts.theme,
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(40, 32, 40, 32),
        header: (context) => _header(data, s),
        footer: (context) => _footer(context, data, s),
        build: (context) => [
          pw.Text(data.title, style: s.title),
          pw.SizedBox(height: 12),
          _identification(data, s),
          for (final secao in HealthReportContent.sections(data)) ...[
            pw.SizedBox(height: 20),
            ..._section(secao, data, s),
          ],
          pw.SizedBox(height: 24),
          pw.Text(
            'Este relatório reúne as informações registradas no CareSync '
            'até a data de geração.',
            style: s.note,
          ),
        ],
      ),
    );
    return doc.save();
  }

  pw.Widget _header(HealthReportData data, _Styles s) => pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 16),
    padding: const pw.EdgeInsets.only(bottom: 8),
    decoration: const pw.BoxDecoration(
      border: pw.Border(
        bottom: pw.BorderSide(color: PdfBrand.primary, width: 1.5),
      ),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.SvgImage(svg: _heartSvg, width: 16, height: 16),
        pw.SizedBox(width: 6),
        pw.Text('CareSync', style: s.brand),
        pw.Spacer(),
        pw.Text(data.title, style: s.small),
      ],
    ),
  );

  pw.Widget _footer(pw.Context context, HealthReportData data, _Styles s) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 12),
        padding: const pw.EdgeInsets.only(top: 6),
        decoration: const pw.BoxDecoration(
          border: pw.Border(
            top: pw.BorderSide(color: PdfBrand.border, width: 0.5),
          ),
        ),
        child: pw.Row(
          children: [
            pw.Text(
              'Gerado pelo CareSync em '
              '${HealthReportContent.dateTime(data.generatedAt)}',
              style: s.small,
            ),
            pw.Spacer(),
            pw.Text(
              'Página ${context.pageNumber} de ${context.pagesCount}',
              style: s.small,
            ),
          ],
        ),
      );

  pw.Widget _identification(HealthReportData data, _Styles s) => pw.Container(
    padding: const pw.EdgeInsets.all(12),
    decoration: const pw.BoxDecoration(
      color: PdfBrand.tint,
      borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
    ),
    child: pw.Table(
      columnWidths: const {
        0: pw.IntrinsicColumnWidth(),
        1: pw.FlexColumnWidth(),
      },
      children: [
        for (final (label, value) in HealthReportContent.identification(data))
          pw.TableRow(
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.only(right: 16, bottom: 4),
                child: pw.Text(label, style: s.label),
              ),
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 4),
                child: pw.Text(value, style: s.body),
              ),
            ],
          ),
      ],
    ),
  );

  /// Faixa colorida + título e escopo numa `Row`, que não se divide entre
  /// páginas (uma coluna com borda seria partida no pé da página).
  pw.Widget _sectionHeader(SecaoRelatorio secao, String scope, _Styles s) =>
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 8),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(width: 3, height: 32, color: _sectionColor(secao)),
            pw.SizedBox(width: 8),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(secao.label, style: s.heading),
                  pw.SizedBox(height: 2),
                  pw.Text(scope, style: s.small),
                ],
              ),
            ),
          ],
        ),
      );

  pw.Widget _subheading(String text, _Styles s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
    child: pw.Text(text, style: s.subheading),
  );

  pw.Widget _emptyMessage(String text, _Styles s) => pw.Container(
    width: double.infinity,
    padding: const pw.EdgeInsets.all(10),
    decoration: const pw.BoxDecoration(
      color: PdfBrand.surface,
      borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
    ),
    child: pw.Text(text, style: s.muted),
  );

  pw.Widget _table(
    List<String> headers,
    List<List<String>> rows,
    _Styles s, {
    Map<int, pw.TableColumnWidth>? columnWidths,
  }) => pw.TableHelper.fromTextArray(
    headers: headers,
    data: rows,
    columnWidths: columnWidths,
    headerStyle: s.tableHeader,
    cellStyle: s.cell,
    headerDecoration: const pw.BoxDecoration(color: PdfBrand.tint),
    headerAlignment: pw.Alignment.centerLeft,
    cellAlignment: pw.Alignment.centerLeft,
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: PdfBrand.border, width: 0.5),
      bottom: pw.BorderSide(color: PdfBrand.border, width: 0.5),
    ),
  );

  List<pw.Widget> _section(
    SecaoRelatorio secao,
    HealthReportData data,
    _Styles s,
  ) {
    switch (secao) {
      case SecaoRelatorio.indicadores:
        final records = data.indicadores!;
        return [
          _sectionHeader(
            secao,
            HealthReportContent.indicadoresScope(data.period),
            s,
          ),
          if (records.isEmpty)
            _emptyMessage('Nenhuma medição registrada no período.', s)
          else ...[
            _subheading('Resumo', s),
            _table(
              HealthReportContent.indicatorSummaryHeaders,
              HealthReportContent.indicatorSummaryRows(records),
              s,
              columnWidths: const {
                0: pw.FlexColumnWidth(1.5),
                1: pw.FlexColumnWidth(1.4),
                2: pw.FlexColumnWidth(1.5),
                3: pw.FlexColumnWidth(1.3),
                4: pw.FlexColumnWidth(1.3),
                5: pw.FlexColumnWidth(1.3),
                6: pw.FlexColumnWidth(0.9),
              },
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Na pressão arterial, mínima, máxima e média são calculadas '
              'separadamente para a sistólica e a diastólica.',
              style: s.note,
            ),
            _subheading('Medições', s),
            _table(
              HealthReportContent.indicatorDetailHeaders,
              HealthReportContent.indicatorDetailRows(records),
              s,
            ),
          ],
        ];
      case SecaoRelatorio.consultas:
        final section = data.consultas!;
        const widths = {
          0: pw.FlexColumnWidth(1.1),
          1: pw.FlexColumnWidth(0.8),
          2: pw.FlexColumnWidth(1.5),
          3: pw.FlexColumnWidth(1.3),
          4: pw.FlexColumnWidth(1.5),
          5: pw.FlexColumnWidth(1.8),
        };
        List<pw.Widget> group(String title, List<Consulta> items) => [
          _subheading(title, s),
          if (items.isEmpty)
            _emptyMessage('Nenhuma consulta.', s)
          else
            _table(
              HealthReportContent.consultaHeaders,
              HealthReportContent.consultaRows(items),
              s,
              columnWidths: widths,
            ),
        ];
        return [
          _sectionHeader(secao, HealthReportContent.consultasScope, s),
          if (section.agendadas.isEmpty && section.realizadas.isEmpty)
            _emptyMessage('Nenhuma consulta no período.', s)
          else ...[
            ...group('Agendadas', section.agendadas),
            ...group('Realizadas', section.realizadas),
          ],
        ];
      case SecaoRelatorio.medicacoes:
        final section = data.medicacoes!;
        return [
          _sectionHeader(
            secao,
            HealthReportContent.medicacoesScope(section),
            s,
          ),
          if (section.medicacoes.isEmpty)
            _emptyMessage('Nenhum medicamento cadastrado.', s)
          else
            _table(
              HealthReportContent.medicacaoHeaders(section),
              HealthReportContent.medicacaoRows(section),
              s,
            ),
        ];
      case SecaoRelatorio.alimentacao:
        final section = data.alimentacao!;
        final refeicoes = section.value;
        return [
          _sectionHeader(secao, HealthReportContent.todayOnlyScope(section), s),
          if (refeicoes == null)
            _emptyMessage(
              HealthReportContent.todayOnlyOutOfPeriod(section.date),
              s,
            )
          else if (refeicoes.isEmpty)
            _emptyMessage('Nenhuma refeição registrada.', s)
          else
            _table(
              HealthReportContent.refeicaoHeaders,
              HealthReportContent.refeicaoRows(refeicoes),
              s,
              columnWidths: const {
                0: pw.FlexColumnWidth(1.4),
                1: pw.FlexColumnWidth(0.8),
                2: pw.FlexColumnWidth(2.6),
                3: pw.FlexColumnWidth(1),
              },
            ),
        ];
      case SecaoRelatorio.hidratacao:
        final section = data.hidratacao!;
        final hidratacao = section.value;
        return [
          _sectionHeader(secao, HealthReportContent.todayOnlyScope(section), s),
          if (hidratacao == null)
            _emptyMessage(
              HealthReportContent.todayOnlyOutOfPeriod(section.date),
              s,
            )
          else ...[
            pw.Text(HealthReportContent.hydration(hidratacao), style: s.body),
            pw.SizedBox(height: 4),
            _progressBar(hidratacao.progress),
          ],
        ];
    }
  }

  pw.Widget _progressBar(double progress) => pw.ClipRRect(
    horizontalRadius: 3,
    verticalRadius: 3,
    child: pw.Container(
      height: 6,
      color: PdfBrand.primaryTrack,
      alignment: pw.Alignment.centerLeft,
      child: pw.LayoutBuilder(
        builder: (context, constraints) => pw.Container(
          width: (constraints?.maxWidth ?? 0) * progress.clamp(0, 1),
          height: 6,
          color: PdfBrand.primary,
        ),
      ),
    ),
  );
}

class _Styles {
  _Styles(PdfFonts fonts)
    : title = pw.TextStyle(
        font: fonts.bold,
        fontSize: 20,
        color: PdfBrand.foreground,
      ),
      brand = pw.TextStyle(
        font: fonts.bold,
        fontSize: 13,
        color: PdfBrand.primary,
      ),
      heading = pw.TextStyle(
        font: fonts.semiBold,
        fontSize: 13,
        color: PdfBrand.foreground,
      ),
      subheading = pw.TextStyle(
        font: fonts.semiBold,
        fontSize: 10,
        color: PdfBrand.foreground,
      ),
      label = pw.TextStyle(
        font: fonts.semiBold,
        fontSize: 9.5,
        color: PdfBrand.muted,
      ),
      body = pw.TextStyle(
        font: fonts.regular,
        fontSize: 9.5,
        color: PdfBrand.foreground,
      ),
      tableHeader = pw.TextStyle(
        font: fonts.semiBold,
        fontSize: 8.5,
        color: PdfBrand.foreground,
      ),
      cell = pw.TextStyle(
        font: fonts.regular,
        fontSize: 8.5,
        color: PdfBrand.foreground,
      ),
      muted = pw.TextStyle(
        font: fonts.regular,
        fontSize: 9,
        color: PdfBrand.muted,
      ),
      small = pw.TextStyle(
        font: fonts.regular,
        fontSize: 8,
        color: PdfBrand.muted,
      ),
      note = pw.TextStyle(
        font: fonts.regular,
        fontSize: 8,
        color: PdfBrand.muted,
      );

  final pw.TextStyle title;
  final pw.TextStyle brand;
  final pw.TextStyle heading;
  final pw.TextStyle subheading;
  final pw.TextStyle label;
  final pw.TextStyle body;
  final pw.TextStyle tableHeader;
  final pw.TextStyle cell;
  final pw.TextStyle muted;
  final pw.TextStyle small;
  final pw.TextStyle note;
}
