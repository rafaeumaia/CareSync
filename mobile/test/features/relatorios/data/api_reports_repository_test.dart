import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/relatorios/data/reports_repository.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';

import '../../../helpers/fake_http.dart';
import '../../../helpers/fake_reports_repository.dart';

const _id = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _base = 'care-recipients/$_id/reports/';

({ApiReportsRepository repository, FakeHttpAdapter http}) _setup(
  Future<ResponseBody> Function(RequestOptions) handler,
) {
  final http = FakeHttpAdapter(handler);
  final client = ApiClient(
    tokenStorage: InMemoryTokenStorage(
      const AuthTokens(access: 'access-1', refresh: 'refresh-1'),
    ),
    onSessionExpired: () {},
    baseUrl: 'https://api.test/api/v1/',
    adapter: http,
  );
  return (repository: ApiReportsRepository(client), http: http);
}

Map<String, dynamic> _body(RequestOptions r) =>
    (r.data is String ? jsonDecode(r.data as String) : r.data)
        as Map<String, dynamic>;

ResponseBody _pdf(Uint8List bytes) => ResponseBody.fromBytes(
  bytes,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/pdf'],
  },
);

RelatorioGerado _relatorio({
  int id = 7,
  int fileSize = 2048,
  String sha256 =
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
}) => RelatorioGerado.fromJson(
  reportJson(id: id, fileSize: fileSize, sha256: sha256),
);

/// Os metadados que o backend grava para [bytes].
RelatorioGerado _de(Uint8List bytes, {String? sha256}) =>
    _relatorio(fileSize: bytes.length, sha256: sha256 ?? sha256Of(bytes));

Matcher _falhaIntegridade(FalhaIntegridade falha) => throwsA(
  isA<RelatorioIntegridadeException>().having((e) => e.falha, 'falha', falha),
);

final _request = HealthReportRequest(
  period: ReportPeriod(
    start: DateTime(2026, 11, 1),
    end: DateTime(2026, 11, 30),
  ),
  secoes: {SecaoRelatorio.medicacoes, SecaoRelatorio.indicadores},
);

