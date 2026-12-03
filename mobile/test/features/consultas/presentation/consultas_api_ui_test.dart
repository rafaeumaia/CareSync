import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_badge.dart';
import 'package:caresync/features/consultas/presentation/consultas_screen.dart';
import 'package:caresync/features/consultas/presentation/widgets/consulta_cards.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_consulta_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

/// Entre as duas consultas da Maria (25/10 e 28/10/2025).
final _today = DateTime(2025, 10, 26);

Future<FakeConsultaRepository> _pump(
  WidgetTester tester, {
  FakeConsultaRepository? consultas,
  FakePacienteRepository? pacientes,
  ThemeData? theme,
  Size size = const Size(390, 844),
  bool settle = true,
}) async {
  final repo = consultas ?? FakeConsultaRepository.demo(today: () => _today);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedInWith(consultas: repo, pacientes: pacientes),
        currentDateProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.consultas,
          routes: [
            GoRoute(
              path: RoutePaths.consultas,
              builder: (context, state) =>
                  const Scaffold(body: ConsultasScreen()),
            ),
          ],
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return repo;
}

final _loading = find.byKey(const ValueKey('consultas-carregando'));
final _error = find.byKey(const ValueKey('consultas-erro'));

Finder _dialogField(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

String _statusLabel(WidgetTester tester, int id) => tester
    .widget<AppBadge>(
      find.descendant(
        of: find.byKey(ValueKey('status-consulta-$id')),
        matching: find.byType(AppBadge),
      ),
    )
    .label!;

/// Deixa os toasts terminarem (sem timers pendentes no fim do teste).
Future<void> _dismissToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Future<void> _fillNovaConsulta(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Nova consulta'));
  await tester.pumpAndSettle();
  await tester.enterText(_dialogField('Médico'), 'Dr. João Lima');
  await tester.tap(find.text('dd/mm/aaaa'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OK'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Adicionar Consulta'));
}

void main() {
  testWidgets('26 carregando mostra o indicador, depois a lista', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = FakeConsultaRepository.demo(today: () => _today)
      ..onList = (_, _) => gate.future;
    await _pump(tester, consultas: repo, settle: false);
    await tester.pump();

    expect(_loading, findsOneWidget);
    expect(find.text('Nenhuma consulta agendada'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(_loading, findsNothing);
    expect(find.text('Dra. Maria Santos'), findsOneWidget);
  });

  testWidgets('27 erro com "Tentar novamente"', (tester) async {
    final repo = FakeConsultaRepository.demo(today: () => _today)
      ..onList = (_, _) async => throw const NetworkException();
    await _pump(tester, consultas: repo);

    expect(_error, findsOneWidget);
    expect(
      find.text(
        'Não foi possível carregar as consultas. '
        '${const NetworkException().message}',
      ),
      findsOneWidget,
    );

    repo.onList = null;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(_error, findsNothing);
    expect(find.text('Dra. Maria Santos'), findsOneWidget);
  });

  testWidgets('27b 5xx e timeout usam as mensagens centralizadas', (
    tester,
  ) async {
    final repo = FakeConsultaRepository.demo(today: () => _today)
      ..onList = (_, _) async => throw const ServerException();
    await _pump(tester, consultas: repo);
    expect(
      find.textContaining(const ServerException().message),
      findsOneWidget,
    );

    repo.onList = (_, _) async => throw const TimeoutApiException();
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(const TimeoutApiException().message),
      findsOneWidget,
    );
  });

  testWidgets('29-30 cada aba usa o filtro; Passadas só quando aberta', (
    tester,
  ) async {
    final repo = await _pump(tester);
    expect(repo.calls, ['list ${PacientesMock.mariaId} true']);

    await tester.tap(find.text('Passadas'));
    await tester.pumpAndSettle();
    expect(find.text('Dr. Carlos Silva'), findsOneWidget);
    expect(repo.calls.last, 'list ${PacientesMock.mariaId} false');

    // Voltar para Próximas não busca de novo.
    await tester.tap(find.text('Próximas'));
    await tester.pumpAndSettle();
    expect(repo.calls, hasLength(2));
  });

  testWidgets('32-33 criar: "Salvando...", sem envio duplo, fecha no sucesso', (
    tester,
  ) async {
    final gate = Completer<void>();
    final repo = await _pump(tester);
    repo.onWrite = () => gate.future;
    await _fillNovaConsulta(tester);

    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pump();
    expect(find.text('Salvando...'), findsOneWidget);
    await tester.tap(find.text('Salvando...'), warnIfMissed: false);
    await tester.pump();
    expect(repo.calls.where((c) => c.startsWith('create')), hasLength(1));
    expect(find.text('Nova Consulta'), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Nova Consulta'), findsNothing);
    // 26/10/2025 é hoje: entra em Próximas, antes da de 28/10.
    expect(find.text('Dr. João Lima'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Dr. João Lima')).dy,
      lessThan(tester.getTopLeft(find.text('Dra. Maria Santos')).dy),
    );
  });

  testWidgets('erro 400 aparece no campo, sem perder o que foi digitado', (
    tester,
  ) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ValidationException(
      fieldErrors: {
        'doctor': [
          'Certifique-se de que este campo não tenha mais de 150 caracteres.',
        ],
      },
    );
    await _fillNovaConsulta(tester);
    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pumpAndSettle();

    expect(find.text('Nova Consulta'), findsOneWidget);
    expect(
      find.text(
        'Certifique-se de que este campo não tenha mais de 150 caracteres.',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(_dialogField('Médico')).controller!.text,
      'Dr. João Lima',
    );
    expect(find.text('Adicionar Consulta'), findsOneWidget);
  });

  testWidgets('409 ao salvar mostra a mensagem legível no diálogo', (
    tester,
  ) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ConflictException(
      'Pessoa cuidada arquivada não pode ser alterada.',
    );
    await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
    await tester.pumpAndSettle();
    await tester.enterText(_dialogField('Médico'), 'Outro');
    await tester.ensureVisible(find.text('Salvar Alterações'));
    await tester.tap(find.text('Salvar Alterações'));
    await tester.pumpAndSettle();

    expect(find.text('Editar Consulta'), findsOneWidget);
    expect(
      find.text('Pessoa cuidada arquivada não pode ser alterada.'),
      findsOneWidget,
    );
    expect(find.textContaining('{'), findsNothing);

    // Fechar não altera nada.
    await tester.tap(find.bySemanticsLabel('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Dra. Maria Santos'), findsOneWidget);
  });

  testWidgets('36 falha ao mudar a situação mantém a anterior', (tester) async {
    final repo = await _pump(tester);
    repo.onWrite = () async => throw const ConflictException(
      'Pessoa cuidada arquivada não pode ser alterada.',
    );
    await tester.tap(find.byKey(const ValueKey('status-consulta-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Marcar como realizada'));
    await tester.pumpAndSettle();

    expect(_statusLabel(tester, 2), 'Agendada');
    expect(
      find.text('Pessoa cuidada arquivada não pode ser alterada.'),
      findsOneWidget,
    );
    await _dismissToasts(tester);
  });

  group('38 Excluir consulta', () {
    final trash = find.byKey(const ValueKey('delete-consulta-2'));
    final confirmTitle = find.text('Excluir consulta?');
    int deletes(FakeConsultaRepository repo) =>
        repo.calls.where((c) => c.startsWith('delete')).length;

    Future<void> openConfirm(WidgetTester tester) async {
      await tester.tap(trash);
      await tester.pumpAndSettle();
    }

    testWidgets('tocar em excluir abre a confirmação, sem DELETE', (
      tester,
    ) async {
      final repo = await _pump(tester);
      await openConfirm(tester);

      expect(confirmTitle, findsOneWidget);
      expect(
        find.text(
          'A consulta será removida da agenda desta pessoa cuidada, '
          'para todos que a acompanham.',
        ),
        findsOneWidget,
      );
      expect(find.text('Voltar'), findsOneWidget);
      expect(find.text('Excluir'), findsOneWidget);
      expect(deletes(repo), 0);
    });

    testWidgets('"Voltar" mantém a consulta e não faz DELETE', (tester) async {
      final repo = await _pump(tester);
      await openConfirm(tester);
      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();

      expect(confirmTitle, findsNothing);
      expect(find.text('Dra. Maria Santos'), findsOneWidget);
      expect(deletes(repo), 0);
      expect(repo.of(PacientesMock.mariaId), hasLength(2));
    });

    testWidgets('"Excluir" faz exatamente um DELETE e remove da lista', (
      tester,
    ) async {
      final repo = await _pump(tester);
      await openConfirm(tester);
      await tester.tap(find.text('Excluir'));
      await tester.pumpAndSettle();

      expect(repo.calls.where((c) => c.startsWith('delete')), [
        'delete ${PacientesMock.mariaId} 2',
      ]);
      expect(find.text('Dra. Maria Santos'), findsNothing);
      expect(find.text('Nenhuma consulta agendada'), findsOneWidget);
    });

    testWidgets('toques repetidos não geram DELETE duplicado', (tester) async {
      final gate = Completer<void>();
      final repo = await _pump(tester);
      repo.onWrite = () => gate.future;

      // Duplo toque na lixeira: uma única confirmação.
      await tester.tap(trash);
      await tester.tap(trash, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(confirmTitle, findsOneWidget);

      await tester.tap(find.text('Excluir'));
      await tester.pump();
      // Exclusão em andamento: novo toque na lixeira é ignorado.
      await tester.tap(trash, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(confirmTitle, findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
      expect(deletes(repo), 1);
      expect(find.text('Dra. Maria Santos'), findsNothing);
    });

    testWidgets('erro mantém a consulta e mostra a mensagem', (tester) async {
      final repo = await _pump(tester);
      repo.onWrite = () async => throw const ServerException();
      await openConfirm(tester);
      await tester.tap(find.text('Excluir'));
      await tester.pumpAndSettle();

      expect(find.text('Dra. Maria Santos'), findsOneWidget);
      expect(find.text(const ServerException().message), findsOneWidget);
      expect(deletes(repo), 1);
      await _dismissToasts(tester);
    });

    testWidgets('404: avisa e não deixa item fantasma', (tester) async {
      final repo = await _pump(tester);
      // Outro cuidador já excluiu (a API responde 404).
      await repo.delete(PacientesMock.mariaId, 2);
      final listsBefore = repo.calls.where((c) => c.startsWith('list')).length;
      await openConfirm(tester);
      await tester.tap(find.text('Excluir'));
      await tester.pumpAndSettle();

      expect(find.text('Dra. Maria Santos'), findsNothing);
      expect(find.text('Nenhuma consulta agendada'), findsOneWidget);
      expect(
        find.text('Esta consulta não está mais disponível.'),
        findsOneWidget,
      );
      // A lista foi buscada de novo na API.
      expect(
        repo.calls.where((c) => c.startsWith('list')).length,
        greaterThan(listsBefore),
      );
      await _dismissToasts(tester);
    });
  });

  testWidgets('39 troca de pessoa: carregando, sem dados da anterior', (
    tester,
  ) async {
    final joseGate = Completer<void>();
    final repo = FakeConsultaRepository.demo(today: () => _today);
    await _pump(tester, consultas: repo);
    repo.onList = (id, _) async {
      if (id == PacientesMock.joseId) await joseGate.future;
    };

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConsultasScreen)),
    );
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pump();
    expect(find.text('Dra. Maria Santos'), findsNothing);
    expect(_loading, findsOneWidget);

    joseGate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Dr. Paulo Mendes'), findsOneWidget);
  });

  testWidgets('40 sem pessoa ativa: vazio, sem request e sem criação', (
    tester,
  ) async {
    final repo = await _pump(tester, pacientes: FakePacienteRepository());

    expect(find.text('Nenhuma consulta agendada'), findsOneWidget);
    await tester.tap(find.text('Passadas'));
    await tester.pumpAndSettle();
    expect(find.text('Nenhuma consulta passada'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    expect(find.text('Nova Consulta'), findsNothing);
    expect(
      find.text(
        'Cadastre ou selecione uma pessoa cuidada para adicionar consultas.',
      ),
      findsOneWidget,
    );
    expect(repo.calls, isEmpty);
    await _dismissToasts(tester);
  });

  testWidgets('40b pessoas carregando: indicador, sem request', (tester) async {
    final gate = Completer<void>();
    final pacientes = FakePacienteRepository.demo()..onList = () => gate.future;
    final repo = await _pump(tester, pacientes: pacientes, settle: false);
    await tester.pump();
    expect(_loading, findsOneWidget);
    expect(repo.calls, isEmpty);

    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Dra. Maria Santos'), findsOneWidget);
  });

  testWidgets('41 tema escuro e tela pequena: erro e carregando sem overflow', (
    tester,
  ) async {
    final repo = FakeConsultaRepository.demo(today: () => _today)
      ..onList = (_, _) async => throw const NetworkException();
    await _pump(
      tester,
      consultas: repo,
      theme: AppTheme.dark,
      size: const Size(320, 568),
    );
    expect(_error, findsOneWidget);
    expect(tester.takeException(), isNull);

    repo.onList = null;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.byType(UpcomingConsultaCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
