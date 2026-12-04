import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/session/current_user.dart';
import 'package:caresync/core/storage/active_care_recipient_store.dart';
import 'package:caresync/features/auth/state/auth_providers.dart';
import 'package:caresync/features/pacientes/domain/paciente.dart';
import 'package:caresync/features/pacientes/state/pacientes_providers.dart';

import '../../../helpers/fake_auth_repository.dart';
import '../../../helpers/fake_paciente_repository.dart';
import '../../../helpers/fake_session.dart';
import '../../../helpers/pacientes_mock.dart';

const _maria = PacientesMock.mariaId;
const _jose = PacientesMock.joseId;

const _ana = CurrentUser(
  id: 'conta-ana',
  name: 'Ana',
  email: 'ana@example.com',
  tipo: TipoUsuario.familiar,
);
const _bruno = CurrentUser(
  id: 'conta-bruno',
  name: 'Bruno',
  email: 'bruno@example.com',
  tipo: TipoUsuario.profissional,
);

/// Conta [testUser] logada, com [repository] no lugar da API e a
/// preferência em [store].
Future<ProviderContainer> _container({
  FakePacienteRepository? repository,
  InMemoryActiveCareRecipientStore? store,
}) async {
  final container = ProviderContainer(
    overrides: [...signedIn(testUser, repository, store)],
  );
  addTearDown(container.dispose);
  await container.read(pacientesProvider.future);
  return container;
}

String? _active(ProviderContainer c) => c.read(pacienteAtivoIdProvider);

