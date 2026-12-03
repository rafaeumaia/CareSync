import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_badge.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/bottom_nav_shell.dart';
import 'package:caresync/core/widgets/lucide_icon.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/medicacoes/domain/medicacao.dart';
import 'package:caresync/features/medicacoes/presentation/medicacoes_screen.dart';
import 'package:caresync/features/medicacoes/presentation/widgets/medicacao_cards.dart';
import 'package:caresync/features/medicacoes/state/medicacoes_providers.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_medicacao_repository.dart';
import '../../../helpers/fake_notification_gateway.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

/// Terça-feira.
final _today = DateTime(2026, 10, 20);
const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

Widget _stub(String name) => Scaffold(body: Center(child: Text('$name stub')));

typedef _Harness = ({
  FakeMedicacaoRepository repo,
  FakeNotificationGateway gateway,
});

/// Abre a tela com os medicamentos de demonstração (ou [repo]).
Future<_Harness> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeData? theme,
  FakeMedicacaoRepository? repo,
  FakePacienteRepository? pacientes,
  bool settle = true,
}) async {
  final gateway = FakeNotificationGateway();
  final medicacoes = repo ?? FakeMedicacaoRepository.demo(today: () => _today);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(medicacoes: medicacoes, pacientes: pacientes),
        currentDateProvider.overrideWithValue(_today),
        localNotificationGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // Relógio de 24 horas, como nos aparelhos em português do Brasil.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
        routerConfig: GoRouter(
          initialLocation: RoutePaths.medicacoes,
          routes: [
            GoRoute(
              path: RoutePaths.medicacoes,
              builder: (context, state) => const MedicacoesScreen(),
            ),
            for (final (path, name) in [
              (RoutePaths.dashboard, 'Dashboard'),
              (RoutePaths.consultas, 'Consultas'),
              (RoutePaths.indicadores, 'Indicadores'),
              (RoutePaths.relatorios, 'Relatórios'),
            ])
              GoRoute(path: path, builder: (context, state) => _stub(name)),
          ],
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return (repo: medicacoes, gateway: gateway);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MedicacoesScreen)));

/// Deixa os toasts (4s) terminarem.
Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _tapAndWait(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

final _loading = find.byKey(const ValueKey('medicacoes-carregando'));
final _error = find.byKey(const ValueKey('medicacoes-erro'));
final _empty = find.text('Nenhuma medicação cadastrada');

Finder _mark(int id, String dose) =>
    find.byKey(ValueKey('marcar-tomado-$id-$dose'));
Finder _unmark(int id, String dose) =>
    find.byKey(ValueKey('desmarcar-tomado-$id-$dose'));
Finder _edit(int id) => find.byKey(ValueKey('editar-medicacao-$id'));
Finder _delete(int id) => find.byKey(ValueKey('excluir-medicacao-$id'));

Finder _inCard(int id, Finder finder) => find.descendant(
  of: find.byKey(ValueKey('medicacao-$id')),
  matching: finder,
);

Color _pillColor(WidgetTester tester, int id) => tester
    .widget<LucideIcon>(_inCard(id, find.byType(LucideIcon)).first)
    .color!;

AppButton _submit(WidgetTester tester, String label) =>
    tester.widget<AppButton>(find.widgetWithText(AppButton, label));

/// Lido dentro dos testes: o tema usa `google_fonts`, que exige a binding.
CareSyncColors get _colors => AppTheme.light.extension<CareSyncColors>()!;

/// Escolhe [hour]:[minute] no campo de horário [slot] (modo digitação do
/// seletor).
Future<void> _pickTime(
  WidgetTester tester,
  int slot,
  String hour,
  String minute,
) async {
  final field = find.byKey(ValueKey('horario-medicacao-$slot'));
  await tester.ensureVisible(field);
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.byIcon(Icons.keyboard_outlined));
  await tester.pumpAndSettle();
  final inputs = find.descendant(
    of: find.byType(TimePickerDialog),
    matching: find.byType(TextField),
  );
  await tester.enterText(inputs.at(0), hour);
  await tester.enterText(inputs.at(1), minute);
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
}

