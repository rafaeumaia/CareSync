import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/notifications/local_notification_gateway.dart';
import 'package:caresync/core/router/app_router.dart';
import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_button.dart';
import 'package:caresync/core/widgets/app_text_field.dart';
import 'package:caresync/features/dashboard/presentation/dashboard_screen.dart';
import 'package:caresync/features/dashboard/state/dashboard_providers.dart';
import 'package:caresync/features/medicacoes/presentation/medicacoes_screen.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';
import 'package:caresync/features/perfil/presentation/perfil_screen.dart';
import 'package:caresync/main.dart';

import '../../../helpers/fake_notification_gateway.dart';

import '../../../helpers/fake_session.dart';

final _today = DateTime(2026, 11, 30);

Future<void> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...signedIn(),
        localNotificationGatewayProvider.overrideWithValue(
          FakeNotificationGateway(),
        ),
        currentDateProvider.overrideWithValue(_today),
        todayProvider.overrideWithValue(_today),
      ],
      child: const CareSyncApp(),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(CareSyncApp)),
  );
  container.read(appRouterProvider).go(RoutePaths.dashboard);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder get _selector => find.byKey(const ValueKey('paciente-ativo-selector'));

Future<void> _choose(WidgetTester tester, String name) async {
  await _tap(tester, _selector);
  expect(find.text('Pessoa cuidada'), findsOneWidget);
  await _tap(tester, find.bySemanticsLabel(name));
}

/// O header das telas secundárias rola com o conteúdo.
Future<void> _back(WidgetTester tester) =>
    _tap(tester, find.bySemanticsLabel('Voltar'));

