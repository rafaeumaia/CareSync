import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/relatorios/domain/health_report.dart';
import 'package:caresync/features/relatorios/domain/relatorio.dart';
import 'package:caresync/features/relatorios/state/relatorios_providers.dart';

import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_reports_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

final _request = HealthReportRequest(
  period: ReportPeriod(
    start: DateTime(2026, 10, 1),
    end: DateTime(2026, 10, 22),
  ),
  secoes: SecaoRelatorio.values.toSet(),
);

Future<(ProviderContainer, FakeReportsRepository)> _setup({
  FakeReportsRepository? reports,
  FakePacienteRepository? pacientes,
}) async {
  final repo = reports ?? FakeReportsRepository.demo();
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(DateTime(2026, 10, 22)),
      ...signedInWith(reports: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  // Como a tela aberta: o histórico fica vivo.
  c.listen(relatoriosProvider, (_, _) {});
  return (c, repo);
}

AsyncValue<List<RelatorioGerado>?> _state(ProviderContainer c) =>
    c.read(relatoriosProvider);

List<int> _ids(ProviderContainer c) => [
  for (final r in _state(c).requireValue!) r.id,
];

RelatoriosNotifier _notifier(ProviderContainer c) =>
    c.read(relatoriosProvider.notifier);

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

void main() {
  test('19 21 carregando e depois o histórico real', () async {
    final (c, repo) = await _setup();
    expect(_state(c), isA<AsyncLoading>());
    await pumpEventQueue();
    expect(_ids(c), [1]);
    expect(repo.calls, ['list $_maria']);
  });

  test('20 vazio (pessoa sem relatórios)', () async {
    final (c, _) = await _setup();
    _select(c, _jose);
    await pumpEventQueue();
    expect(_state(c).requireValue, isEmpty);
  });

  test('22 erro e "Tentar novamente"', () async {
    var falha = true;
    final repo = FakeReportsRepository.demo()
      ..onList = (_) async {
        if (falha) throw const ServerException();
      };
    final (c, _) = await _setup(reports: repo);
    await pumpEventQueue();
    expect(_state(c).error, isA<ServerException>());
    falha = false;
    _notifier(c).reload();
    await pumpEventQueue();
    expect(_ids(c), [1]);
  });

  test('23 sem pessoa ativa: null e nenhum pedido', () async {
    final (c, repo) = await _setup(
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    await pumpEventQueue();
    expect(_state(c).requireValue, isNull);
    expect(repo.calls, isEmpty);
  });

  test(
    '24 25 troca Maria → José: resposta atrasada da Maria ignorada',
    () async {
      final gate = Completer<void>();
      final repo = FakeReportsRepository.demo()
        ..onList = (pid) async {
          if (pid == _maria) await gate.future;
        };
      final (c, _) = await _setup(reports: repo);
      _select(c, _jose);
      await pumpEventQueue();
      expect(_state(c).requireValue, isEmpty);
      gate.complete();
      await pumpEventQueue();
      expect(_state(c).requireValue, isEmpty);
    },
  );

  test('26 gerar: POST e o relatório no topo do histórico', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final r = await _notifier(c).gerar(_maria, _request);
    expect(
      repo.calls.last,
      'create $_maria 2026-10-01 2026-10-22 '
      'indicadores,consultas,medicamentos,alimentacao,hidratacao',
    );
    expect(_ids(c), [r.id, 1]);
    expect(r.secoes, SecaoRelatorio.values.toSet());
  });

  test('28 falha ao gerar: lista intacta e erro repassado', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    repo.onCreate = (_) async => throw const NetworkException();
    await expectLater(
      _notifier(c).gerar(_maria, _request),
      throwsA(isA<NetworkException>()),
    );
    expect(_ids(c), [1]);
  });

  test('32 troca de pessoa durante a geração: fica só na Maria', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final gate = Completer<void>();
    repo.onCreate = (_) => gate.future;
    final pending = _notifier(c).gerar(_maria, _request);
    await pumpEventQueue();
    _select(c, _jose);
    await pumpEventQueue();
    gate.complete();
    final r = await pending;
    await pumpEventQueue();

    expect(_state(c).requireValue, isEmpty);
    expect(repo.of(_maria).map((x) => x.relatorio.id), contains(r.id));
    expect(repo.of(_jose), isEmpty);
    _select(c, _maria);
    await pumpEventQueue();
    expect(_ids(c), [r.id, 1]);
  });

  test('30 download: o PDF guardado, com nome seguro', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final r = _state(c).requireValue!.single;
    final pdf = await _notifier(c).baixar(_maria, r);
    expect(pdf.bytes, repo.of(_maria).single.bytes);
    expect(pdf.fileName, 'caresync_relatorio_1.pdf');
    expect(repo.calls.last, 'download $_maria 1');
  });

  test('31 download falha (rede): lista intacta', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    repo.onDownload = (_) async => throw const NetworkException();
    await expectLater(
      _notifier(c).baixar(_maria, _state(c).requireValue!.single),
      throwsA(isA<NetworkException>()),
    );
    expect(_ids(c), [1]);
  });

  test('29 404 no download: sai do histórico', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final r = _state(c).requireValue!.single;
    repo.of(_maria).clear();
    await expectLater(
      _notifier(c).baixar(_maria, r),
      throwsA(isA<NotFoundException>()),
    );
    expect(_state(c).requireValue, isEmpty);
  });

  test('33 troca de pessoa durante o download: José intacto', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    final r = _state(c).requireValue!.single;
    final gate = Completer<void>();
    repo.onDownload = (_) async {
      await gate.future;
      throw const NotFoundException();
    };
    final pending = _notifier(c).baixar(_maria, r);
    _select(c, _jose);
    await pumpEventQueue();
    gate.complete();
    await expectLater(pending, throwsA(isA<NotFoundException>()));
    await pumpEventQueue();
    expect(_state(c).requireValue, isEmpty);
    expect(repo.calls.where((x) => x.startsWith('list')), [
      'list $_maria',
      'list $_jose',
    ]);
  });

  test('Snapshot: dados mudam, o relatório antigo continua igual', () async {
    final (c, repo) = await _setup();
    await pumpEventQueue();
    repo.dadosAtuais[_maria] = 'pressão 120/80';
    final a = await _notifier(c).gerar(_maria, _request);
    final antes = (await _notifier(c).baixar(_maria, a)).bytes;
    // Os dados da pessoa mudam depois.
    repo.dadosAtuais[_maria] = 'pressão 160/100';
    final depois = (await _notifier(c).baixar(_maria, a)).bytes;
    expect(depois, antes);
    // Um relatório novo mostra os dados novos.
    final b = await _notifier(c).gerar(_maria, _request);
    expect((await _notifier(c).baixar(_maria, b)).bytes, isNot(antes));
  });
}
