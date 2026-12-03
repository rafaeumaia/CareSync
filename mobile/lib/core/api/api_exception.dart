import 'package:dio/dio.dart';

/// Erro de API já traduzido para o app: as telas tratam estes tipos, nunca
/// `DioException` ou texto técnico. [message] é sempre apropriada para o
/// usuário.
sealed class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';

  /// Traduz um erro do Dio. Mensagens do servidor (`detail`) só são usadas
  /// quando são texto para o usuário (o backend as escreve em português).
  static ApiException fromDio(DioException error) {
    if (error.error case final ApiException apiError) return apiError;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const TimeoutApiException();
      case DioExceptionType.connectionError:
        return const NetworkException();
      case DioExceptionType.cancel:
        return const UnknownApiException();
      case DioExceptionType.badCertificate:
        // Certificado inválido nunca é aceito; tratado como falha de rede.
        return const NetworkException();
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }
    final response = error.response;
    if (response == null) return const NetworkException();
    final data = response.data;
    final detail = data is Map && data['detail'] is String
        ? data['detail'] as String
        : null;
    return switch (response.statusCode ?? 0) {
      400 => ValidationException.fromBody(data),
      401 => UnauthorizedException(detail ?? UnauthorizedException.fallback),
      403 => ForbiddenException(detail ?? ForbiddenException.fallback),
      404 => const NotFoundException(),
      409 => ConflictException(detail ?? ConflictException.fallback),
      429 => const ThrottledException(),
      >= 500 => const ServerException(),
      _ => const UnknownApiException(),
    };
  }
}

/// Sem conexão (ou servidor inalcançável).
final class NetworkException extends ApiException {
  const NetworkException()
    : super(
        'Sem conexão com o servidor. Verifique a internet e tente novamente.',
      );
}

final class TimeoutApiException extends ApiException {
  const TimeoutApiException()
    : super('O servidor demorou para responder. Tente novamente.');
}

/// 400: dados inválidos. [fieldErrors] traz as mensagens por campo da API
/// (ex.: `{'email': ['Este e-mail já está cadastrado.']}`), para cada
/// formulário mostrar no campo certo; [nonFieldErrors], as gerais.
final class ValidationException extends ApiException {
  const ValidationException({
    this.fieldErrors = const {},
    this.nonFieldErrors = const [],
  }) : super('Verifique os dados informados.');

  factory ValidationException.fromBody(Object? body) {
    final fields = <String, List<String>>{};
    final general = <String>[];
    if (body is Map) {
      for (final entry in body.entries) {
        final messages = _messages(entry.value);
        if (messages.isEmpty) continue;
        final key = '${entry.key}';
        if (key == 'non_field_errors' || key == 'detail') {
          general.addAll(messages);
        } else {
          fields[key] = messages;
        }
      }
    } else if (body is List) {
      general.addAll(_messages(body));
    }
    return ValidationException(fieldErrors: fields, nonFieldErrors: general);
  }

  final Map<String, List<String>> fieldErrors;
  final List<String> nonFieldErrors;

  /// Primeira mensagem do campo [field], se houver.
  String? firstFor(String field) => fieldErrors[field]?.firstOrNull;

  static List<String> _messages(Object? value) => switch (value) {
    final String text => [text],
    final List<Object?> list => [for (final item in list) ..._messages(item)],
    _ => const [],
  };
}

/// 401: credenciais inválidas (login) ou sessão expirada.
final class UnauthorizedException extends ApiException {
  const UnauthorizedException([super.message = fallback]);

  static const fallback = 'Sua sessão expirou. Entre novamente.';
}

/// A sessão terminou (refresh recusado ou ausente): o app volta ao login.
final class SessionExpiredException extends UnauthorizedException {
  const SessionExpiredException() : super(UnauthorizedException.fallback);
}

final class ForbiddenException extends ApiException {
  const ForbiddenException([super.message = fallback]);

  static const fallback = 'Você não tem permissão para fazer isso.';
}

final class NotFoundException extends ApiException {
  const NotFoundException() : super('Não encontrado.');
}

final class ConflictException extends ApiException {
  const ConflictException([super.message = fallback]);

  static const fallback =
      'Não foi possível concluir: o registro mudou ou não pode ser alterado.';
}

final class ThrottledException extends ApiException {
  const ThrottledException()
    : super('Muitas tentativas. Aguarde um pouco e tente novamente.');
}

final class ServerException extends ApiException {
  const ServerException()
    : super('O servidor teve um problema. Tente novamente em instantes.');
}

final class UnknownApiException extends ApiException {
  const UnknownApiException() : super('Algo deu errado. Tente novamente.');
}

/// Mensagem para o usuário de qualquer erro, nunca texto técnico. [notFound]
/// substitui a mensagem genérica do 404 (ex.: "Esta pessoa não está mais
/// disponível.").
String userMessageFor(Object error, {String? notFound}) => switch (error) {
  NotFoundException() when notFound != null => notFound,
  ValidationException(nonFieldErrors: [final first, ...]) => first,
  ApiException(:final message) => message,
  _ => const UnknownApiException().message,
};

/// Erros de um envio prontos para um formulário: [fields] liga cada campo da
/// API ao campo do formulário (`{'full_name': 'name'}`). Erros de campos
/// sem lugar no formulário, gerais ou de rede vão para `general`.
({Map<String, String> fields, String? general}) formErrorsFor(
  Object error,
  Map<String, String> fields, {
  String? notFound,
}) {
  if (error is! ValidationException) {
    return (
      fields: const {},
      general: userMessageFor(error, notFound: notFound),
    );
  }
  final mapped = <String, String>{};
  String? unplaced;
  for (final MapEntry(key: apiField, value: messages)
      in error.fieldErrors.entries) {
    if (messages.isEmpty) continue;
    final formField = fields[apiField];
    if (formField != null) {
      mapped[formField] ??= messages.first;
    } else {
      unplaced ??= messages.first;
    }
  }
  final general = error.nonFieldErrors.isNotEmpty
      ? error.nonFieldErrors.first
      : unplaced ?? (mapped.isEmpty ? error.message : null);
  return (fields: mapped, general: general);
}
