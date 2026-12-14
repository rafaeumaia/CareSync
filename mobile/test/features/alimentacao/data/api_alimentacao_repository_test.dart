import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:caresync/core/api/api_client.dart';
import 'package:caresync/core/api/api_exception.dart';
import 'package:caresync/core/storage/token_storage.dart';
import 'package:caresync/features/alimentacao/data/alimentacao_repository.dart';
import 'package:caresync/features/alimentacao/domain/alimentacao_hoje.dart';
import 'package:caresync/features/alimentacao/domain/refeicao.dart';

import '../../../helpers/fake_http.dart';

const _mariaId = '3f1c2b8e-1d8a-4a55-9c4e-2b7d9f0a1c23';
const _base = 'care-recipients/$_mariaId/nutrition/';

const _author = {'id': 'u1', 'full_name': 'Ana'};

Map<String, dynamic> _planItem({
  int id = 1,
  String mealType = 'cafe_da_manha',
  String name = 'Café da manhã',
  String? time = '07:00',
  String description = 'Leite + pão integral + fruta',
  int position = 0,
}) => {
  'id': id,
  'meal_type': mealType,
  'name': name,
  'time': time,
  'description': description,
  'position': position,
  'is_active': true,
  'created_by': _author,
  'created_at': '2026-12-01T09:00:00-03:00',
  'updated_at': '2026-12-01T09:00:00-03:00',
};

Map<String, dynamic> _foodRecord({
  int id = 10,
  int? mealPlanItem = 1,
  String date = '2026-12-01',
  String? time = '07:00',
  String mealType = 'cafe_da_manha',
  String name = 'Café da manhã',
  String description = 'Leite + pão integral + fruta',
}) => {
  'id': id,
  'meal_plan_item': mealPlanItem,
  'date': date,
  'time': time,
  'meal_type': mealType,
  'name': name,
  'description': description,
  'recorded_by': _author,
  'created_at': '2026-12-01T09:00:00-03:00',
  'updated_at': '2026-12-01T09:00:00-03:00',
};

Map<String, dynamic> _water({int id = 5, int amount = 200}) => {
  'id': id,
  'amount_ml': amount,
  'recorded_at': '2026-12-01T10:15:00-03:00',
  'recorded_by': _author,
  'created_at': '2026-12-01T10:15:00-03:00',
  'updated_at': '2026-12-01T10:15:00-03:00',
};

Map<String, dynamic> _today({
  int goal = 2000,
  List<int> water = const [500, 400, 300],
  int? consumed,
  int? remaining,
  int? percent,
}) {
  final int total = consumed ?? water.fold<int>(0, (s, v) => s + v);
  return {
    'date': '2026-12-01',
    'meals': [
      {
        'plan_item': _planItem(),
        'completed': true,
        'food_record': _foodRecord(),
      },
      {
        'plan_item': _planItem(
          id: 2,
          mealType: 'almoco',
          name: 'Almoço',
          time: null,
          description: '',
          position: 1,
        ),
        'completed': false,
        'food_record': null,
      },
    ],
    'other_food_records': [
      _foodRecord(
        id: 11,
        mealPlanItem: null,
        time: null,
        mealType: '',
        name: 'Lanche da tarde',
        description: '',
      ),
    ],
    'hydration': {
      'goal_ml': goal,
      'consumed_ml': total,
      'remaining_ml': remaining ?? (goal - total < 0 ? 0 : goal - total),
      'progress_percent': percent ?? 60,
      'records': [
        for (final (i, ml) in water.indexed) _water(id: i + 1, amount: ml),
      ],
    },
  };
}

({ApiAlimentacaoRepository repository, FakeHttpAdapter http}) _setup(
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
  return (repository: ApiAlimentacaoRepository(client), http: http);
}

Map<String, dynamic> _body(RequestOptions request) =>
    (request.data is String ? jsonDecode(request.data as String) : request.data)
        as Map<String, dynamic>;