void main() {
  group('Listagem e parsing', () {
    test(
      '1 GET care-recipients/{uuid}/reports/ (lista, mais recente primeiro)',
      () async {
        final s = _setup(
          (_) async =>
              jsonResponse(200, [reportJson(id: 2), reportJson(id: 1)]),
        );
        final lista = await s.repository.list(_id);
        final request = s.http.requests.single;
        expect(request.method, 'GET');
        expect(request.path, _base);
        expect(lista.map((r) => r.id), [2, 1]);
      },
    );

    test('2-8 id, período, seções, autor, data, tamanho e sha256', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          reportJson(
            id: 9,
            periodStart: '2026-11-01',
            periodEnd: '2026-11-30',
            sections: ['medicamentos', 'indicadores'],
            generatedAt: '2026-12-01T10:15:00-03:00',
            fileSize: 3 * 1024 * 1024,
          ),
        ]),
      );
      final r = (await s.repository.list(_id)).single;
      expect(r.id, 9);
      expect(r.period.start, DateTime(2026, 11, 1));
      expect(r.period.end, DateTime(2026, 11, 30));
      // Ordem do documento, valores reais da API.
      expect(r.secoes.toList(), [
        SecaoRelatorio.indicadores,
        SecaoRelatorio.medicacoes,
      ]);
      expect(r.generatedBy!.id, 'usuario-1');
      expect(r.generatedBy!.fullName, 'Gustavo Werneck');
      expect(
        r.generatedAt.toUtc(),
        DateTime.parse('2026-12-01T10:15:00-03:00'),
      );
      expect(r.fileSize, 3 * 1024 * 1024);
      expect(formatFileSize(r.fileSize), '3.0 MB');
      expect(
        r.sha256,
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(r.title, 'Relatório de Saúde');
      expect(r.fileName, 'caresync_relatorio_9.pdf');
    });

    test('generated_by nulo (conta removida)', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [reportJson(generatedBy: null)]),
      );
      expect((await s.repository.list(_id)).single.generatedBy, isNull);
    });

    test('lista vazia', () async {
      final s = _setup((_) async => jsonResponse(200, <Object>[]));
      expect(await s.repository.list(_id), isEmpty);
    });

    group('18 contrato inválido', () {
      for (final (nome, json) in [
        ('seção desconhecida', reportJson(sections: ['exames'])),
        ('sem seções', reportJson(sections: [])),
        ('sha256 inválido', reportJson(sha256: 'abc')),
        (
          'período invertido',
          reportJson(periodStart: '2026-11-30', periodEnd: '2026-11-01'),
        ),
        ('sem file_size', {...reportJson()}..remove('file_size')),
      ]) {
        test(nome, () {
          final s = _setup((_) async => jsonResponse(200, [json]));
          expect(
            s.repository.list(_id),
            throwsA(anyOf(isA<FormatException>(), isA<TypeError>())),
          );
        });
      }
    });
  });

  test('9 POST: só from, to e sections (valores da API)', () async {
    final s = _setup((_) async => jsonResponse(201, reportJson(id: 12)));
    final r = await s.repository.create(_id, _request);
    final request = s.http.requests.single;
    expect(request.method, 'POST');
    expect(request.path, _base);
    expect(_body(request), {
      'from': '2026-11-01',
      'to': '2026-11-30',
      'sections': ['indicadores', 'medicamentos'],
    });
    expect(r.id, 12);
  });

  test('10 detalhe: GET reports/{id}/', () async {
    final s = _setup((_) async => jsonResponse(200, reportJson(id: 7)));
    final r = await s.repository.detail(_id, 7);
    expect(s.http.requests.single.path, '${_base}7/');
    expect(r.id, 7);
  });

  test('exclusão: DELETE reports/{id}/ (204)', () async {
    final s = _setup((_) async => ResponseBody.fromString('', 204));
    await s.repository.delete(_id, 7);
    final request = s.http.requests.single;
    expect(request.method, 'DELETE');
    expect(request.path, '${_base}7/');
  });

  for (final (status, matcher) in [
    (403, isA<ForbiddenException>()),
    (404, isA<NotFoundException>()),
    (409, isA<ConflictException>()),
  ]) {
    test('exclusão: $status', () async {
      final s = _setup((_) async => jsonResponse(status, {'detail': 'x'}));
      await expectLater(s.repository.delete(_id, 7), throwsA(matcher));
    });
  }

  test('can_delete da API', () {
    expect(_relatorio().canDelete, isTrue);
    expect(
      RelatorioGerado.fromJson(reportJson(canDelete: false)).canDelete,
      isFalse,
    );
  });

  group('Download', () {
    final bytes = fakePdfBytes('setembro');

    test('11 12 bytes pelo endpoint autenticado; nome local seguro', () async {
      final s = _setup((_) async => _pdf(bytes));
      final pdf = await s.repository.download(_id, _de(bytes));
      final request = s.http.requests.single;
      expect(request.method, 'GET');
      // Rota da API (nunca o download_url absoluto nem um caminho de
      // arquivo público).
      expect(request.path, '${_base}7/download/');
      expect(request.headers['Authorization'], 'Bearer access-1');
      expect(request.headers['Accept'], contains('application/pdf'));
      expect(pdf.bytes, bytes);
      expect(pdf.fileName, 'caresync_relatorio_7.pdf');
    });

    test('SHA-256 correto: arquivo entregue', () async {
      final s = _setup((_) async => _pdf(bytes));
      final pdf = await s.repository.download(_id, _de(bytes));
      expect(pdf.bytes, bytes);
    });

    test('SHA-256 em maiúsculas na API continua válido', () async {
      final s = _setup((_) async => _pdf(bytes));
      final r = _de(bytes, sha256: sha256Of(bytes).toUpperCase());
      expect((await s.repository.download(_id, r)).bytes, bytes);
    });

    test('tamanho correto + SHA-256 incorreto: recusado', () {
      final s = _setup((_) async => _pdf(bytes));
      expect(
        s.repository.download(_id, _de(bytes, sha256: 'b' * 64)),
        _falhaIntegridade(FalhaIntegridade.sha256),
      );
    });

    test('mesmo tamanho, conteúdo trocado: recusado pelo SHA-256', () {
      final adulterado = Uint8List.fromList(bytes)..[bytes.length - 2] ^= 1;
      final s = _setup((_) async => _pdf(adulterado));
      expect(
        s.repository.download(_id, _de(bytes)),
        _falhaIntegridade(FalhaIntegridade.sha256),
      );
    });

    test('tamanho diferente de file_size: recusado antes do hash', () {
      final s = _setup((_) async => _pdf(bytes));
      expect(
        s.repository.download(
          _id,
          _relatorio(fileSize: bytes.length + 10, sha256: sha256Of(bytes)),
        ),
        _falhaIntegridade(FalhaIntegridade.tamanho),
      );
    });

    test('mensagem humanizada, sem hashes nem conteúdo', () {
      const e = RelatorioIntegridadeException(FalhaIntegridade.sha256);
      expect(
        e.toString(),
        'O arquivo do relatório não passou na verificação de integridade. '
        'Tente baixar novamente.',
      );
      expect(e.toString(), isNot(contains(sha256Of(bytes))));
      expect(e.toString(), isNot(contains('b' * 64)));
      expect(e.toString(), isNot(contains('%PDF')));
    });

    test(
      'snapshot: baixar duas vezes devolve o mesmo arquivo guardado',
      () async {
        final s = _setup((_) async => _pdf(bytes));
        final r = _de(bytes);
        final a = await s.repository.download(_id, r);
        final b = await s.repository.download(_id, r);
        expect(a.bytes, b.bytes);
        // Só a rota de download foi usada: nada de outras áreas.
        expect(
          s.http.requests.map((x) => x.path),
          everyElement('${_base}7/download/'),
        );
      },
    );
  });

  group('Erros', () {
    test('13 400: erros por campo', () {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'to': ['O período pode ter no máximo 366 dias.'],
        }),
      );
      expect(
        s.repository.create(_id, _request),
        throwsA(
          isA<ValidationException>().having((e) => e.fieldErrors['to'], 'to', [
            'O período pode ter no máximo 366 dias.',
          ]),
        ),
      );
    });

    for (final (status, matcher) in [
      (404, isA<NotFoundException>()),
      (409, isA<ConflictException>()),
      (500, isA<ServerException>()),
    ]) {
      test('14 15 $status na lista, no detalhe e no download', () async {
        final s = _setup((_) async => jsonResponse(status, {'detail': 'x'}));
        await expectLater(s.repository.list(_id), throwsA(matcher));
        await expectLater(s.repository.detail(_id, 7), throwsA(matcher));
        await expectLater(
          s.repository.download(_id, _relatorio()),
          throwsA(matcher),
        );
      });
    }

    test('16 timeout', () {
      final s = _setup(
        (r) => throw DioException(
          requestOptions: r,
          type: DioExceptionType.receiveTimeout,
        ),
      );
      expect(
        s.repository.create(_id, _request),
        throwsA(isA<TimeoutApiException>()),
      );
    });

    test('17 sem conexão', () {
      final s = _setup(offline);
      expect(
        s.repository.download(_id, _relatorio()),
        throwsA(isA<NetworkException>()),
      );
    });
  });

  group('Período', () {
    test('dias inclusivos e limite de 366', () {
      ReportPeriod p(DateTime a, DateTime b) => ReportPeriod(start: a, end: b);
      expect(p(DateTime(2026, 1, 1), DateTime(2026, 1, 1)).days, 1);
      expect(p(DateTime(2025, 1, 1), DateTime(2025, 12, 31)).days, 365);
      expect(p(DateTime(2024, 1, 1), DateTime(2024, 12, 31)).isValid, isTrue);
      expect(p(DateTime(2024, 1, 1), DateTime(2025, 1, 1)).isValid, isFalse);
      expect(p(DateTime(2026, 2, 2), DateTime(2026, 2, 1)).isOrdered, isFalse);
      // Atravessa o horário de verão sem perder um dia.
      expect(p(DateTime(2026, 3, 1), DateTime(2026, 11, 30)).days, 275);
    });
  });
}
