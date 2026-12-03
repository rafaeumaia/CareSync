import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:caresync/core/router/route_paths.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/theme/app_colors.dart';
import 'package:caresync/core/theme/app_theme.dart';
import 'package:caresync/core/widgets/app_badge.dart';
import 'package:caresync/features/consultas/data/consulta_repository.dart';
import 'package:caresync/features/consultas/domain/consulta.dart';
import 'package:caresync/features/consultas/presentation/consultas_screen.dart';
import 'package:caresync/features/consultas/presentation/widgets/consulta_cards.dart';
import 'package:caresync/features/pacientes/data/paciente_repository.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_session.dart';

Future<void> _pumpConsultas(
  WidgetTester tester, {
  required DateTime today,
  Size size = const Size(390, 844),
  ThemeData? theme,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [...signedIn(), currentDateProvider.overrideWithValue(today)],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.light,
        // Mesmo locale do app (seletores em pt-BR, relógio de 24h).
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
            GoRoute(
              path: RoutePaths.perfil,
              builder: (context, state) =>
                  const Scaffold(body: Text('Perfil stub')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Finder _dialogField(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

String _fieldText(WidgetTester tester, String label) =>
    tester.widget<TextField>(_dialogField(label)).controller!.text;

/// Texto dentro do diálogo aberto (e não nos cards atrás dele).
Finder _inDialog(String text) =>
    find.descendant(of: _byTypeName('_AppDialog'), matching: find.text(text));

/// Os diálogos do design system são widgets privados.
Finder _byTypeName(String name) =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == name);

Finder _statusOf(int id) => find.byKey(ValueKey('status-consulta-$id'));

String _statusLabel(WidgetTester tester, int id) => tester
    .widget<AppBadge>(
      find.descendant(of: _statusOf(id), matching: find.byType(AppBadge)),
    )
    .label!;

Color _badgeColor(WidgetTester tester, int id) => tester
    .widget<AppBadge>(
      find.descendant(of: _statusOf(id), matching: find.byType(AppBadge)),
    )
    .foregroundColor;

/// Toca no selo da consulta [id] e escolhe [option] no diálogo de situação.
Future<void> _setStatus(WidgetTester tester, int id, String option) async {
  await tester.ensureVisible(_statusOf(id));
  await tester.tap(_statusOf(id));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Abas Próximas/Passadas separam os mocks pela data de hoje', (
    tester,
  ) async {
    // Entre as duas consultas do protótipo (25/10 e 28/10/2025).
    await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

    expect(find.text('Próximas'), findsOneWidget);
    expect(find.text('Passadas'), findsOneWidget);
    expect(find.text('Dra. Maria Santos'), findsOneWidget);
    expect(find.text('Geriatria'), findsOneWidget);
    expect(find.text('28/10/2025 às 10:00'), findsOneWidget);
    expect(find.text('Hospital Central - 3º andar'), findsOneWidget);
    expect(find.text('Dr. Carlos Silva'), findsNothing);

    await _openTab(tester, 'Passadas');
    expect(find.text('Dr. Carlos Silva'), findsOneWidget);
    expect(find.text('25/10/2025 às 15:30'), findsOneWidget);
    expect(find.byType(PastConsultaCard), findsOneWidget);
    // Cards passados não têm ações.
    expect(find.bySemanticsLabel('Excluir consulta'), findsNothing);
    expect(find.text('Dra. Maria Santos'), findsNothing);
  });

  testWidgets('Consulta do próprio dia continua em Próximas, com observação', (
    tester,
  ) async {
    await _pumpConsultas(tester, today: DateTime(2025, 10, 25));

    expect(find.text('Dr. Carlos Silva'), findsOneWidget);
    expect(find.text('Cardiologia'), findsOneWidget);
    expect(find.text('25/10/2025 às 15:30'), findsOneWidget);
    expect(find.text('Clínica Saúde Total - Sala 203'), findsOneWidget);
    expect(find.text('💡 Levar exames anteriores'), findsOneWidget);
    expect(find.byType(UpcomingConsultaCard), findsNWidgets(2));
  });

  testWidgets('Estados vazios das duas abas', (tester) async {
    // Depois das duas consultas do protótipo.
    await _pumpConsultas(tester, today: DateTime(2026, 9, 24));
    expect(find.text('Nenhuma consulta agendada'), findsOneWidget);

    await _openTab(tester, 'Passadas');
    expect(find.byType(PastConsultaCard), findsNWidgets(2));

    // Antes das duas: nenhuma passada.
    await _pumpConsultas(tester, today: DateTime(2025, 1, 1));
    await _openTab(tester, 'Passadas');
    expect(find.text('Nenhuma consulta passada'), findsOneWidget);
  });

  testWidgets('Abas no tema escuro seguem o protótipo', (tester) async {
    await _pumpConsultas(
      tester,
      today: DateTime(2025, 10, 26),
      theme: AppTheme.dark,
    );
    final colors = AppTheme.dark.extension<CareSyncColors>()!;

    Color textColor(String label) =>
        tester.widget<Text>(find.text(label)).style!.color!;
    BoxDecoration tabDecoration(String label) =>
        tester
                .widget<Container>(
                  find
                      .ancestor(
                        of: find.text(label),
                        matching: find.byType(Container),
                      )
                      .first,
                )
                .decoration!
            as BoxDecoration;

    // Ativa: `text-foreground`, fundo `input/30` e borda `input`.
    expect(textColor('Próximas'), colors.foreground);
    expect(
      tabDecoration('Próximas').border!.top.color,
      const Color(0x1AFFFFFF),
    );
    // Inativa: `text-muted-foreground`, sem fundo.
    expect(textColor('Passadas'), colors.mutedForeground);
    expect(tabDecoration('Passadas').color, isNull);
  });

  testWidgets('Excluir remove a consulta da lista', (tester) async {
    await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

    await tester.tap(find.byKey(const ValueKey('delete-consulta-2')));
    await tester.pumpAndSettle();

    expect(find.text('Dra. Maria Santos'), findsNothing);
    expect(find.text('Nenhuma consulta agendada'), findsOneWidget);
  });

  group('Editar consulta', () {
    testWidgets('Abre "Editar Consulta" com os campos preenchidos', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();

      expect(find.text('Editar Consulta'), findsOneWidget);
      expect(find.text('Salvar Alterações'), findsOneWidget);
      expect(find.text('Nova Consulta'), findsNothing);
      expect(_fieldText(tester, 'Médico'), 'Dra. Maria Santos');
      expect(_fieldText(tester, 'Especialidade'), 'Geriatria');
      expect(_fieldText(tester, 'Local'), 'Hospital Central - 3º andar');
      expect(_fieldText(tester, 'Observações'), '');
      expect(_inDialog('28/10/2025'), findsOneWidget);
      expect(_inDialog('10:00'), findsOneWidget);
    });

    testWidgets('Observação existente também é preenchida', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 25));
      await tester.tap(find.byKey(const ValueKey('edit-consulta-1')));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 'Observações'), 'Levar exames anteriores');
      expect(_inDialog('15:30'), findsOneWidget);
    });

    testWidgets('Fechar sem salvar não altera a consulta', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Médico'), 'Outro Médico');
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();

      expect(find.text('Editar Consulta'), findsNothing);
      expect(find.text('Dra. Maria Santos'), findsOneWidget);
      expect(find.text('Outro Médico'), findsNothing);

      // Reabrir mostra os dados salvos, não o rascunho descartado.
      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 'Médico'), 'Dra. Maria Santos');
    });

    testWidgets('Editar não mexe no formulário de "Nova Consulta"', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

      await tester.tap(find.bySemanticsLabel('Nova consulta'));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Médico'), 'Rascunho novo');
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 'Médico'), 'Dra. Maria Santos');
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('Nova consulta'));
      await tester.pumpAndSettle();
      expect(_fieldText(tester, 'Médico'), 'Rascunho novo');
    });

    testWidgets('Salvar atualiza a lista e preserva o que não mudou', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _setStatus(tester, 2, 'Marcar como realizada');

      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();
      await tester.enterText(_dialogField('Médico'), 'Dra. Maria S. Santos');
      await tester.enterText(_dialogField('Especialidade'), 'Clínica Geral');
      await tester.enterText(_dialogField('Local'), 'Hospital Norte');
      await tester.enterText(_dialogField('Observações'), 'Levar receitas');

      // Data: 28/10 → 30/10 no seletor.
      await tester.tap(_inDialog('28/10/2025'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Salvar Alterações'));
      await tester.tap(find.text('Salvar Alterações'));
      await tester.pumpAndSettle();

      expect(find.text('Editar Consulta'), findsNothing);
      expect(find.text('Dra. Maria S. Santos'), findsOneWidget);
      expect(find.text('Clínica Geral'), findsOneWidget);
      // Horário não alterado é mantido.
      expect(find.text('30/10/2025 às 10:00'), findsOneWidget);
      expect(find.text('Hospital Norte'), findsOneWidget);
      expect(find.text('💡 Levar receitas'), findsOneWidget);
      // A situação também é mantida.
      expect(_statusOf(2), findsOneWidget);
      expect(_statusLabel(tester, 2), 'Realizada');
    });

    testWidgets('Mudar a data para o passado leva a consulta a Passadas', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));

      await tester.tap(find.byKey(const ValueKey('edit-consulta-2')));
      await tester.pumpAndSettle();
      await tester.tap(_inDialog('28/10/2025'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('20'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Salvar Alterações'));
      await tester.tap(find.text('Salvar Alterações'));
      await tester.pumpAndSettle();

      expect(find.text('Nenhuma consulta agendada'), findsOneWidget);
      await _openTab(tester, 'Passadas');
      expect(find.text('20/10/2025 às 10:00'), findsOneWidget);
    });
  });

  group('Situação da consulta', () {
    testWidgets('Cards mostram "Agendada" por padrão', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 25));
      expect(_statusLabel(tester, 1), 'Agendada');
      expect(_statusLabel(tester, 2), 'Agendada');
      expect(
        find.bySemanticsLabel('Situação: Agendada. Alterar situação'),
        findsNWidgets(2),
      );
    });

    testWidgets('Opções de uma consulta agendada', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await tester.tap(find.byKey(const ValueKey('status-consulta-2')));
      await tester.pumpAndSettle();

      expect(find.text('Situação da consulta'), findsOneWidget);
      expect(find.text('Marcar como realizada'), findsOneWidget);
      expect(find.text('Cancelar consulta'), findsOneWidget);
      expect(find.text('Voltar para agendada'), findsNothing);
    });

    testWidgets('Marcar como realizada', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _setStatus(tester, 2, 'Marcar como realizada');

      // Sem confirmação: não é destrutivo.
      expect(find.text('Cancelar esta consulta?'), findsNothing);
      expect(_statusLabel(tester, 2), 'Realizada');
      final colors = AppTheme.light.extension<CareSyncColors>()!;
      expect(_badgeColor(tester, 2), colors.success);
    });

    testWidgets('Cancelar pede confirmação; "Voltar" não cancela', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _setStatus(tester, 2, 'Cancelar consulta');

      expect(find.text('Cancelar esta consulta?'), findsOneWidget);
      expect(_statusLabel(tester, 2), 'Agendada');

      await tester.tap(find.text('Voltar'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelar esta consulta?'), findsNothing);
      expect(_statusLabel(tester, 2), 'Agendada');
    });

    testWidgets('Cancelar confirmado; consulta futura continua em Próximas', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _setStatus(tester, 2, 'Cancelar consulta');
      await tester.tap(
        find.descendant(
          of: _byTypeName('_AppConfirmDialog'),
          matching: find.text('Cancelar consulta'),
        ),
      );
      await tester.pumpAndSettle();

      expect(_statusLabel(tester, 2), 'Cancelada');
      final colors = AppTheme.light.extension<CareSyncColors>()!;
      expect(_badgeColor(tester, 2), colors.destructive);
      // Continua em "Próximas" (a data é futura), com editar e excluir.
      expect(find.byType(UpcomingConsultaCard), findsOneWidget);
      expect(find.text('Dra. Maria Santos'), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-consulta-2')), findsOneWidget);

      await _openTab(tester, 'Passadas');
      expect(find.text('Dra. Maria Santos'), findsNothing);
    });

    testWidgets('Realizada ou cancelada pode voltar para agendada', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _setStatus(tester, 2, 'Marcar como realizada');

      await tester.tap(find.byKey(const ValueKey('status-consulta-2')));
      await tester.pumpAndSettle();
      expect(find.text('Marcar como realizada'), findsNothing);
      expect(find.text('Cancelar consulta'), findsNothing);
      await tester.tap(find.text('Voltar para agendada'));
      await tester.pumpAndSettle();

      expect(_statusLabel(tester, 2), 'Agendada');
    });

    testWidgets('Fechar as opções não muda a situação', (tester) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await tester.tap(find.byKey(const ValueKey('status-consulta-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Fechar'));
      await tester.pumpAndSettle();
      expect(_statusLabel(tester, 2), 'Agendada');
    });

    testWidgets('Consulta passada pode ser marcada como realizada', (
      tester,
    ) async {
      await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
      await _openTab(tester, 'Passadas');
      await _setStatus(tester, 1, 'Marcar como realizada');

      expect(_statusLabel(tester, 1), 'Realizada');
      expect(find.byType(PastConsultaCard), findsOneWidget);
      // Cards passados continuam sem editar/excluir.
      expect(find.bySemanticsLabel('Editar consulta'), findsNothing);
    });

    testWidgets('Selo no tema escuro usa os tokens do tema', (tester) async {
      await _pumpConsultas(
        tester,
        today: DateTime(2025, 10, 26),
        theme: AppTheme.dark,
      );
      final colors = AppTheme.dark.extension<CareSyncColors>()!;
      expect(_badgeColor(tester, 2), colors.primary);
    });
  });

  testWidgets('Trocar a pessoa cuidada mantém consultas e situações isoladas', (
    tester,
  ) async {
    await _pumpConsultas(tester, today: DateTime(2025, 10, 26));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ConsultasScreen)),
    );

    await _setStatus(tester, 2, 'Marcar como realizada');
    expect(_statusLabel(tester, 2), 'Realizada');

    // José: só a consulta dele, intacta.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.joseId);
    await tester.pumpAndSettle();
    expect(find.text('Dra. Maria Santos'), findsNothing);
    expect(find.text('Dr. Paulo Mendes'), findsOneWidget);
    expect(_statusLabel(tester, 101), 'Agendada');

    await tester.tap(find.byKey(const ValueKey('edit-consulta-101')));
    await tester.pumpAndSettle();
    await tester.enterText(_dialogField('Médico'), 'Dr. Paulo M. Mendes');
    await tester.ensureVisible(find.text('Salvar Alterações'));
    await tester.tap(find.text('Salvar Alterações'));
    await tester.pumpAndSettle();
    expect(find.text('Dr. Paulo M. Mendes'), findsOneWidget);

    // De volta à Maria: a mudança de situação dela continua, e a edição do
    // José não aparece.
    container
        .read(pacienteAtivoIdProvider.notifier)
        .select(PacientesMock.mariaId);
    await tester.pumpAndSettle();
    expect(_statusLabel(tester, 2), 'Realizada');
    expect(find.text('Dr. Paulo M. Mendes'), findsNothing);
    expect(find.text('Dr. Paulo Mendes'), findsNothing);
  });

  testWidgets('Tela pequena: edição e situação sem overflow', (tester) async {
    await _pumpConsultas(
      tester,
      today: DateTime(2025, 10, 25),
      size: const Size(320, 568),
    );
    await tester.tap(find.byKey(const ValueKey('edit-consulta-1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.bySemanticsLabel('Fechar'));
    await tester.pumpAndSettle();

    await _setStatus(tester, 1, 'Cancelar consulta');
    expect(find.text('Cancelar esta consulta?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FAB abre "Nova Consulta" e adicionar insere na lista', (
    tester,
  ) async {
    await _pumpConsultas(tester, today: DateTime(2026, 9, 24));
    expect(find.text('Nenhuma consulta agendada'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();

    expect(find.text('Nova Consulta'), findsOneWidget);
    for (final text in [
      'Médico',
      'Especialidade',
      'Data',
      'Horário',
      'Local',
      'Observações',
      'Nome do médico',
      'Ex: Cardiologia',
      'dd/mm/aaaa',
      '--:--',
      'Clínica ou hospital',
      'Informações adicionais...',
      'Adicionar Consulta',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }

    await tester.enterText(_dialogField('Médico'), 'Dr. João Lima');
    await tester.enterText(_dialogField('Especialidade'), 'Neurologia');
    await tester.enterText(_dialogField('Local'), 'Clínica Norte');
    await tester.enterText(_dialogField('Observações'), 'Em jejum');

    // Data: o seletor abre em hoje (24/09/2026); confirma.
    await tester.tap(find.text('dd/mm/aaaa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('24/09/2026'), findsOneWidget);

    // Horário: confirma o horário sugerido pelo seletor.
    await tester.tap(find.text('--:--'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('--:--'), findsNothing);

    await tester.ensureVisible(find.text('Adicionar Consulta'));
    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pumpAndSettle();

    expect(find.text('Nova Consulta'), findsNothing);
    expect(find.text('Dr. João Lima'), findsOneWidget);
    expect(find.text('Neurologia'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text &&
            RegExp(r'^24/09/2026 às \d{2}:\d{2}$').hasMatch(w.data ?? ''),
      ),
      findsOneWidget,
    );
    expect(find.text('Clínica Norte'), findsOneWidget);
    expect(find.text('💡 Em jejum'), findsOneWidget);

    // O formulário volta limpo na próxima abertura.
    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    expect(find.text('dd/mm/aaaa'), findsOneWidget);
    expect(find.text('Dr. João Lima'), findsOneWidget); // só o card
  });

  testWidgets('Consulta sem horário mostra só a data, sem "às"', (
    tester,
  ) async {
    await _pumpConsultas(tester, today: DateTime(2026, 9, 24));

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    await tester.enterText(_dialogField('Médico'), 'Dr. Sem Horário');
    await tester.tap(find.text('dd/mm/aaaa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Adicionar Consulta'));
    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pumpAndSettle();

    // Próximas.
    expect(find.text('24/09/2026'), findsOneWidget);
    expect(find.textContaining('às'), findsNothing);

    // Passadas: a mesma regra no card esmaecido.
    await _pumpConsultas(tester, today: DateTime(2026, 9, 25));
    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('dd/mm/aaaa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Adicionar Consulta'));
    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pumpAndSettle();
    await _openTab(tester, 'Passadas');
    expect(find.text('01/09/2026'), findsOneWidget);
    // As consultas do protótipo, com horário, continuam com "às".
    expect(find.text('25/10/2025 às 15:30'), findsOneWidget);
  });

  testWidgets('Sem data, "Adicionar Consulta" abre o seletor de data', (
    tester,
  ) async {
    await _pumpConsultas(tester, today: DateTime(2026, 9, 24));

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    await tester.enterText(_dialogField('Médico'), 'Dr. Sem Data');
    await tester.ensureVisible(find.text('Adicionar Consulta'));
    await tester.tap(find.text('Adicionar Consulta'));
    await tester.pumpAndSettle();

    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Nova Consulta'), findsOneWidget);
  });

  testWidgets('Fechar o diálogo mantém o que foi digitado', (tester) async {
    await _pumpConsultas(tester, today: DateTime(2026, 9, 24));

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    await tester.enterText(_dialogField('Médico'), 'Dra. Ana');

    await tester.tap(find.bySemanticsLabel('Fechar'));
    await tester.pumpAndSettle();
    expect(find.text('Nova Consulta'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    expect(find.text('Dra. Ana'), findsOneWidget);
  });

  testWidgets('Tela pequena: lista e diálogo sem overflow', (tester) async {
    await _pumpConsultas(
      tester,
      today: DateTime(2025, 10, 25),
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.bySemanticsLabel('Nova consulta'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('isUpcoming compara apenas o dia', () {
    final c = InMemoryConsultaRepository.seed.first; // 25/10/2025
    expect(c.isUpcoming(DateTime(2025, 10, 24)), isTrue);
    expect(c.isUpcoming(DateTime(2025, 10, 25, 23, 59)), isTrue);
    expect(c.isUpcoming(DateTime(2025, 10, 26)), isFalse);
  });

  test('Repositório em memória adiciona e remove', () async {
    final repo = InMemoryConsultaRepository();
    expect(await repo.fetchAll(), hasLength(2));
    final added = await repo.add(
      ConsultaDraft(
        doctor: 'A',
        specialty: 'B',
        date: DateTime(2026, 1, 1),
        time: '',
        location: 'C',
        notes: '',
      ),
    );
    expect(added.notes, isNull);
    expect(await repo.fetchAll(), hasLength(3));
    await repo.delete(added.id);
    expect(await repo.fetchAll(), hasLength(2));
  });

  test('Repositório em memória edita e muda a situação', () async {
    final repo = InMemoryConsultaRepository();
    final cancelled = await repo.setStatus(2, ConsultaStatus.cancelada);
    expect(cancelled.status, ConsultaStatus.cancelada);
    expect(cancelled.doctor, 'Dra. Maria Santos');

    final edited = await repo.update(
      2,
      ConsultaDraft(
        doctor: 'Outra',
        specialty: 'Geriatria',
        date: DateTime(2025, 11, 3),
        time: '',
        location: 'X',
        notes: '',
      ),
    );
    // Editar os campos do formulário preserva id e situação.
    expect(edited.id, 2);
    expect(edited.status, ConsultaStatus.cancelada);
    expect(edited.notes, isNull);
    expect(edited.time, '');
    final all = await repo.fetchAll();
    expect(all.map((c) => c.id), [1, 2]); // mesma posição
    expect(all.last.doctor, 'Outra');

    expect(
      () => repo.update(
        999,
        ConsultaDraft(
          doctor: '',
          specialty: '',
          date: DateTime(2025),
          time: '',
          location: '',
          notes: '',
        ),
      ),
      throwsStateError,
    );
  });
}