void main() {
  group('nutrition/today', () {
    test('GET today: refeições planejadas, completed, outras e água', () async {
      final s = _setup((_) async => jsonResponse(200, _today()));
      final hoje = await s.repository.today(_mariaId);

      final request = s.http.requests.single;
      expect(request.method, 'GET');
      expect(request.path, '${_base}today/');
      expect(hoje.date, DateTime(2026, 12, 1));

      final [cafe, almoco] = hoje.refeicoes;
      expect(cafe.id, 1);
      expect(cafe.tipo, TipoRefeicao.cafeDaManha);
      expect(cafe.time, '07:00');
      expect(cafe.completed, isTrue);
      expect(cafe.registro!.id, 10);
      expect(cafe.registro!.mealPlanItemId, 1);
      expect(almoco.completed, isFalse);
      expect(almoco.time, ''); // plano sem horário
      expect(almoco.registro, isNull);

      final avulsa = hoje.outrosRegistros.single;
      expect(avulsa.name, 'Lanche da tarde');
      expect(avulsa.mealPlanItemId, isNull);
      expect(avulsa.tipo, isNull); // `meal_type` vazio
      expect(avulsa.time, '');
    });

    test('hidratação: meta, total, restante e percentual da API', () async {
      final s = _setup((_) async => jsonResponse(200, _today()));
      final h = (await s.repository.today(_mariaId)).hidratacao;
      expect(h.goalMl, 2000);
      expect(h.consumedMl, 1200);
      expect(h.remainingMl, 800);
      expect(h.progressPercent, 60);
      expect(h.progress, closeTo(0.6, 1e-9));
      expect(h.registros.map((r) => r.amountMl), [500, 400, 300]);
      expect(h.registros.map((r) => r.id), [1, 2, 3]);
      expect(
        h.registros.first.recordedAt.toUtc(),
        DateTime.utc(2026, 12, 1, 13, 15),
      );
    });

    test('acima da meta: total real, restante 0 e 100%', () async {
      final s = _setup(
        (_) async => jsonResponse(
          200,
          _today(water: [2000, 600], remaining: 0, percent: 100),
        ),
      );
      final h = (await s.repository.today(_mariaId)).hidratacao;
      expect(h.consumedMl, 2600);
      expect(h.remainingMl, 0);
      expect(h.progressPercent, 100);
      expect(h.progress, 1);
    });

    test('pessoa sem dados: listas vazias', () async {
      final s = _setup(
        (_) async => jsonResponse(200, {
          'date': '2026-12-01',
          'meals': <Object>[],
          'other_food_records': <Object>[],
          'hydration': {
            'goal_ml': 2000,
            'consumed_ml': 0,
            'remaining_ml': 2000,
            'progress_percent': 0,
            'records': <Object>[],
          },
        }),
      );
      final hoje = await s.repository.today(_mariaId);
      expect(hoje.refeicoes, isEmpty);
      expect(hoje.outrosRegistros, isEmpty);
      expect(hoje.hidratacao.consumedMl, 0);
    });

    test('contrato inválido (tipo desconhecido, completed incoerente)', () {
      final json = _today();
      (json['meals'] as List)[0]['plan_item']['meal_type'] = 'ceia';
      expect(
        () => AlimentacaoHoje.fromJson(json),
        throwsA(isA<FormatException>()),
      );
      final incoerente = _today();
      (incoerente['meals'] as List)[1]['completed'] = true;
      expect(
        () => AlimentacaoHoje.fromJson(incoerente),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Plano e histórico', () {
    test('GET meal-plan (ativos por padrão)', () async {
      final s = _setup(
        (_) async => jsonResponse(200, [
          _planItem(),
          _planItem(id: 2, mealType: 'jantar', name: 'Jantar', position: 1),
        ]),
      );
      final plano = await s.repository.listMealPlan(_mariaId);
      final request = s.http.requests.single;
      expect(request.path, '${_base}meal-plan/');
      expect(request.queryParameters, {'active': 'true'});
      expect(plano.map((i) => i.tipo), [
        TipoRefeicao.cafeDaManha,
        TipoRefeicao.jantar,
      ]);
      expect(plano.last.position, 1);

      await s.repository.listMealPlan(_mariaId, active: false);
      expect(s.http.requests.last.queryParameters, {'active': 'false'});
    });

    test('GET food-records com date, from e to (dias)', () async {
      final s = _setup((_) async => jsonResponse(200, [_foodRecord()]));
      final list = await s.repository.listFoodRecords(
        _mariaId,
        from: DateTime(2026, 11, 30, 15),
        to: DateTime(2026, 12, 1),
      );
      expect(s.http.requests.single.path, '${_base}food-records/');
      expect(s.http.requests.single.queryParameters, {
        'from': '2026-11-30',
        'to': '2026-12-01',
      });
      expect(list.single.date, DateTime(2026, 12, 1));

      await s.repository.listFoodRecords(_mariaId, date: DateTime(2026, 12, 1));
      expect(s.http.requests.last.queryParameters, {'date': '2026-12-01'});
    });
  });

  group('Escrita', () {
    test('Confirmar refeição: POST food-records com meal_plan_item', () async {
      final s = _setup((_) async => jsonResponse(201, _foodRecord(id: 12)));
      final registro = await s.repository.confirmMeal(_mariaId, 1);
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '${_base}food-records/');
      expect(_body(request), {'meal_plan_item': 1});
      expect(registro.id, 12);
      expect(registro.mealPlanItemId, 1);
    });

    test('Confirmar de novo: 200 com o registro existente', () async {
      final s = _setup((_) async => jsonResponse(200, _foodRecord()));
      final registro = await s.repository.confirmMeal(_mariaId, 1);
      expect(registro.id, 10);
    });

    test(
      'Refeição avulsa: POST só com os campos preenchidos, sem dia',
      () async {
        final s = _setup(
          (_) async => jsonResponse(
            201,
            _foodRecord(id: 20, mealPlanItem: null, mealType: '', name: 'Ceia'),
          ),
        );
        await s.repository.createFoodRecord(
          _mariaId,
          const RefeicaoAvulsaDraft(name: 'Ceia', time: '21:30'),
        );
        expect(_body(s.http.requests.single), {
          'name': 'Ceia',
          'time': '21:30',
        });

        await s.repository.createFoodRecord(
          _mariaId,
          const RefeicaoAvulsaDraft(name: 'Ceia', description: 'Chá'),
        );
        expect(_body(s.http.requests.last), {
          'name': 'Ceia',
          'description': 'Chá',
        });
      },
    );

    test('Água: POST hydration com amount_ml; o id volta', () async {
      final s = _setup((_) async => jsonResponse(201, _water(id: 77)));
      final registro = await s.repository.addHydration(_mariaId, 200);
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '${_base}hydration/');
      expect(_body(request), {'amount_ml': 200});
      expect(registro.id, 77);
      expect(registro.amountMl, 200);
    });

    test('Desfazer: DELETE exatamente no registro', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.deleteHydration(_mariaId, 77);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, '${_base}hydration/77/');
    });

    test('Desfazer refeição: DELETE exatamente no registro', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.deleteFoodRecord(_mariaId, 10);
      final request = s.http.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, '${_base}food-records/10/');
    });

    test('Corrigir refeição: PATCH só com os campos enviados', () async {
      final s = _setup((_) async => jsonResponse(200, _foodRecord(id: 11)));
      final registro = await s.repository.updateFoodRecord(_mariaId, 11, {
        'name': 'Chá',
        'time': null,
      });
      final request = s.http.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, '${_base}food-records/11/');
      expect(_body(request), {'name': 'Chá', 'time': null});
      expect(registro.id, 11);
    });
  });

  group('Plano alimentar (CRUD)', () {
    test('criar: POST meal-plan com os campos de MealPlanItem', () async {
      final s = _setup(
        (_) async => jsonResponse(
          201,
          _planItem(id: 9, mealType: 'jantar', name: 'Jantar', position: 4),
        ),
      );
      final item = await s.repository.createMealPlanItem(
        _mariaId,
        const ItemPlanoDraft(
          tipo: TipoRefeicao.jantar,
          name: 'Jantar',
          time: '19:00',
          description: 'Sopa',
        ),
      );
      final request = s.http.requests.single;
      expect(request.method, 'POST');
      expect(request.path, '${_base}meal-plan/');
      expect(_body(request), {
        'meal_type': 'jantar',
        'name': 'Jantar',
        'time': '19:00',
        'description': 'Sopa',
      });
      expect(item.id, 9);
      expect(item.position, 4);
    });

    test('criar sem horário envia time null', () async {
      final s = _setup((_) async => jsonResponse(201, _planItem(time: null)));
      await s.repository.createMealPlanItem(
        _mariaId,
        const ItemPlanoDraft(tipo: TipoRefeicao.lanche, name: 'Lanche'),
      );
      expect(_body(s.http.requests.single)['time'], isNull);
    });

    test(
      'editar: PATCH só com o que mudou (horário pode ser removido)',
      () async {
        final s = _setup((_) async => jsonResponse(200, _planItem()));
        final original = ItemPlanoAlimentar.fromJson(_planItem());
        final fields = const ItemPlanoDraft(
          tipo: TipoRefeicao.cafeDaManha,
          name: 'Café reforçado',
          description: 'Leite + pão integral + fruta',
        ).patchFrom(original);
        expect(fields, {'name': 'Café reforçado', 'time': null});

        await s.repository.updateMealPlanItem(_mariaId, 1, fields);
        final request = s.http.requests.single;
        expect(request.method, 'PATCH');
        expect(request.path, '${_base}meal-plan/1/');
        expect(_body(request), {'name': 'Café reforçado', 'time': null});

        expect(
          const ItemPlanoDraft(
            tipo: TipoRefeicao.cafeDaManha,
            name: 'Café da manhã',
            time: '07:00',
            description: 'Leite + pão integral + fruta',
          ).patchFrom(original),
          isEmpty,
        );
      },
    );

    test('remover: DELETE no item', () async {
      final s = _setup((_) async => ResponseBody.fromString('', 204));
      await s.repository.deleteMealPlanItem(_mariaId, 3);
      expect(s.http.requests.single.method, 'DELETE');
      expect(s.http.requests.single.path, '${_base}meal-plan/3/');
    });

    test('400 por campo, 404 e 409 no plano', () async {
      await expectLater(
        _setup(
          (_) async => jsonResponse(400, {
            'meal_type': ['"ceia" não é um escolha válido.'],
          }),
        ).repository.createMealPlanItem(
          _mariaId,
          const ItemPlanoDraft(tipo: TipoRefeicao.lanche, name: 'X'),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.firstFor('meal_type'),
            'meal_type',
            isNotNull,
          ),
        ),
      );
      await expectLater(
        _setup((_) async => jsonResponse(404, {'detail': 'Não encontrado.'}))
            .repository
            .updateMealPlanItem(_mariaId, 1, {'name': 'X'}),
        throwsA(isA<NotFoundException>()),
      );
      await expectLater(
        _setup(
          (_) async => jsonResponse(409, {
            'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
          }),
        ).repository.deleteMealPlanItem(_mariaId, 1),
        throwsA(isA<ConflictException>()),
      );
    });
  });

  group('Erros', () {
    test('400 por campo vira ValidationException', () async {
      final s = _setup(
        (_) async => jsonResponse(400, {
          'name': ['Informe o nome da refeição.'],
        }),
      );
      await expectLater(
        s.repository.createFoodRecord(
          _mariaId,
          const RefeicaoAvulsaDraft(name: ' '),
        ),
        throwsA(
          isA<ValidationException>().having(
            (e) => e.firstFor('name'),
            'name',
            'Informe o nome da refeição.',
          ),
        ),
      );
    });

    test('404 (registro removido por outro cuidador)', () async {
      final s = _setup(
        (_) async => jsonResponse(404, {'detail': 'Não encontrado.'}),
      );
      await expectLater(
        s.repository.deleteHydration(_mariaId, 77),
        throwsA(isA<NotFoundException>()),
      );
    });

    test('409 (pessoa arquivada) com a mensagem do servidor', () async {
      final s = _setup(
        (_) async => jsonResponse(409, {
          'detail': 'Pessoa cuidada arquivada não pode ser alterada.',
        }),
      );
      await expectLater(
        s.repository.addHydration(_mariaId, 200),
        throwsA(
          isA<ConflictException>().having(
            userMessageFor,
            'mensagem',
            'Pessoa cuidada arquivada não pode ser alterada.',
          ),
        ),
      );
    });

    test('5xx, sem rede e timeout', () async {
      await expectLater(
        _setup((_) async => jsonResponse(500)).repository.today(_mariaId),
        throwsA(isA<ServerException>()),
      );
      await expectLater(
        _setup((r) async => offline(r)).repository.today(_mariaId),
        throwsA(isA<NetworkException>()),
      );
      await expectLater(
        _setup(
          (r) async => throw DioException(
            requestOptions: r,
            type: DioExceptionType.receiveTimeout,
          ),
        ).repository.today(_mariaId),
        throwsA(isA<TimeoutApiException>()),
      );
    });
  });
}
