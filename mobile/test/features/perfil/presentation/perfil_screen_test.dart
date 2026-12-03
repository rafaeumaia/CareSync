import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/platform/phone_dialer.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_text_field.dart';
import 'package:caresync/core/widgets/bottom_nav_shell.dart';
import 'package:caresync/core/widgets/colored_back_header.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/perfil/presentation/perfil_screen.dart';
import 'package:caresync/features/perfil/presentation/widgets/perfil_cards.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_notification_gateway.dart';

import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);

class _FakeDialer implements PhoneDialer {
  final dialed = <String>[];
  bool result = true;

  @override
  Future<bool> dial(String phoneDigits) async {
    dialed.add(phoneDigits);
    return result;
  }
}

Widget _stub(String name) => Scaffold(body: Center(child: Text('$name stub')));

Future<(_FakeDialer, ProviderContainer)> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  final dialer = _FakeDialer();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(),
        currentDateProvider.overrideWithValue(_today),
        phoneDialerProvider.overrideWithValue(dialer),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: GoRouter(
          initialLocation: RoutePaths.perfil,
          routes: [
            GoRoute(
              path: RoutePaths.perfil,
              builder: (context, state) => const PerfilScreen(),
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
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PerfilScreen)),
  );
  return (dialer, container);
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

/// O campo de texto do diálogo com o rótulo [label] (o card "Endereço"
/// tem o mesmo texto).
Finder _field(String label) => find.descendant(
  of: find.byWidgetPredicate((w) => w is AppTextField && w.label == label),
  matching: find.byType(TextField),
);

