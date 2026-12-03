import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

/// Terça-feira.
final _today = DateTime(2026, 10, 20);

typedef _Setup = ({
  ProviderContainer c,
  FakeMedicacaoRepository repo,
  FakeNotificationGateway gateway,
});

Future<_Setup> _setup({
  FakeMedicacaoRepository? medicacoes,
  FakePacienteRepository? pacientes,
}) async {
  final repo = medicacoes ?? FakeMedicacaoRepository.demo(today: () => _today);
  final gateway = FakeNotificationGateway();
  final c = ProviderContainer(
    overrides: [
      currentDateProvider.overrideWithValue(_today),
      localNotificationGatewayProvider.overrideWithValue(gateway),
      ...signedInWith(medicacoes: repo, pacientes: pacientes),
    ],
  );
  addTearDown(c.dispose);
  await c.read(pacientesProvider.future);
  return (c: c, repo: repo, gateway: gateway);
}

/// Mantém a lista viva (como a tela) e devolve o valor carregado.
Future<MedicacoesView> _watch(ProviderContainer c) async {
  c.listen(medicacoesProvider, (_, _) {});
  await pumpEventQueue();
  return c.read(medicacoesProvider).requireValue;
}

MedicacoesView _view(ProviderContainer c) =>
    c.read(medicacoesProvider).requireValue;

MedicacoesNotifier _notifier(ProviderContainer c) =>
    c.read(medicacoesProvider.notifier);

List<String> _names(MedicacoesView v) => [for (final m in v.medicacoes) m.name];

Medicacao _med(MedicacoesView v, int id) =>
    v.medicacoes.firstWhere((m) => m.id == id);

DoseMedicacao _dose(MedicacoesView v, int id, String key) =>
    v.dosesOf(id)!.firstWhere((d) => d.key == key);

List<bool> _taken(MedicacoesView v, int id) => [
  for (final d in v.dosesOf(id)!) d.taken,
];

void _select(ProviderContainer c, String id) =>
    c.read(pacienteAtivoIdProvider.notifier).select(id);

const _vitaminaSemanal = Medicacao(
  id: 50,
  name: 'Vitamina D',
  dosage: '50.000 UI',
  frequency: FrequenciaMedicacao.semanalmente,
  schedules: [
    HorarioMedicacao(id: 501, weekday: 2, time: '09:00'), // terça (hoje)
    HorarioMedicacao(id: 502, weekday: 5, time: '09:00'), // sexta
  ],
);

const _alendronato = Medicacao(
  id: 51,
  name: 'Alendronato',
  dosage: '70mg',
  frequency: FrequenciaMedicacao.semanalmente,
  schedules: [HorarioMedicacao(id: 511, weekday: 1, time: '07:00')],
);

const _tresVezes = Medicacao(
  id: 52,
  name: 'Amoxicilina',
  dosage: '500mg',
  frequency: FrequenciaMedicacao.tresVezesAoDia,
  schedules: [
    HorarioMedicacao(id: 521, time: '08:00'),
    HorarioMedicacao(id: 522, time: '16:00'),
    HorarioMedicacao(id: 523, time: '23:59'),
  ],
);