void main() {
  group('Pessoa ativa', () {
    test('19 primeira carga escolhe a primeira pessoa da lista', () async {
      final c = await _container();
      expect(_active(c), _maria);
      expect(c.read(pacienteAtivoProvider)!.name, 'Maria da Silva Santos');
    });

    test('20 restaura o UUID salvo para a conta', () async {
      final store = InMemoryActiveCareRecipientStore({testUser.id: _jose});
      final c = await _container(store: store);
      expect(_active(c), _jose);
    });

    test(
      '21 UUID salvo que não está mais na lista: a primeira pessoa',
      () async {
        final store = InMemoryActiveCareRecipientStore({
          testUser.id: 'pessoa-arquivada-ou-sem-vinculo',
        });
        final c = await _container(store: store);
        expect(_active(c), _maria);
      },
    );

    test('22 trocar de pessoa salva o UUID da conta', () async {
      final store = InMemoryActiveCareRecipientStore();
      final c = await _container(store: store);
      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      expect(_active(c), _jose);
      await pumpEventQueue();
      expect(store.values, {testUser.id: _jose});
    });

    test('23 conta sem pessoas cuidadas: nenhuma ativa', () async {
      final c = await _container(repository: FakePacienteRepository());
      expect(c.read(pacientesProvider).value, isEmpty);
      expect(_active(c), isNull);
      expect(c.read(pacienteAtivoProvider), isNull);
    });

    test(
      'escolher uma pessoa que não está na lista não a torna ativa',
      () async {
        final c = await _container();
        c.read(pacienteAtivoIdProvider.notifier).select('inexistente');
        expect(_active(c), _maria);
      },
    );

    test('preferência ilegível: começa pela primeira pessoa', () async {
      final c = await _container(store: _BrokenStore());
      expect(_active(c), _maria);
      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      await pumpEventQueue();
      expect(_active(c), _jose);
    });
  });

  group('Lista', () {
    test('7 carregando, depois os dados', () async {
      final repository = FakePacienteRepository.demo();
      final gate = Completer<void>();
      repository.onList = () => gate.future;
      final container = ProviderContainer(
        overrides: [...signedIn(testUser, repository)],
      );
      addTearDown(container.dispose);
      container.listen(pacientesProvider, (_, _) {});
      expect(container.read(pacientesProvider).isLoading, isTrue);
      expect(_active(container), isNull);
      gate.complete();
      await container.read(pacientesProvider.future);
      expect(_active(container), _maria);
    });

    test('erro e "Tentar novamente" recarrega', () async {
      final repository = FakePacienteRepository.demo()
        ..onList = () async => throw const NetworkException();
      final container = ProviderContainer(
        overrides: [...signedIn(testUser, repository)],
      );
      addTearDown(container.dispose);
      container.listen(pacientesProvider, (_, _) {});
      await expectLater(
        container.read(pacientesProvider.future),
        throwsA(isA<NetworkException>()),
      );
      expect(_active(container), isNull);

      repository.onList = null;
      container.read(pacientesProvider.notifier).reload();
      expect(await container.read(pacientesProvider.future), hasLength(2));
      expect(repository.calls.where((c) => c == 'list'), hasLength(2));
    });

    test('sem sessão: lista vazia e nada é pedido à API', () async {
      final repository = FakePacienteRepository.demo();
      final container = ProviderContainer(
        overrides: [
          signedOut,
          ...demoPacientes(repository: repository),
        ],
      );
      addTearDown(container.dispose);
      expect(await container.read(pacientesProvider.future), isEmpty);
      expect(repository.calls, isEmpty);
    });
  });

  group('Cadastro e edição', () {
    test('9 cadastrar acrescenta à lista e pode virar a ativa', () async {
      final c = await _container();
      final nova = await c
          .read(pacientesProvider.notifier)
          .add(PacienteDraft(name: 'Helena', birthDate: DateTime(1950, 5, 1)));
      expect(c.read(pacientesProvider).value!.map((p) => p.id), [
        _maria,
        _jose,
        nova.id,
      ]);
      c.read(pacienteAtivoIdProvider.notifier).select(nova.id);
      expect(c.read(pacienteAtivoProvider)!.name, 'Helena');
    });

    test('cadastro que termina depois do fim da sessão não entra na lista '
        'da sessão seguinte', () async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onCreate = () => gate.future;
      final c = await _container(repository: repository);
      final pending = c
          .read(pacientesProvider.notifier)
          .add(PacienteDraft(name: 'Helena', birthDate: DateTime(1950, 5, 1)));
      await c.read(authControllerProvider.notifier).logout();
      expect(await c.read(pacientesProvider.future), isEmpty);

      gate.complete();
      await pending;
      expect(c.read(pacientesProvider).value, isEmpty);
    });

    test('contato salvo depois do fim da sessão não entra na lista', () async {
      final gate = Completer<void>();
      final repository = FakePacienteRepository.demo()
        ..onContactWrite = () => gate.future;
      final c = await _container(repository: repository);
      final contatos = contatosEmergenciaProvider(_maria);
      final sub = c.listen(contatos, (_, _) {});
      addTearDown(sub.close);
      final before = await c.read(contatos.future);
      final pending = c
          .read(contatos.notifier)
          .add(
            const ContatoEmergenciaDraft(
              name: 'Novo',
              relationship: 'Filho',
              phone: '11987654321',
            ),
          );
      await c.read(authControllerProvider.notifier).logout();
      gate.complete();
      await pending;
      expect(
        c.read(contatos).value?.map((x) => x.name),
        isNot(contains('Novo')),
      );
      expect(before, isNotEmpty);
    });

    test('cadastro com erro não muda a lista', () async {
      final repository = FakePacienteRepository.demo()
        ..onCreate = () async => throw const ValidationException(
          fieldErrors: {
            'full_name': ['Informe o nome.'],
          },
        );
      final c = await _container(repository: repository);
      await expectLater(
        c
            .read(pacientesProvider.notifier)
            .add(PacienteDraft(name: ' ', birthDate: DateTime(1950))),
        throwsA(isA<ValidationException>()),
      );
      expect(c.read(pacientesProvider).value, hasLength(2));
    });

    test('13 editar atualiza a pessoa na lista', () async {
      final c = await _container();
      await c
          .read(pacientesProvider.notifier)
          .save(
            _maria,
            const PacienteUpdate(
              name: 'Maria S. Santos',
              birthDate: null,
              address: 'Rua Nova, 1',
              observations: '',
            ),
          );
      expect(c.read(pacienteAtivoProvider)!.name, 'Maria S. Santos');
      expect(c.read(pacienteAtivoProvider)!.address, 'Rua Nova, 1');
    });

    test('14 erro na edição preserva os dados anteriores', () async {
      final repository = FakePacienteRepository.demo()
        ..onUpdate = () async => throw const ConflictException();
      final c = await _container(repository: repository);
      await expectLater(
        c
            .read(pacientesProvider.notifier)
            .save(
              _maria,
              const PacienteUpdate(
                name: 'Outro nome',
                birthDate: null,
                address: '',
                observations: '',
              ),
            ),
        throwsA(isA<ConflictException>()),
      );
      expect(c.read(pacienteAtivoProvider)!.name, 'Maria da Silva Santos');
    });
  });

  group('Arquivar', () {
    test('16-17 sai da lista; a ativa arquivada dá lugar a outra', () async {
      final store = InMemoryActiveCareRecipientStore();
      final c = await _container(store: store);
      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      await c.read(pacientesProvider.notifier).archive(_jose);
      expect(c.read(pacientesProvider).value!.map((p) => p.id), [_maria]);
      expect(_active(c), _maria);
    });

    test('arquivar outra pessoa mantém a ativa', () async {
      final c = await _container();
      await c.read(pacientesProvider.notifier).archive(_jose);
      expect(_active(c), _maria);
    });

    test('18 arquivar a última pessoa: nenhuma ativa', () async {
      final repository = FakePacienteRepository(pacientes: [demoMaria]);
      final c = await _container(repository: repository);
      await c.read(pacientesProvider.notifier).archive(_maria);
      expect(c.read(pacientesProvider).value, isEmpty);
      expect(_active(c), isNull);
    });

    test('erro ao arquivar mantém a lista', () async {
      final repository = FakePacienteRepository.demo()
        ..onArchive = () async => throw const ForbiddenException();
      final c = await _container(repository: repository);
      await expectLater(
        c.read(pacientesProvider.notifier).archive(_maria),
        throwsA(isA<ForbiddenException>()),
      );
      expect(c.read(pacientesProvider).value, hasLength(2));
      expect(_active(c), _maria);
    });
  });

  group('Contatos de emergência', () {
    test('26-29 listar, adicionar, editar e excluir', () async {
      final c = await _container();
      final provider = contatosEmergenciaProvider(_maria);
      c.listen(provider, (_, _) {});
      expect((await c.read(provider.future)).map((x) => x.displayName), [
        'João Silva (Filho)',
        'Ana Santos (Filha)',
      ]);
      final notifier = c.read(provider.notifier);

      await notifier.add(
        const ContatoEmergenciaDraft(
          name: 'Pedro',
          relationship: 'Vizinho',
          phone: '1133334444',
        ),
      );
      final pedro = c.read(provider).value!.last;
      expect(pedro.displayName, 'Pedro (Vizinho)');

      await notifier.save(
        pedro.id,
        const ContatoEmergenciaDraft(
          name: 'Pedro Alves',
          relationship: 'Vizinho',
          phone: '11999990000',
        ),
      );
      expect(c.read(provider).value!.last.formattedPhone, '(11) 99999-0000');
      expect(c.read(provider).value!.map((x) => x.id), [1, 2, pedro.id]);

      await notifier.delete(1);
      expect(c.read(provider).value!.map((x) => x.id), [2, pedro.id]);
    });

    test('30 os contatos de uma pessoa nunca aparecem na outra', () async {
      final c = await _container();
      c.listen(contatosEmergenciaProvider(_maria), (_, _) {});
      c.listen(contatosEmergenciaProvider(_jose), (_, _) {});
      await c
          .read(contatosEmergenciaProvider(_jose).notifier)
          .add(
            const ContatoEmergenciaDraft(
              name: 'Só do José',
              relationship: '',
              phone: '21911112222',
            ),
          );
      final maria = await c.read(contatosEmergenciaProvider(_maria).future);
      final jose = await c.read(contatosEmergenciaProvider(_jose).future);
      expect(maria.map((x) => x.name), isNot(contains('Só do José')));
      expect(jose.map((x) => x.name), ['Carla Lima', 'Só do José']);
    });

    test('31 404 ao excluir: erro e lista mantida', () async {
      final c = await _container();
      final provider = contatosEmergenciaProvider(_maria);
      c.listen(provider, (_, _) {});
      await c.read(provider.future);
      await expectLater(
        c.read(provider.notifier).delete(999),
        throwsA(isA<NotFoundException>()),
      );
      expect(c.read(provider).value, hasLength(2));
    });
  });

  group('Logout e troca de conta', () {
    ProviderContainer accounts(
      FakeAuthRepository auth,
      InMemoryActiveCareRecipientStore store,
    ) {
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          ...demoPacientes(store: store),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('24 logout apaga a escolha salva da conta', () async {
      final store = InMemoryActiveCareRecipientStore();
      final auth = FakeAuthRepository(user: _ana);
      final c = accounts(auth, store);
      c.read(authControllerProvider);
      await pumpEventQueue();
      await c
          .read(authControllerProvider.notifier)
          .login(email: 'ana@example.com', password: 'x');
      await c.read(pacientesProvider.future);
      c.read(pacienteAtivoIdProvider.notifier).select(_jose);
      await pumpEventQueue();
      expect(store.values, {_ana.id: _jose});

      await c.read(authControllerProvider.notifier).logout();
      expect(store.values, isEmpty);
      expect(_active(c), isNull);
      expect(await c.read(pacientesProvider.future), isEmpty);
    });

    test(
      '25 a conta B não reutiliza a escolha nem a lista da conta A',
      () async {
        final store = InMemoryActiveCareRecipientStore({
          // Escolha antiga da Ana que o logout não chegou a apagar.
          _ana.id: _jose,
        });
        final auth = FakeAuthRepository(user: _ana);
        final c = accounts(auth, store);
        c.read(authControllerProvider);
        await pumpEventQueue();
        final controller = c.read(authControllerProvider.notifier);

        await controller.login(email: 'ana@example.com', password: 'x');
        await c.read(pacientesProvider.future);
        expect(_active(c), _jose);

        await controller.logout();
        auth.user = _bruno;
        await controller.login(email: 'bruno@example.com', password: 'y');
        expect(_active(c), isNull, reason: 'nada da Ana enquanto carrega');
        await c.read(pacientesProvider.future);
        expect(_active(c), _maria);
        expect(store.values.containsKey(_bruno.id), isFalse);
      },
    );
  });
}

/// Preferência que falha ao ler e ao gravar.
class _BrokenStore extends InMemoryActiveCareRecipientStore {
  @override
  String? read(String accountId) => throw StateError('prefs');

  @override
  Future<void> write(String accountId, String careRecipientId) async =>
      throw StateError('prefs');
}