/// Escolhe [label] na Frequência ([current]: o valor escolhido antes).
Future<void> _selectFrequency(
  WidgetTester tester,
  String label, {
  String current = 'Selecione a frequência',
}) async {
  await tester.tap(find.text(current).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> _openAdd(WidgetTester tester, String name, String dosage) async {
  await tester.tap(find.bySemanticsLabel('Adicionar medicação'));
  await tester.pumpAndSettle();
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), name);
  await tester.enterText(fields.at(1), dosage);
  await tester.pump();
}

void main() {
  testWidgets('43 carregando mostra o indicador; depois a lista', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = FakeMedicacaoRepository.demo(today: () => _today)
      ..onList = (_) => gate.future;
    await _pump(tester, repo: repo, settle: false);
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(find.byType(MedicacaoCard), findsNothing);
    // O card informativo aparece sempre.
    expect(find.byType(LembreteInfoCard), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_loading, findsNothing);
    expect(find.byType(MedicacaoCard), findsNWidgets(3));
  });

  testWidgets('44 erro mostra mensagem e "Tentar novamente" busca de novo', (
    tester,
  ) async {
    var fail = true;
    final repo = FakeMedicacaoRepository.demo(today: () => _today)
      ..onList = (_) async {
        if (fail) throw const NetworkException();
      };
    await _pump(tester, repo: repo);

    expect(_error, findsOneWidget);
    expect(find.textContaining('Não foi possível carregar'), findsOneWidget);
    expect(find.textContaining('{'), findsNothing); // nunca JSON cru
    expect(find.byType(MedicacaoCard), findsNothing);

    fail = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(_error, findsNothing);
    expect(find.byType(MedicacaoCard), findsNWidgets(3));
  });

  testWidgets('45 vazio', (tester) async {
    await _pump(tester, repo: FakeMedicacaoRepository(today: () => _today));
    expect(_empty, findsOneWidget);
    expect(find.byType(MedicacaoCard), findsNothing);
    expect(find.byType(LembreteInfoCard), findsOneWidget);
  });

  testWidgets('46-47 medicamentos reais, com uma linha por dose', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(h.repo.calls, containsAll(['list $_maria', 'today $_maria']));

    expect(find.text('Minhas Medicações'), findsOneWidget);
    expect(find.text('Gerencie os medicamentos diários'), findsOneWidget);
    for (final text in [
      'Losartana',
      '50mg',
      'Metformina',
      '850mg',
      '2x ao dia',
      'Sinvastatina',
      '20mg',
      '21:00',
      '20:00',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('08:00'), findsNWidgets(2)); // Losartana e Metformina
    expect(find.text('Diariamente'), findsNWidgets(2));

    // Losartana (uma dose, já tomada): como no protótipo.
    expect(_inCard(1, find.byType(AppBadge)), findsOneWidget);
    expect(_unmark(1, '08:00'), findsOneWidget);
    expect(_mark(1, '08:00'), findsNothing);
    expect(_pillColor(tester, 1), _colors.success);

    // Metformina (2x ao dia): um botão por dose, nenhuma tomada.
    expect(_mark(2, '08:00'), findsOneWidget);
    expect(_mark(2, '20:00'), findsOneWidget);
    expect(_inCard(2, find.byType(AppBadge)), findsNothing);
    expect(_pillColor(tester, 2), _colors.primary);

    for (final id in [1, 2, 3]) {
      expect(_edit(id), findsOneWidget);
      expect(_delete(id), findsOneWidget);
    }
    expect(find.text('Lembre-se'), findsOneWidget);
  });

  testWidgets('Ao abrir: pede permissão e agenda os lembretes da conta', (
    tester,
  ) async {
    final h = await _pump(tester);
    expect(h.gateway.permissionRequests, 1);
    expect(h.repo.calls, contains('account'));
    // Um por horário, de todas as pessoas (Paracetamol não tem lembrete).
    expect(h.gateway.scheduled.keys, unorderedEquals([11, 21, 22, 31, 1011]));
  });

  testWidgets('52-53 marcar e desfazer mudam só a dose tocada', (tester) async {
    final h = await _pump(tester);

    await _tapAndWait(tester, _mark(2, '08:00'));
    expect(h.repo.calls, contains('intake $_maria 2 21'));
    expect(
      find.text('Metformina (08:00) marcado como tomado!'),
      findsOneWidget,
    );
    expect(_unmark(2, '08:00'), findsOneWidget);
    // A dose das 20:00 continua pendente; o card ainda não está "tomado".
    expect(_mark(2, '20:00'), findsOneWidget);
    expect(_inCard(2, find.byType(AppBadge)), findsOneWidget); // só a dose
    expect(find.byKey(const ValueKey('tomado-medicacao-2')), findsNothing);
    expect(_pillColor(tester, 2), _colors.primary);
    await _waitToasts(tester);

    await _tapAndWait(tester, _mark(2, '20:00'));
    expect(find.byKey(const ValueKey('tomado-medicacao-2')), findsOneWidget);
    expect(_pillColor(tester, 2), _colors.success);
    await _waitToasts(tester);

    final intake = h.repo
        .intakesOf(_maria)
        .firstWhere((t) => t.scheduleId == 21);
    await _tapAndWait(tester, _unmark(2, '08:00'));
    expect(h.repo.calls, contains('undo $_maria 2 ${intake.id}'));
    expect(
      find.text('Metformina (08:00) desmarcado como tomado!'),
      findsOneWidget,
    );
    expect(_mark(2, '08:00'), findsOneWidget);
    expect(_unmark(2, '20:00'), findsOneWidget);
    // Losartana e Sinvastatina não mudaram.
    expect(_unmark(1, '08:00'), findsOneWidget);
    expect(_mark(3, '21:00'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Marcar duas vezes rápido faz um só pedido', (tester) async {
    final h = await _pump(tester);
    final gate = Completer<void>();
    h.repo.onWrite = () => gate.future;

    await tester.tap(_mark(3, '21:00'));
    await tester.pump();
    await tester.tap(_mark(3, '21:00'));
    await tester.pump();
    gate.complete();
    await tester.pumpAndSettle();
    expect(h.repo.calls.where((c) => c.startsWith('intake')), hasLength(1));
    await _waitToasts(tester);
  });

  testWidgets('Desfazer já desfeito por outro cuidador: aviso e atualiza', (
    tester,
  ) async {
    final h = await _pump(tester);
    // Outra pessoa desfez a tomada da Losartana.
    h.repo.removeIntake(h.repo.intakesOf(_maria).single.id);

    await _tapAndWait(tester, _unmark(1, '08:00'));
    await tester.pumpAndSettle();
    expect(find.text(doseJaDesmarcadaMessage), findsOneWidget);
    expect(_mark(1, '08:00'), findsOneWidget); // reconciliado
    await _waitToasts(tester);
  });

  testWidgets('48 criar: dados e horários vão para a API e entram na lista', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _openAdd(tester, 'Aspirina', '100mg');
    expect(_submit(tester, 'Adicionar Medicação').onPressed, isNull);

    await _selectFrequency(tester, '2x ao dia');
    expect(find.text('Horário 1'), findsOneWidget);
    expect(find.text('Horário 2'), findsOneWidget);
    await _pickTime(tester, 0, '09', '00');
    expect(_submit(tester, 'Adicionar Medicação').onPressed, isNull);
    // Mesmo horário duas vezes: avisa e não habilita.
    await _pickTime(tester, 1, '09', '00');
    expect(find.text('Este horário já foi informado.'), findsOneWidget);
    expect(_submit(tester, 'Adicionar Medicação').onPressed, isNull);
    await _pickTime(tester, 1, '21', '30');
    expect(_submit(tester, 'Adicionar Medicação').onPressed, isNotNull);

    await _tapAndWait(
      tester,
      find.widgetWithText(AppButton, 'Adicionar Medicação'),
    );
    await tester.pumpAndSettle();

    expect(h.repo.calls.where((c) => c.startsWith('create')), [
      'create $_maria',
    ]);
    final created = h.repo.of(_maria).last;
    expect(created.name, 'Aspirina');
    expect(created.frequency, FrequenciaMedicacao.duasVezesAoDia);
    expect(created.schedules.map((s) => s.time), ['09:00', '21:30']);

    expect(find.text('Nome do medicamento'), findsNothing);
    expect(find.text('Medicação adicionada com sucesso!'), findsOneWidget);
    expect(find.byType(MedicacaoCard), findsNWidgets(4));
    expect(_mark(created.id, '09:00'), findsOneWidget);
    expect(_mark(created.id, '21:30'), findsOneWidget);
    // Lembretes sincronizados com os novos horários.
    for (final s in created.schedules) {
      expect(h.gateway.scheduled.keys, contains(s.id));
    }
    await _waitToasts(tester);

    // O formulário volta vazio.
    await tester.tap(find.bySemanticsLabel('Adicionar medicação'));
    await tester.pumpAndSettle();
    expect(find.text('Selecione a frequência'), findsOneWidget);
  });

  testWidgets('49 envio duplo: um só cadastro, botão "Salvando..."', (
    tester,
  ) async {
    final h = await _pump(tester);
    final gate = Completer<void>();
    h.repo.onWrite = () => gate.future;
    await _openAdd(tester, 'Aspirina', '100mg');
    await _selectFrequency(tester, 'Quando necessário');
    expect(find.text('Horário (opcional)'), findsOneWidget);

    final submit = find.widgetWithText(AppButton, 'Adicionar Medicação');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();
    expect(find.text('Salvando...'), findsOneWidget);
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();
    expect(h.repo.calls.where((c) => c.startsWith('create')), hasLength(1));
    expect(h.repo.of(_maria).last.schedules, isEmpty);
    await _waitToasts(tester);
  });

  testWidgets('Erro ao criar: diálogo continua aberto com a mensagem', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.repo.onWrite = () async => throw const ValidationException(
      fieldErrors: {
        'name': ['Informe o nome.'],
      },
    );
    await _openAdd(tester, 'Aspirina', '100mg');
    await _selectFrequency(tester, 'Quando necessário');
    await _tapAndWait(
      tester,
      find.widgetWithText(AppButton, 'Adicionar Medicação'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nome do medicamento'), findsOneWidget);
    expect(find.text('Informe o nome.'), findsOneWidget);
    expect(find.byType(MedicacaoCard), findsNWidgets(3));
  });

  testWidgets('50 editar: preenche, troca um horário e salva pela API', (
    tester,
  ) async {
    final h = await _pump(tester);
    await tester.tap(_edit(2));
    await tester.pumpAndSettle();

    expect(find.text('Editar Medicação'), findsOneWidget);
    expect(find.text('Metformina'), findsWidgets);
    expect(find.text('2x ao dia'), findsWidgets);
    // Sem mudanças, "Salvar" não envia nada.
    await _tapAndWait(
      tester,
      find.widgetWithText(AppButton, 'Salvar Alterações'),
    );
    await tester.pumpAndSettle();
    expect(
      h.repo.calls.where((c) => !c.startsWith(RegExp('list|today|account'))),
      isEmpty,
    );
    expect(find.text('Editar Medicação'), findsNothing);
    expect(find.text('Medicação atualizada com sucesso!'), findsNothing);

    await tester.tap(_edit(2));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), '1000mg');
    await _pickTime(tester, 1, '22', '00');
    await _tapAndWait(
      tester,
      find.widgetWithText(AppButton, 'Salvar Alterações'),
    );
    await tester.pumpAndSettle();

    final writes = [
      for (final c in h.repo.calls)
        if (!c.startsWith(RegExp('list|today|account'))) c,
    ];
    expect(writes, [
      'update $_maria 2 dosage',
      'remove-schedule $_maria 2 22',
      'add-schedule $_maria 2 22:00',
    ]);
    expect(find.text('Medicação atualizada com sucesso!'), findsOneWidget);
    expect(find.text('1000mg'), findsOneWidget);
    expect(_mark(2, '22:00'), findsOneWidget);
    expect(_mark(2, '20:00'), findsNothing);
    // Lembrete das 20:00 trocado pelo das 22:00.
    expect(h.gateway.scheduled.keys, isNot(contains(22)));
    final newId = h.repo.of(_maria)[1].schedules.last.id;
    expect(h.gateway.scheduled.keys, contains(newId));
    await _waitToasts(tester);
  });

  testWidgets('51 semanal: dias da semana + horário; só no dia certo', (
    tester,
  ) async {
    final h = await _pump(tester);
    await _openAdd(tester, 'Vitamina B12', '1000mcg');
    await _selectFrequency(tester, 'Semanalmente');
    expect(find.text('Dias da semana'), findsOneWidget);
    await _pickTime(tester, 0, '09', '00');
    expect(_submit(tester, 'Adicionar Medicação').onPressed, isNull);

    // Terça (hoje) e quinta.
    for (final day in [2, 4]) {
      await tester.ensureVisible(find.byKey(ValueKey('dia-semana-$day')));
      await tester.tap(find.byKey(ValueKey('dia-semana-$day')));
    }
    await tester.pump();
    await _tapAndWait(
      tester,
      find.widgetWithText(AppButton, 'Adicionar Medicação'),
    );
    await tester.pumpAndSettle();

    final created = h.repo.of(_maria).last;
    expect(created.frequency, FrequenciaMedicacao.semanalmente);
    expect(created.schedules.map((s) => (s.weekday, s.time)), [
      (2, '09:00'),
      (4, '09:00'),
    ]);
    // Hoje (terça) há uma dose; a de quinta não aparece como dose.
    expect(_mark(created.id, '09:00'), findsOneWidget);
    // Lembretes semanais, um por dia.
    for (final s in created.schedules) {
      expect(h.gateway.scheduled[s.id]!.repeat, NotificationRepeat.weekly);
    }
    await _waitToasts(tester);
  });

  testWidgets('Semanal fora do dia: mostra dias e horário, sem botão', (
    tester,
  ) async {
    final repo = FakeMedicacaoRepository(
      today: () => _today,
      medicacoes: const {
        _maria: [
          Medicacao(
            id: 9,
            name: 'Alendronato',
            dosage: '70mg',
            frequency: FrequenciaMedicacao.semanalmente,
            schedules: [HorarioMedicacao(id: 91, weekday: 1, time: '07:00')],
          ),
        ],
      },
    );
    await _pump(tester, repo: repo);
    expect(find.text('Seg 07:00'), findsOneWidget);
    expect(find.text('Semanalmente'), findsOneWidget);
    expect(find.text('Marcar como tomado'), findsNothing);
  });

  testWidgets('54-55 excluir: confirmação; Cancelar não pede nada', (
    tester,
  ) async {
    final h = await _pump(tester);

    await tester.tap(_delete(2));
    await tester.pumpAndSettle();
    expect(find.text('Deseja excluir Metformina?'), findsOneWidget);
    expect(
      find.text(
        'A medicação será removida da lista e os lembretes dela serão '
        'cancelados.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(h.repo.calls.where((c) => c.startsWith('deactivate')), isEmpty);
    expect(find.byType(MedicacaoCard), findsNWidgets(3));

    await tester.tap(_delete(2));
    await tester.pumpAndSettle();
    await _tapAndWait(tester, find.widgetWithText(AppButton, 'Excluir'));
    await tester.pumpAndSettle();

    expect(h.repo.calls.where((c) => c.startsWith('deactivate')), [
      'deactivate $_maria 2',
    ]);
    // Desativado na API (histórico preservado), fora da lista ativa.
    expect(h.repo.of(_maria).firstWhere((m) => m.id == 2).isActive, isFalse);
    expect(find.text('Metformina'), findsNothing);
    expect(find.byType(MedicacaoCard), findsNWidgets(2));
    expect(find.text('Medicação excluída com sucesso!'), findsOneWidget);
    expect(h.gateway.scheduled.keys, isNot(contains(21)));
    expect(h.gateway.scheduled.keys, isNot(contains(22)));
    expect(h.gateway.cancelled, containsAll([21, 22]));
    await _waitToasts(tester);
  });

  testWidgets('Excluir com erro: o medicamento continua na lista', (
    tester,
  ) async {
    final h = await _pump(tester);
    h.repo.onWrite = () async => throw const ServerException();
    await tester.tap(_delete(3));
    await tester.pumpAndSettle();
    await _tapAndWait(tester, find.widgetWithText(AppButton, 'Excluir'));
    await tester.pumpAndSettle();
    expect(find.text('Sinvastatina'), findsOneWidget);
    expect(h.gateway.scheduled.keys, contains(31));
    await _waitToasts(tester);
  });

  testWidgets('56 trocar de pessoa mostra só os medicamentos dela', (
    tester,
  ) async {
    final h = await _pump(tester);
    _container(tester).read(pacienteAtivoIdProvider.notifier).select(_jose);
    await tester.pumpAndSettle();

    expect(h.repo.calls, containsAll(['list $_jose', 'today $_jose']));
    expect(find.text('Losartana'), findsNothing);
    expect(find.text('Cálcio + Vitamina D'), findsOneWidget);
    // "Quando necessário" sem horário: uma dose sem horário fixo.
    expect(find.text('Sem horário fixo'), findsOneWidget);
    expect(_mark(102, 'sem-horario'), findsOneWidget);

    await _tapAndWait(tester, _mark(102, 'sem-horario'));
    expect(h.repo.calls, contains('intake $_jose 102 null'));
    expect(_unmark(102, 'sem-horario'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('57 sem pessoa: vazio, nada pedido à API, FAB avisa', (
    tester,
  ) async {
    final h = await _pump(
      tester,
      pacientes: FakePacienteRepository(pacientes: const []),
    );
    expect(_empty, findsOneWidget);
    expect(
      h.repo.calls.where((c) => c.startsWith(RegExp('list|today'))),
      isEmpty,
    );

    await tester.tap(find.bySemanticsLabel('Adicionar medicação'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(SemPacienteAtivoException.message), findsOneWidget);
    expect(find.text('Nome do medicamento'), findsNothing);
    await _waitToasts(tester);
  });

  testWidgets('Voltar leva ao Início; BottomNav sem aba ativa leva às abas', (
    tester,
  ) async {
    await _pump(tester);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
      -1,
    );
    await tester.tap(find.text('Agenda'));
    await tester.pumpAndSettle();
    expect(find.text('Consultas stub'), findsOneWidget);

    await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard stub'), findsOneWidget);
  });

  testWidgets('58-59 tela pequena e tema escuro: sem overflow', (tester) async {
    await _pump(tester, size: const Size(320, 568), theme: AppTheme.dark);
    await tester.scrollUntilVisible(
      find.text('Lembre-se'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Lembre-se'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Adicionar medicação'));
    await tester.pumpAndSettle();
    await _selectFrequency(tester, 'Semanalmente');
    expect(find.text('Dias da semana'), findsOneWidget);
    await _selectFrequency(tester, '3x ao dia', current: 'Semanalmente');
    expect(find.text('Horário 3'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('App real: Dashboard → Medicações → voltar ao Dashboard', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(overrides: [...signedIn()], child: const CareSyncApp()),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CareSyncApp)),
    );
    container.read(appRouterProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);

    await tester.tap(find.text('Medicações'));
    await tester.pumpAndSettle();
    expect(find.byType(MedicacoesScreen), findsOneWidget);
    expect(find.text('Losartana'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });
}
