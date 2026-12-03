import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/active_care_recipient_store.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_text_field.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/presentation/widgets/paciente_selector.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/perfil/presentation/perfil_screen.dart';

import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);

/// Perfil (rota inicial) e um Início simples com o seletor, sobre
/// [repository] no lugar da API.
Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakePacienteRepository repository, {
  String initial = RoutePaths.perfil,
  Size size = const Size(390, 844),
  ThemeData? theme,
  ActiveCareRecipientStore? store,
  bool settle = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(testUser, repository, store),
        currentDateProvider.overrideWithValue(_today),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: initial,
          routes: [
            GoRoute(
              path: RoutePaths.perfil,
              builder: (_, _) => const PerfilScreen(),
            ),
            GoRoute(
              path: RoutePaths.dashboard,
              builder: (_, _) => const Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(16),
                  child: Column(
                    children: [Text('Início'), PacienteAtivoSelector()],
                  ),
                ),
              ),
            ),
            for (final path in [
              RoutePaths.consultas,
              RoutePaths.indicadores,
              RoutePaths.relatorios,
            ])
              GoRoute(path: path, builder: (_, _) => const Scaffold()),
          ],
        ),
      ),
    ),
  );
  if (settle) await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Deixa os toasts (4s) terminarem.
Future<void> _waitToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is AppTextField && w.label == label),
  matching: find.byType(TextField),
);

AppButton _button(WidgetTester tester, String label) => tester.widget(
  find.byWidgetPredicate((w) => w is AppButton && w.label == label),
);

/// Escolhe o dia 15 no seletor de data aberto pelo campo de nascimento.
Future<void> _pickBirthDate(WidgetTester tester) async {
  await _tap(tester, find.bySemanticsLabel('Data de nascimento').last);
  final l10n = MaterialLocalizations.of(
    tester.element(find.byType(DatePickerDialog)),
  );
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('15'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.okButtonLabel));
  await tester.pumpAndSettle();
}

Future<void> _fillNewPerson(WidgetTester tester) async {
  await tester.enterText(_field('Nome completo'), 'Helena Costa');
  await tester.pump();
  await _pickBirthDate(tester);
}