void main() {
  testWidgets('Início: seletor mostra a pessoa ativa e troca os dados', (
    tester,
  ) async {
    await _pumpApp(tester);

    expect(find.text('Cuidando de '), findsOneWidget);
    expect(find.text('Maria da Silva Santos'), findsOneWidget);
    expect(find.text('Losartana 50mg'), findsWidgets);
    expect(find.text('2 dias'), findsOneWidget);

    await _tap(tester, _selector);
    expect(find.text('Pessoa cuidada'), findsOneWidget);
    expect(find.bySemanticsLabel('Maria da Silva Santos'), findsOneWidget);
    expect(find.bySemanticsLabel('José Pereira Lima'), findsOneWidget);
    expect(find.text('79 anos'), findsOneWidget);
    expect(find.text('82 anos'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('José Pereira Lima'));

    expect(find.text('Pessoa cuidada'), findsNothing);
    expect(find.text('José Pereira Lima'), findsOneWidget);
    expect(find.text('Cálcio + Vitamina D'), findsOneWidget);
    expect(find.text('15 dias'), findsOneWidget);
    // Nada da Maria.
    expect(find.text('Losartana 50mg'), findsNothing);
    expect(find.text('Maria da Silva Santos'), findsNothing);

    // Medicamentos acompanham a pessoa ativa.
    await _tap(tester, find.text('Medicações'));
    expect(find.byType(MedicacoesScreen), findsOneWidget);
    expect(find.text('Paracetamol'), findsOneWidget);
    expect(find.text('Losartana'), findsNothing);
    await _back(tester);

    await _choose(tester, 'Maria da Silva Santos');
    expect(find.text('Losartana 50mg'), findsWidgets);
    expect(find.text('Cálcio + Vitamina D'), findsNothing);
  });

  testWidgets('Perfil é da pessoa ativa; editar não altera a outra', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _choose(tester, 'José Pereira Lima');

    await _tap(tester, find.text('GW'));
    expect(find.byType(PerfilScreen), findsOneWidget);
    expect(find.text('José Pereira Lima'), findsOneWidget);
    expect(find.text('Artrose'), findsOneWidget);
    expect(find.text('Hipertensão'), findsNothing);

    await _tap(tester, find.text('Editar Informações'));
    await tester.enterText(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is AppTextField && w.label == 'Nome completo',
        ),
        matching: find.byType(TextField),
      ),
      'José P. Lima',
    );
    await _tap(tester, find.text('Salvar Alterações'));
    expect(find.text('José P. Lima'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await _back(tester);
    expect(find.text('José P. Lima'), findsOneWidget); // no seletor
    await _choose(tester, 'Maria da Silva Santos');
    await _tap(tester, find.text('GW'));
    expect(find.text('Maria da Silva Santos'), findsOneWidget);
    expect(find.text('Rua das Flores, 123 - Centro'), findsOneWidget);
    expect(find.text('José P. Lima'), findsNothing);
  });

  testWidgets(
    'Adicionar pessoa cuidada: obrigatórios, seleciona e fica vazia',
    (tester) async {
      await _pumpApp(tester);
      await _tap(tester, _selector);
      await _tap(tester, find.text('Adicionar pessoa cuidada'));
      expect(find.text('Pessoa cuidada'), findsNothing);
      expect(find.text('Adicionar pessoa cuidada'), findsOneWidget); // título

      AppButton adicionar() =>
          tester.widget<AppButton>(find.widgetWithText(AppButton, 'Adicionar'));
      expect(adicionar().onPressed, isNull);

      // O primeiro campo é o nome; o segundo, a meta de água (2000ml).
      await tester.enterText(find.byType(TextField).first, 'Helena Costa');
      await tester.pump();
      expect(adicionar().onPressed, isNull, reason: 'falta a data');

      await _tap(tester, find.bySemanticsLabel('Data de nascimento').last);
      final l10n = MaterialLocalizations.of(
        tester.element(find.byType(DatePickerDialog)),
      );
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('10'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.okButtonLabel));
      await tester.pumpAndSettle();
      expect(find.text('10/01/1956'), findsOneWidget);
      expect(adicionar().onPressed, isNotNull);

      await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
      expect(find.text('Pessoa cuidada adicionada!'), findsOneWidget);
      expect(find.text('Helena Costa'), findsOneWidget);
      expect(find.text('Nenhuma tarefa para hoje.'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('0 hoje'), findsOneWidget);
      expect(find.text('Losartana 50mg'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Aparece na escolha, com as outras duas.
      await _tap(tester, _selector);
      expect(find.bySemanticsLabel('Helena Costa'), findsOneWidget);
      expect(find.bySemanticsLabel('Maria da Silva Santos'), findsOneWidget);
      expect(find.text('70 anos'), findsOneWidget);
    },
  );

  testWidgets('Adicionar pessoa cuidada com meta de água própria', (
    tester,
  ) async {
    await _pumpApp(tester);
    await _tap(tester, _selector);
    await _tap(tester, find.text('Adicionar pessoa cuidada'));
    expect(find.text(MetaAgua.orientacao), findsOneWidget);
    final meta = find.descendant(
      of: find.byKey(const ValueKey('meta-agua-field')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(meta).controller!.text, '2000');

    await tester.enterText(find.byType(TextField).first, 'Helena Costa');
    await _tap(tester, find.bySemanticsLabel('Data de nascimento').last);
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text('10'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.enterText(meta, '100');
    await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
    expect(find.text('A meta deve ficar entre 250ml e 10000ml.'), findsOne);
    expect(find.text('Pessoa cuidada adicionada!'), findsNothing);

    await tester.enterText(meta, '1500');
    await _tap(tester, find.widgetWithText(AppButton, 'Adicionar'));
    expect(find.text('Pessoa cuidada adicionada!'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CareSyncApp)),
    );
    expect(container.read(pacienteAtivoProvider)!.dailyWaterGoalMl, 1500);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  for (final (name, theme) in [
    ('claro', AppTheme.light),
    ('escuro', AppTheme.dark),
  ]) {
    testWidgets('Seletor em tela pequena, tema $name: sem overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...signedIn(),
            currentDateProvider.overrideWithValue(_today),
            todayProvider.overrideWithValue(_today),
          ],
          child: MaterialApp(theme: theme, home: const DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Maria da Silva Santos'), findsOneWidget);
      await _tap(tester, _selector);
      expect(find.text('Adicionar pessoa cuidada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