String _fieldText(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

Future<void> _openEdit(WidgetTester tester) async {
  await _tap(tester, find.text('Editar Informações'));
  expect(find.text('Editar Perfil'), findsOneWidget);
}

/// Escolhe [day] no seletor de data aberto pelo campo de nascimento.
Future<void> _pickBirthDay(WidgetTester tester, int day) async {
  await _tap(tester, find.bySemanticsLabel('Data de nascimento').last);
  final l10n = MaterialLocalizations.of(
    tester.element(find.byType(DatePickerDialog)),
  );
  await tester.tap(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.text('$day'),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.okButtonLabel));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Mostra header, avatar, dados e cards do protótipo', (
    tester,
  ) async {
    await _pump(tester);

    for (final text in [
      'Perfil do Idoso',
      'MS',
      'Maria da Silva Santos',
      '79 anos', // calculada: 15/03/1947 → 30/11/2026
      '15/03/1947',
      'Endereço',
      'Rua das Flores, 123 - Centro',
      'Condições de Saúde',
      'Hipertensão',
      'Diabetes tipo 2',
      'Contatos de Emergência',
      'João Silva (Filho)',
      '(11) 98765-4321',
      'Ana Santos (Filha)',
      '(11) 98765-1234',
      'Observações Médicas',
      'Alergia a dipirona. Prefere medicamentos pela manhã.',
      'Editar Informações',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }

    // Header em gradiente primary → accent, com `pb-12`.
    final colors = AppTheme.light.extension<CareSyncColors>()!;
    final header = tester.widget<ColoredBackHeader>(
      find.byType(ColoredBackHeader),
    );
    expect((header.gradient! as LinearGradient).colors, [
      colors.primary,
      colors.accent,
    ]);
    expect(header.bottomPadding, 48);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).currentIndex,
      -1,
    );
  });

  testWidgets('Ligar abre o discador com o número do contato', (tester) async {
    final (dialer, _) = await _pump(tester);

    await _tap(tester, find.bySemanticsLabel('Ligar para João Silva (Filho)'));
    await _tap(tester, find.bySemanticsLabel('Ligar para Ana Santos (Filha)'));
    expect(dialer.dialed, ['11987654321', '11987651234']);

    dialer.result = false;
    await _tap(tester, find.bySemanticsLabel('Ligar para Ana Santos (Filha)'));
    expect(find.text('Não foi possível abrir o discador.'), findsOneWidget);
    await _waitToasts(tester);
  });

  testWidgets('Editar: o diálogo abre preenchido com os dados atuais', (
    tester,
  ) async {
    await _pump(tester);
    await _openEdit(tester);

    expect(_fieldText(tester, 'Nome completo'), 'Maria da Silva Santos');
    expect(_fieldText(tester, 'Endereço'), 'Rua das Flores, 123 - Centro');
    expect(
      _fieldText(tester, 'Observações médicas'),
      'Alergia a dipirona. Prefere medicamentos pela manhã.',
    );
    // No card e no campo do diálogo.
    expect(find.text('15/03/1947'), findsNWidgets(2));
    expect(find.widgetWithText(AppButton, 'Salvar Alterações'), findsOneWidget);
  });

  testWidgets('Salvar aplica na hora, com toast, e atualiza as iniciais', (
    tester,
  ) async {
    final (_, container) = await _pump(tester);
    await _openEdit(tester);

    await tester.enterText(_field('Nome completo'), 'Helena Costa Lima');
    await tester.enterText(_field('Endereço'), 'Av. Brasil, 500');
    await tester.enterText(
      _field('Observações médicas'),
      'Usa aparelho auditivo.',
    );
    await _pickBirthDay(tester, 20);
    expect(find.text('20/03/1947'), findsOneWidget);

    await _tap(tester, find.text('Salvar Alterações'));

    expect(find.text('Editar Perfil'), findsNothing);
    expect(find.text('Perfil atualizado com sucesso!'), findsOneWidget);
    for (final text in [
      'Helena Costa Lima',
      'HL',
      'Av. Brasil, 500',
      'Usa aparelho auditivo.',
      '20/03/1947',
      '79 anos',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Maria da Silva Santos'), findsNothing);
    // Condições e contatos não são editáveis no protótipo.
    expect(find.text('Hipertensão'), findsOneWidget);
    expect(find.text('João Silva (Filho)'), findsOneWidget);

    final paciente = container.read(pacienteAtivoProvider)!;
    expect(paciente.name, 'Helena Costa Lima');
    expect(paciente.birthDate, DateTime(1947, 3, 20));
    await _waitToasts(tester);

    // Reabrir mostra os dados salvos.
    await _openEdit(tester);
    expect(_fieldText(tester, 'Nome completo'), 'Helena Costa Lima');
  });

  testWidgets('Cancelar (X, tocar fora ou voltar) descarta as alterações', (
    tester,
  ) async {
    final (_, container) = await _pump(tester);

    Future<void> editAndClose(Future<void> Function() close) async {
      await _openEdit(tester);
      await tester.enterText(_field('Nome completo'), 'Outro Nome');
      await tester.enterText(_field('Endereço'), 'Outro endereço');
      await close();
      expect(find.text('Editar Perfil'), findsNothing);
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
      expect(find.text('Outro Nome'), findsNothing);
      expect(find.text('Rua das Flores, 123 - Centro'), findsOneWidget);
      expect(find.text('Perfil atualizado com sucesso!'), findsNothing);
      expect(
        container.read(pacienteAtivoProvider)!.name,
        'Maria da Silva Santos',
      );
    }

    await editAndClose(() async {
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();
    });
    await editAndClose(() async {
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    });
    await editAndClose(() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    });

    // Reabrir mostra os dados originais, não o rascunho descartado.
    await _openEdit(tester);
    expect(_fieldText(tester, 'Nome completo'), 'Maria da Silva Santos');
  });

  testWidgets('Voltar leva ao Início; BottomNav sem aba ativa leva às abas', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.text('Dashboard stub'), findsOneWidget);

    await _pump(tester);
    await tester.tap(find.text('Relatórios'));
    await tester.pumpAndSettle();
    expect(find.text('Relatórios stub'), findsOneWidget);
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Tema $name em tela pequena: sem overflow', (tester) async {
      await _pump(tester, size: const Size(320, 568), theme: theme);
      final colors = theme.extension<CareSyncColors>()!;

      final card = tester.widget<AnimatedContainer>(
        find
            .descendant(
              of: find.byType(PerfilInfoCard),
              matching: find.byType(AnimatedContainer),
            )
            .first,
      );
      expect((card.decoration! as BoxDecoration).color, colors.card);

      await tester.scrollUntilVisible(
        find.text('Editar Informações'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _openEdit(tester);
      await tester.enterText(
        _field('Observações médicas'),
        List.filled(12, 'Texto longo de observação.').join(' '),
      );
      // O texto longo aumenta o campo: diagrama antes de rolar até o botão.
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Salvar Alterações'));
      expect(find.text('Perfil atualizado com sucesso!'), findsOneWidget);
      expect(find.textContaining('Texto longo de observação.'), findsOneWidget);
      await _waitToasts(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('App real: avatar do header no Início abre o Perfil', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...signedIn(),
          localNotificationGatewayProvider.overrideWithValue(
            FakeNotificationGateway(),
          ),
        ],
        child: const CareSyncApp(),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CareSyncApp)),
    );
    container.read(appRouterProvider).go(RoutePaths.dashboard);
    await tester.pumpAndSettle();

    await tester.tap(find.text('GW'));
    await tester.pumpAndSettle();
    expect(find.byType(PerfilScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Voltar'));
    await tester.pumpAndSettle();
    expect(find.byType(DashboardScreen), findsOneWidget);
  });
}