void main() {
  group('Seletor do Início', () {
    testWidgets('32 carregando: linha discreta até a lista chegar', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onList = () => gate.future;
      await _pump(
        tester,
        repository,
        initial: RoutePaths.dashboard,
        settle: false,
      );
      await tester.pump();
      expect(find.text('Carregando pessoas cuidadas...'), findsOneWidget);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Carregando pessoas cuidadas...'), findsNothing);
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
    });

    testWidgets('33 erro: "Tentar novamente" busca de novo', (tester) async {
      final repository = FakePacienteRepository.demo()
        ..onList = () async => throw const NetworkException();
      await _pump(tester, repository, initial: RoutePaths.dashboard);
      expect(find.text('Não foi possível carregar. '), findsOneWidget);

      repository.onList = null;
      await _tap(tester, find.byKey(const ValueKey('pacientes-erro')));
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
      expect(repository.calls.where((c) => c == 'list'), hasLength(2));
    });

    testWidgets('34-35 sem pessoas: cadastrar a primeira a torna ativa', (
      tester,
    ) async {
      final repository = FakePacienteRepository();
      final container = await _pump(
        tester,
        repository,
        initial: RoutePaths.dashboard,
      );
      expect(find.text('Adicionar pessoa cuidada'), findsOneWidget);

      await _tap(tester, find.byKey(const ValueKey('pacientes-vazio')));
      expect(find.text('Adicionar pessoa cuidada'), findsWidgets);
      await _fillNewPerson(tester);
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));

      expect(find.text('Pessoa cuidada adicionada!'), findsOneWidget);
      expect(find.text('Helena Costa'), findsOneWidget);
      expect(container.read(pacienteAtivoProvider)!.name, 'Helena Costa');
      await _waitToasts(tester);
    });

    testWidgets('11 cadastro: "Adicionando..." e sem envio duplo', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onCreate = () => gate.future;
      await _pump(tester, repository, initial: RoutePaths.dashboard);
      await _tap(tester, find.byKey(const ValueKey('paciente-ativo-selector')));
      await _tap(tester, find.text('Adicionar pessoa cuidada'));
      await _fillNewPerson(tester);

      await tester.tap(find.widgetWithText(AppButton, 'Adicionar'));
      await tester.pump();
      expect(_button(tester, 'Adicionando...').loading, isTrue);
      await tester.tap(find.text('Adicionando...'));
      await tester.pump();
      expect(repository.calls.where((c) => c == 'create'), hasLength(1));

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Adicionando...'), findsNothing);
      expect(find.text('Helena Costa'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('10 cadastro recusado: erro no campo e diálogo aberto', (
      tester,
    ) async {
      final repository = FakePacienteRepository.demo()
        ..onCreate = () async => throw const ValidationException(
          fieldErrors: {
            'full_name': ['Informe o nome.'],
          },
        );
      await _pump(tester, repository, initial: RoutePaths.dashboard);
      await _tap(tester, find.byKey(const ValueKey('paciente-ativo-selector')));
      await _tap(tester, find.text('Adicionar pessoa cuidada'));
      await _fillNewPerson(tester);
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));

      expect(find.text('Informe o nome.'), findsOneWidget);
      expect(_field('Nome completo'), findsOneWidget);

      // Sem conexão: mensagem geral, sem texto técnico.
      repository.onCreate = () async => throw const NetworkException();
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
      expect(find.text(const NetworkException().message), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);
    });

    testWidgets('39 trocar de pessoa: Perfil mostra a escolhida e salva', (
      tester,
    ) async {
      final store = InMemoryActiveCareRecipientStore();
      await _pump(
        tester,
        FakePacienteRepository.demo(),
        initial: RoutePaths.dashboard,
        store: store,
      );
      await _tap(tester, find.byKey(const ValueKey('paciente-ativo-selector')));
      await _tap(tester, find.text('José Pereira Lima'));
      expect(find.text('José Pereira Lima'), findsOneWidget);
      expect(store.values, {testUser.id: PacientesMock.joseId});
    });
  });

  group('Perfil', () {
    testWidgets('carregando, erro com "Tentar novamente" e sem pessoas', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onList = () => gate.future;
      await _pump(tester, repository, settle: false);
      await tester.pump();
      expect(find.byKey(const ValueKey('perfil-carregando')), findsOneWidget);
      gate.completeError(const ServerException());
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('perfil-erro')), findsOneWidget);
      expect(
        find.textContaining('Não foi possível carregar as pessoas cuidadas.'),
        findsOneWidget,
      );
      repository.onList = null;
      await _tap(tester, find.text('Tentar novamente'));
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
    });

    testWidgets('34 conta sem pessoas: estado vazio com cadastro', (
      tester,
    ) async {
      await _pump(tester, FakePacienteRepository());
      expect(find.byKey(const ValueKey('perfil-vazio')), findsOneWidget);
      expect(find.text('Nenhuma pessoa cuidada cadastrada.'), findsOneWidget);
      expect(find.text('Editar Informações'), findsNothing);

      await _tap(tester, find.text('Adicionar pessoa cuidada'));
      await _fillNewPerson(tester);
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
      expect(find.text('Helena Costa'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('36 editar: "Salvando..." sem envio duplo e tela atualizada', (
      tester,
    ) async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onUpdate = () => gate.future;
      await _pump(tester, repository);
      await _tap(tester, find.text('Editar Informações'));
      await tester.enterText(_field('Nome completo'), 'Maria S. Santos');

      await tester.tap(find.text('Salvar Alterações'));
      await tester.pump();
      expect(_button(tester, 'Salvando...').loading, isTrue);
      await tester.tap(find.text('Salvando...'));
      await tester.pump();
      expect(
        repository.calls.where((c) => c.startsWith('update')),
        hasLength(1),
      );

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Editar Perfil'), findsNothing);
      expect(find.text('Perfil atualizado com sucesso!'), findsOneWidget);
      expect(find.text('Maria S. Santos'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('14 editar com erro: diálogo aberto e tela como antes', (
      tester,
    ) async {
      final repository = FakePacienteRepository.demo()
        ..onUpdate = () async => throw const ConflictException(
          'Pessoa cuidada arquivada não pode ser alterada.',
        );
      await _pump(tester, repository);
      await _tap(tester, find.text('Editar Informações'));
      await tester.enterText(_field('Nome completo'), 'Outro nome');
      await _tap(tester, find.text('Salvar Alterações'));

      expect(find.text('Editar Perfil'), findsOneWidget);
      expect(
        find.text('Pessoa cuidada arquivada não pode ser alterada.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(_field('Nome completo')).controller!.text,
        'Outro nome',
      );
      // Fechar descarta: o perfil continua com os dados da API.
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
    });

    testWidgets('37 arquivar: confirmação, outra pessoa ativa e Início', (
      tester,
    ) async {
      final repository = FakePacienteRepository.demo();
      final container = await _pump(tester, repository);

      await _tap(tester, find.byKey(const ValueKey('arquivar-paciente')));
      expect(find.text('Arquivar Maria da Silva Santos?'), findsOneWidget);
      await _tap(tester, find.text('Cancelar'));
      expect(repository.calls, isNot(contains('archive paciente-maria')));

      await _tap(tester, find.byKey(const ValueKey('arquivar-paciente')));
      await _tap(tester, find.text('Arquivar').last);

      expect(repository.calls, contains('archive ${PacientesMock.mariaId}'));
      expect(find.text('Pessoa cuidada arquivada.'), findsOneWidget);
      expect(find.text('Início'), findsOneWidget);
      expect(find.text('José Pereira Lima'), findsOneWidget);
      expect(container.read(pacienteAtivoIdProvider), PacientesMock.joseId);
      await _waitToasts(tester);
    });

    testWidgets('arquivar recusado: mensagem e nada muda', (tester) async {
      final repository = FakePacienteRepository.demo()
        ..onArchive = () async => throw const ForbiddenException(
          'Somente quem gerencia pode arquivar.',
        );
      await _pump(tester, repository);
      await _tap(tester, find.byKey(const ValueKey('arquivar-paciente')));
      await _tap(tester, find.text('Arquivar').last);

      expect(find.text('Somente quem gerencia pode arquivar.'), findsOneWidget);
      expect(find.byType(PerfilScreen), findsOneWidget);
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
      await _waitToasts(tester);
    });

    testWidgets('quem não gerencia só vê (sem editar, arquivar ou contatos)', (
      tester,
    ) async {
      final readOnly = Paciente(
        id: demoMaria.id,
        name: demoMaria.name,
        birthDate: demoMaria.birthDate,
        canManage: false,
      );
      await _pump(
        tester,
        FakePacienteRepository(
          pacientes: [readOnly],
          contatos: {demoMaria.id: demoContatosMaria},
        ),
      );
      expect(find.text('João Silva (Filho)'), findsOneWidget);
      expect(find.text('Editar Informações'), findsNothing);
      expect(find.byKey(const ValueKey('arquivar-paciente')), findsNothing);
      expect(find.text('Adicionar contato'), findsNothing);
      expect(find.byKey(const ValueKey('editar-contato-1')), findsNothing);
    });
  });

  group('38 Contatos de emergência', () {
    testWidgets('carregando e erro com "Tentar novamente"', (tester) async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onContacts = () => gate.future;
      await _pump(tester, repository, settle: false);
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('contatos-carregando')), findsOneWidget);

      gate.completeError(const NetworkException());
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Não foi possível carregar os contatos.'),
        findsOneWidget,
      );
      repository.onContacts = null;
      await _tap(
        tester,
        find.byKey(const ValueKey('contatos-tentar-novamente')),
      );
      expect(find.text('João Silva (Filho)'), findsOneWidget);
      expect(find.text('(11) 98765-4321'), findsOneWidget);
    });

    testWidgets('adicionar, editar e excluir', (tester) async {
      final repository = FakePacienteRepository.demo();
      await _pump(tester, repository);

      // Adicionar: o botão só habilita com nome e telefone completo.
      await _tap(tester, find.text('Adicionar contato'));
      expect(find.text('Adicionar contato'), findsWidgets);
      await tester.enterText(_field('Nome'), 'Pedro Alves');
      await tester.enterText(_field('Parentesco (opcional)'), 'Vizinho');
      await tester.enterText(_field('Telefone'), '119999');
      await tester.pump();
      expect(_button(tester, 'Adicionar').onPressed, isNull);
      await tester.enterText(_field('Telefone'), '11999990000');
      await tester.pump();
      expect(
        tester.widget<TextField>(_field('Telefone')).controller!.text,
        '(11) 99999-0000',
      );
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
      expect(find.text('Contato adicionado!'), findsOneWidget);
      expect(find.text('Pedro Alves (Vizinho)'), findsOneWidget);
      expect(find.text('(11) 99999-0000'), findsOneWidget);
      await _waitToasts(tester);

      // Editar: o diálogo abre preenchido.
      await _tap(tester, find.byKey(const ValueKey('editar-contato-1')));
      expect(find.text('Editar contato'), findsOneWidget);
      expect(
        tester.widget<TextField>(_field('Telefone')).controller!.text,
        '(11) 98765-4321',
      );
      await tester.enterText(_field('Nome'), 'João S. Silva');
      await _tap(tester, find.text('Salvar Alterações'));
      expect(find.text('Contato atualizado!'), findsOneWidget);
      expect(find.text('João S. Silva (Filho)'), findsOneWidget);
      await _waitToasts(tester);

      // Excluir, com confirmação.
      await _tap(tester, find.byKey(const ValueKey('excluir-contato-2')));
      expect(find.text('Excluir Ana Santos?'), findsOneWidget);
      await _tap(tester, find.text('Excluir'));
      expect(find.text('Contato excluído.'), findsOneWidget);
      expect(find.text('Ana Santos (Filha)'), findsNothing);
      expect(repository.calls, contains('delete-contact paciente-maria 2'));
      await _waitToasts(tester);
    });

    testWidgets('erros da API no diálogo do contato', (tester) async {
      final repository = FakePacienteRepository.demo()
        ..onContactWrite = () async => throw const ValidationException(
          fieldErrors: {
            'phone': ['Informe o telefone com DDD.'],
          },
        );
      await _pump(tester, repository);
      await _tap(tester, find.text('Adicionar contato'));
      await tester.enterText(_field('Nome'), 'Pedro');
      await tester.enterText(_field('Telefone'), '1199999000');
      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
      expect(find.text('Informe o telefone com DDD.'), findsOneWidget);
      expect(find.text('Pedro'), findsOneWidget);
    });

    testWidgets('31 contato já excluído (404): mensagem e lista recarregada', (
      tester,
    ) async {
      final repository = FakePacienteRepository.demo();
      await _pump(tester, repository);
      // Outra pessoa já excluiu o contato.
      await repository.deleteContact(PacientesMock.mariaId, 2);
      await _tap(tester, find.byKey(const ValueKey('excluir-contato-2')));
      await _tap(tester, find.text('Excluir'));

      expect(
        find.text('Este contato não está mais disponível.'),
        findsOneWidget,
      );
      expect(find.text('Ana Santos (Filha)'), findsNothing);
      await _waitToasts(tester);
    });
  });

  testWidgets('40 tema escuro em tela pequena: estados sem overflow', (
    tester,
  ) async {
    const small = Size(320, 568);
    // Perfil completo, com os botões de contato.
    await _pump(
      tester,
      FakePacienteRepository.demo(),
      size: small,
      theme: AppTheme.dark,
    );
    expect(tester.takeException(), isNull);
    await _tap(tester, find.text('Adicionar contato'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('40 tela pequena: perfil vazio sem overflow', (tester) async {
    await _pump(
      tester,
      FakePacienteRepository(),
      size: const Size(320, 568),
      theme: AppTheme.dark,
    );
    expect(find.byKey(const ValueKey('perfil-vazio')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('40 tela pequena: erro no seletor sem overflow', (tester) async {
    await _pump(
      tester,
      FakePacienteRepository()
        ..onList = () async => throw const ServerException(),
      size: const Size(320, 568),
      initial: RoutePaths.dashboard,
    );
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