void main() {
  group('Doses de hoje', () {
    test('22-23 dose pendente e dose tomada', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      expect(_taken(v, 1), [true]); // Losartana (demo)
      expect(_dose(v, 1, '08:00').intake, isNotNull);
      expect(_taken(v, 3), [false]); // Sinvastatina
      expect(_dose(v, 3, '21:00').intake, isNull);
    });

    test('24 duas doses independentes', () async {
      final s = await _setup();
      var v = await _watch(s.c);
      expect(v.dosesOf(2)!.map((d) => d.time), ['08:00', '20:00']);

      await _notifier(s.c).markTaken(_med(v, 2), _dose(v, 2, '20:00'));
      v = _view(s.c);
      expect(_taken(v, 2), [false, true]);
      await pumpEventQueue();
      expect(_taken(_view(s.c), 2), [false, true]); // confirmado pela API
    });

    test('25 três doses independentes', () async {
      final repo = FakeMedicacaoRepository(
        today: () => _today,
        medicacoes: const {
          _maria: [_tresVezes],
        },
      );
      final s = await _setup(medicacoes: repo);
      var v = await _watch(s.c);
      expect(_taken(v, 52), [false, false, false]);
      await _notifier(s.c).markTaken(_tresVezes, _dose(v, 52, '16:00'));
      await pumpEventQueue();
      v = _view(s.c);
      expect(_taken(v, 52), [false, true, false]);
      await _notifier(s.c).markTaken(_tresVezes, _dose(v, 52, '08:00'));
      await pumpEventQueue();
      expect(_taken(_view(s.c), 52), [true, true, false]);
      expect(repo.calls.where((c) => c.startsWith('intake')), [
        'intake $_maria 52 522',
        'intake $_maria 52 521',
      ]);
    });

    test('26 semanal: dose só no dia da semana certo', () async {
      final repo = FakeMedicacaoRepository(
        today: () => _today, // terça
        medicacoes: const {
          _maria: [_vitaminaSemanal, _alendronato],
        },
      );
      final s = await _setup(medicacoes: repo);
      final v = await _watch(s.c);
      // Terça: só o horário de terça vira dose.
      expect(v.dosesOf(50)!.map((d) => d.scheduleId), [501]);
      // Só às segundas: nenhuma dose hoje, nada para marcar.
      expect(v.dosesOf(51), isEmpty);
    });

    test('27 quando necessário sem horário: uma dose sem horário', () async {
      final s = await _setup();
      _select(s.c, _jose);
      var v = await _watch(s.c);
      final dose = v.dosesOf(102)!.single;
      expect(dose.time, isNull);
      expect(dose.scheduleId, isNull);

      await _notifier(s.c).markTaken(_med(v, 102), dose);
      await pumpEventQueue();
      v = _view(s.c);
      expect(v.dosesOf(102)!.single.taken, isTrue);
      expect(s.repo.calls, contains('intake $_jose 102 null'));
    });

    test('28 a tomada fica associada à dose certa (horário)', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      await _notifier(s.c).markTaken(_med(v, 2), _dose(v, 2, '08:00'));
      final intake = s.repo
          .intakesOf(_maria)
          .firstWhere((t) => t.medicationId == 2);
      expect(intake.scheduleId, 21);
      expect(intake.scheduledTime, '08:00');
      await pumpEventQueue();
      expect(_dose(_view(s.c), 2, '08:00').intake!.id, intake.id);
      expect(_dose(_view(s.c), 2, '20:00').intake, isNull);
    });

    test('29 trocar de pessoa não mistura as doses de hoje', () async {
      final s = await _setup();
      final maria = await _watch(s.c);
      expect(maria.doses.keys, unorderedEquals([1, 2, 3]));
      _select(s.c, _jose);
      await pumpEventQueue();
      final jose = _view(s.c);
      expect(jose.doses.keys, unorderedEquals([101, 102]));
      expect(_taken(jose, 101), [false]);
    });
  });

  group('Estado', () {
    test('30 carregamento inicial: loading, depois lista e doses', () async {
      final gate = Completer<void>();
      final repo = FakeMedicacaoRepository.demo(today: () => _today)
        ..onToday = (_) => gate.future;
      final s = await _setup(medicacoes: repo);
      s.c.listen(medicacoesProvider, (_, _) {});
      await pumpEventQueue();
      expect(s.c.read(medicacoesProvider).isLoading, isTrue);
      gate.complete();
      await pumpEventQueue();
      final v = _view(s.c);
      expect(_names(v), ['Losartana', 'Metformina', 'Sinvastatina']);
      expect(v.date, _today);
      expect(repo.calls, ['list $_maria', 'today $_maria']);
    });

    test('31 vazio', () async {
      final s = await _setup(
        medicacoes: FakeMedicacaoRepository(today: () => _today),
      );
      final v = await _watch(s.c);
      expect(v.medicacoes, isEmpty);
      expect(v.doses, isEmpty);
    });

    test('32 erro e nova tentativa', () async {
      var fail = true;
      final repo = FakeMedicacaoRepository.demo(today: () => _today)
        ..onToday = (_) async {
          if (fail) throw const NetworkException();
        };
      final s = await _setup(medicacoes: repo);
      s.c.listen(medicacoesProvider, (_, _) {});
      await pumpEventQueue();
      expect(s.c.read(medicacoesProvider).error, isA<NetworkException>());

      fail = false;
      _notifier(s.c).reload();
      await pumpEventQueue();
      expect(_names(_view(s.c)), hasLength(3));
    });

    test(
      '33 sem pessoa ativa: vazio, sem requisição; criar é bloqueado',
      () async {
        final s = await _setup(
          pacientes: FakePacienteRepository(pacientes: const []),
        );
        final v = await _watch(s.c);
        expect(v.medicacoes, isEmpty);
        expect(s.repo.calls, isEmpty);
        await expectLater(
          _notifier(s.c).add(
            const MedicacaoDraft(
              name: 'X',
              dosage: '1',
              frequency: FrequenciaMedicacao.quandoNecessario,
            ),
          ),
          throwsA(isA<SemPacienteAtivoException>()),
        );
        expect(s.repo.calls, isEmpty);
      },
    );

    test('34 trocar de pessoa busca a lista da nova pessoa', () async {
      final s = await _setup();
      expect(_names(await _watch(s.c)), hasLength(3));
      _select(s.c, _jose);
      await pumpEventQueue();
      expect(_names(_view(s.c)), ['Cálcio + Vitamina D', 'Paracetamol']);
      expect(s.repo.calls, containsAll(['list $_jose', 'today $_jose']));
    });

    test('35 resposta atrasada da pessoa anterior é ignorada', () async {
      final mariaGate = Completer<void>();
      final repo = FakeMedicacaoRepository.demo(today: () => _today)
        ..onList = (pid) async {
          if (pid == _maria) await mariaGate.future;
        };
      final s = await _setup(medicacoes: repo);
      s.c.listen(medicacoesProvider, (_, _) {});
      await pumpEventQueue();
      _select(s.c, _jose);
      await pumpEventQueue();
      expect(_names(_view(s.c)), ['Cálcio + Vitamina D', 'Paracetamol']);

      mariaGate.complete(); // Maria chega depois
      await pumpEventQueue();
      expect(_names(_view(s.c)), ['Cálcio + Vitamina D', 'Paracetamol']);
    });

    test(
      '35b marcação atrasada da pessoa anterior não altera a nova',
      () async {
        final s = await _setup();
        final v = await _watch(s.c);
        final gate = Completer<void>();
        s.repo.onWrite = () => gate.future;
        final pending = _notifier(s.c)
            .markTaken(_med(v, 3), _dose(v, 3, '21:00'));
        _select(s.c, _jose);
        await pumpEventQueue();
        gate.complete();
        await pending;
        await pumpEventQueue();
        final jose = _view(s.c);
        expect(jose.doses.keys, unorderedEquals([101, 102]));
        expect(_names(jose), isNot(contains('Sinvastatina')));
      },
    );

    test('36 criar entra na lista e é confirmado pela API', () async {
      final s = await _setup();
      await _watch(s.c);
      final created = await _notifier(s.c).add(
        const MedicacaoDraft(
          name: 'Aspirina',
          dosage: '100mg',
          frequency: FrequenciaMedicacao.duasVezesAoDia,
          schedules: [
            HorarioMedicacao(time: '09:00'),
            HorarioMedicacao(time: '21:00'),
          ],
        ),
      );
      expect(_names(_view(s.c)).last, 'Aspirina');
      await pumpEventQueue();
      final v = _view(s.c);
      expect(v.dosesOf(created.id)!.map((d) => d.time), ['09:00', '21:00']);
      // Lembretes sincronizados com os horários novos.
      for (final sch in created.schedules) {
        expect(s.gateway.scheduled.keys, contains(sch.id));
      }
    });

    test(
      '37 editar: nome/dosagem, horários removidos, frequência, novos',
      () async {
        final s = await _setup();
        var v = await _watch(s.c);
        final changed = await _notifier(s.c).edit(
          _med(v, 2),
          const MedicacaoDraft(
            name: 'Metformina XR',
            dosage: '850mg',
            frequency: FrequenciaMedicacao.tresVezesAoDia,
            schedules: [
              HorarioMedicacao(time: '08:00'),
              HorarioMedicacao(time: '13:00'),
              HorarioMedicacao(time: '19:00'),
            ],
          ),
        );
        expect(changed, isTrue);
        expect(
          s.repo.calls.where(
            (c) => !c.startsWith(RegExp('list|today|account')),
          ),
          [
            'update $_maria 2 name',
            'remove-schedule $_maria 2 22',
            'update $_maria 2 frequency',
            'add-schedule $_maria 2 13:00',
            'add-schedule $_maria 2 19:00',
          ],
        );
        v = _view(s.c);
        final m = _med(v, 2);
        expect(m.name, 'Metformina XR');
        expect(m.frequency, FrequenciaMedicacao.tresVezesAoDia);
        expect(m.schedules.map((x) => x.time), ['08:00', '13:00', '19:00']);
        // O horário mantido (08:00) conserva o id: o lembrete não muda.
        expect(m.schedules.first.id, 21);
        await pumpEventQueue();
        expect(s.gateway.scheduled.keys, isNot(contains(22)));
        expect(s.gateway.scheduled.keys, contains(21));
      },
    );

    test(
      '37b editar diário → semanal: remove os horários antes da frequência',
      () async {
        final s = await _setup();
        final v = await _watch(s.c);
        await _notifier(s.c).edit(
          _med(v, 3),
          const MedicacaoDraft(
            name: 'Sinvastatina',
            dosage: '20mg',
            frequency: FrequenciaMedicacao.semanalmente,
            schedules: [HorarioMedicacao(weekday: 6, time: '21:00')],
          ),
        );
        final m = _med(_view(s.c), 3);
        expect(m.frequency, FrequenciaMedicacao.semanalmente);
        expect(m.schedules.single.label, 'Sáb 21:00');
        // As tomadas registradas não são tocadas pela edição.
        expect(s.repo.calls.where((c) => c.startsWith('undo')), isEmpty);
      },
    );

    test('37c editar sem mudanças não envia nada', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      final m = _med(v, 2);
      final changed = await _notifier(s.c).edit(
        m,
        MedicacaoDraft(
          name: m.name,
          dosage: m.dosage,
          frequency: m.frequency,
          schedules: m.schedules,
        ),
      );
      expect(changed, isFalse);
      expect(s.repo.calls, ['list $_maria', 'today $_maria']);
    });

    test('37d edição que falha no meio: erro e lista igual à da API', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      var writes = 0;
      s.repo.onWrite = () async {
        if (++writes == 2) {
          throw const ValidationException(
            fieldErrors: {
              'time': ['Horário inválido.'],
            },
          );
        }
      };
      await expectLater(
        _notifier(s.c).edit(
          _med(v, 2),
          const MedicacaoDraft(
            name: 'Metformina',
            dosage: '500mg',
            frequency: FrequenciaMedicacao.duasVezesAoDia,
            schedules: [
              HorarioMedicacao(time: '08:00'),
              HorarioMedicacao(time: '22:00'),
            ],
          ),
        ),
        throwsA(isA<ValidationException>()),
      );
      // A dosagem foi salva; o horário não: a lista mostra o que está na API.
      final m = _med(_view(s.c), 2);
      expect(m.dosage, '500mg');
      expect(m.schedules.map((x) => x.time), ['08:00', '20:00']);
    });

    test('38 desativar sai da lista ativa e cancela os lembretes', () async {
      final s = await _setup();
      await s.c.read(medicacaoReminderSyncProvider).sync();
      expect(s.gateway.scheduled.keys, containsAll([21, 22]));
      final v = await _watch(s.c);

      await _notifier(s.c).deactivate(_med(v, 2));
      expect(_names(_view(s.c)), ['Losartana', 'Sinvastatina']);
      expect(s.repo.of(_maria).firstWhere((m) => m.id == 2).isActive, isFalse);
      await pumpEventQueue();
      expect(s.gateway.scheduled.keys, isNot(contains(21)));
      expect(s.gateway.scheduled.keys, isNot(contains(22)));
      expect(s.gateway.scheduled.keys, contains(11));
    });

    test('39 marcar atualiza só a dose certa', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      final changed = await _notifier(s.c)
          .markTaken(_med(v, 2), _dose(v, 2, '08:00'));
      expect(changed, isTrue);
      final after = _view(s.c);
      expect(_taken(after, 2), [true, false]);
      expect(_taken(after, 1), [true]);
      expect(_taken(after, 3), [false]);

      // Dose já tomada: nada é pedido.
      final again = await _notifier(s.c)
          .markTaken(_med(after, 2), _dose(after, 2, '08:00'));
      expect(again, isFalse);
      expect(s.repo.calls.where((c) => c.startsWith('intake')), hasLength(1));
    });

    test('40 desfazer atualiza só a dose certa', () async {
      final s = await _setup();
      var v = await _watch(s.c);
      await _notifier(s.c).markTaken(_med(v, 2), _dose(v, 2, '08:00'));
      await _notifier(s.c).markTaken(_med(v, 2), _dose(v, 2, '20:00'));
      await pumpEventQueue();
      v = _view(s.c);
      final intakeId = _dose(v, 2, '20:00').intake!.id;

      await _notifier(s.c).undoTaken(_med(v, 2), _dose(v, 2, '20:00'));
      expect(_taken(_view(s.c), 2), [true, false]);
      expect(s.repo.calls, contains('undo $_maria 2 $intakeId'));
      await pumpEventQueue();
      expect(_taken(_view(s.c), 2), [true, false]);
    });

    test('40b marcação simultânea da mesma dose: um só pedido', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      final gate = Completer<void>();
      s.repo.onWrite = () => gate.future;
      final first = _notifier(s.c).markTaken(_med(v, 3), _dose(v, 3, '21:00'));
      final second = await _notifier(s.c)
          .markTaken(_med(v, 3), _dose(v, 3, '21:00'));
      expect(second, isFalse);
      gate.complete();
      expect(await first, isTrue);
      expect(s.repo.calls.where((c) => c.startsWith('intake')), hasLength(1));
    });

    test('41 falha de mutation preserva o estado', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      s.repo.onWrite = () async => throw const NetworkException();

      await expectLater(
        _notifier(s.c).markTaken(_med(v, 3), _dose(v, 3, '21:00')),
        throwsA(isA<NetworkException>()),
      );
      await expectLater(
        _notifier(s.c).deactivate(_med(v, 2)),
        throwsA(isA<NetworkException>()),
      );
      await pumpEventQueue();
      final after = _view(s.c);
      expect(_names(after), _names(v));
      expect(_taken(after, 3), [false]);
      expect(_taken(after, 1), [true]);
    });

    test('42 404 força reconciliação com a API', () async {
      final s = await _setup();
      final v = await _watch(s.c);
      // Outra pessoa desfez a tomada da Losartana.
      s.repo.removeIntake(_dose(v, 1, '08:00').intake!.id);

      await expectLater(
        _notifier(s.c).undoTaken(_med(v, 1), _dose(v, 1, '08:00')),
        throwsA(isA<NotFoundException>()),
      );
      await pumpEventQueue();
      expect(_taken(_view(s.c), 1), [false]);

      // Medicamento removido por outra pessoa: some da lista.
      s.repo.onWrite = () async => throw const NotFoundException();
      await expectLater(
        _notifier(s.c).deactivate(_med(v, 3)),
        throwsA(isA<NotFoundException>()),
      );
      expect(_names(_view(s.c)), isNot(contains('Sinvastatina')));
    });

    test(
      '409 ao marcar (pessoa arquivada): mensagem do servidor e recarga',
      () async {
        final s = await _setup();
        final v = await _watch(s.c);
        s.repo.onWrite = () async => throw const ConflictException(
          'Pessoa cuidada arquivada não pode ser alterada.',
        );
        final calls = s.repo.calls.length;
        await expectLater(
          _notifier(s.c).markTaken(_med(v, 3), _dose(v, 3, '21:00')),
          throwsA(
            isA<ConflictException>().having(
              userMessageFor,
              'mensagem',
              'Pessoa cuidada arquivada não pode ser alterada.',
            ),
          ),
        );
        await pumpEventQueue();
        expect(s.repo.calls.skip(calls + 1), containsAll(['list $_maria']));
        expect(_taken(_view(s.c), 3), [false]);
      },
    );
  });

  group('Sincronização de lembretes', () {
    test('Sem sessão não chama a API', () async {
      final repo = FakeMedicacaoRepository.demo(today: () => _today);
      final c = ProviderContainer(
        overrides: [
          localNotificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
          ...demoPacientes(medicacoes: repo),
        ],
      );
      addTearDown(c.dispose);
      await c.read(medicacaoReminderSyncProvider).sync();
      expect(repo.calls, isEmpty);
    });

    test('Falha da API mantém os lembretes existentes', () async {
      final s = await _setup();
      await s.c.read(medicacaoReminderSyncProvider).sync();
      final before = Set.of(s.gateway.scheduled.keys);
      s.repo.onAccount = () async => throw const NetworkException();
      await s.c.read(medicacaoReminderSyncProvider).sync();
      expect(s.gateway.scheduled.keys.toSet(), before);
    });

    test('Ao entrar na conta, o app sincroniza automaticamente', () async {
      final s = await _setup();
      s.c.read(medicacaoReminderAutoSyncProvider);
      await pumpEventQueue();
      expect(s.repo.calls, contains('account'));
      expect(s.gateway.scheduled.keys, unorderedEquals([11, 21, 22, 31, 1011]));
    });
  });
}
