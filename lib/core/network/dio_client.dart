import 'package:dio/dio.dart';

class ApiConfig {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://dummyjson.com',
  );
}

class RemoteDataSourceException implements Exception {
  const RemoteDataSourceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class DioClient {
  DioClient({Dio? dio}) : dio = dio ?? Dio() {
    this.dio.options = BaseOptions(
      baseUrl: ApiConfig.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      headers: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
      responseType: ResponseType.json,
      contentType: Headers.jsonContentType,
    );
  }

  final Dio dio;

  RemoteDataSourceException handleException(Object error) {
    if (error is! DioException) {
      if (error is RemoteDataSourceException) {
        return error;
      }
      if (error is FormatException) {
        return RemoteDataSourceException(
          'Invalid response received from the server: ${error.message}',
        );
      }
      return RemoteDataSourceException('An unexpected network error occurred.');
    }

    switch (error.type) {
      case DioExceptionType.connectionTimeout:
        return const RemoteDataSourceException(
          'The connection to the server timed out.',
        );
      case DioExceptionType.sendTimeout:
        return const RemoteDataSourceException(
          'The request timed out while sending data.',
        );
      case DioExceptionType.receiveTimeout:
        return const RemoteDataSourceException(
          'The server took too long to respond.',
        );
      case DioExceptionType.transformTimeout:
        return const RemoteDataSourceException(
          'The server response timed out while being processed.',
        );
      case DioExceptionType.connectionError:
        return const RemoteDataSourceException(
          'Unable to connect to the server. Check your internet connection.',
        );
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode;
        return RemoteDataSourceException(
          'The server returned an unsuccessful response.',
          statusCode: statusCode,
        );
      case DioExceptionType.cancel:
        return const RemoteDataSourceException('The request was cancelled.');
      case DioExceptionType.badCertificate:
        return const RemoteDataSourceException(
          'The server certificate could not be verified.',
        );
      case DioExceptionType.unknown:
        return const RemoteDataSourceException(
          'Unable to complete the network request.',
        );
    }
  }
}
