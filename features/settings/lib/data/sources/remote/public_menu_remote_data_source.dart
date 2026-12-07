import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:feature_settings/domain/models/public_menu_models.dart';

class PublicMenuRemoteDataSource {
  PublicMenuRemoteDataSource({required Dio dio, required String baseUrl})
    : _dio = dio,
      _baseUrl = baseUrl.replaceFirst(RegExp(r'/+$'), '');

  final Dio _dio;
  final String _baseUrl;

  void _ensureConfigured() {
    final uri = Uri.tryParse(_baseUrl);
    if (_baseUrl.isEmpty ||
        uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const PublicMenuRemoteException(
        'Public menu publishing is not configured for this build.',
      );
    }
  }

  void _ensureSecureTransport() {
    _ensureConfigured();
    if (Uri.parse(_baseUrl).scheme != 'https') {
      throw const PublicMenuRemoteException(
        'A secure HTTPS connection is required to manage a public menu.',
      );
    }
  }

  void close() => _dio.close();

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Future<List<MenuTemplate>> getTemplates() async {
    _ensureConfigured();
    try {
      final response = await _dio.getUri(_uri('/v1/menu-templates'));
      final body = _map(response.data);
      final templates = body['templates'];
      if (templates is! List<dynamic>) throw const FormatException();
      return templates
          .map((entry) {
            if (entry is! Map<String, dynamic>) throw const FormatException();
            return MenuTemplate.fromJson(entry);
          })
          .toList(growable: false);
    } on DioException catch (error) {
      throw PublicMenuRemoteException.fromDio(error);
    } on PublicMenuRemoteException {
      rethrow;
    } on FormatException {
      throw const PublicMenuRemoteException(
        'The template manifest could not be read. Refresh and try again.',
      );
    } on TypeError {
      throw const PublicMenuRemoteException(
        'The template manifest could not be read. Refresh and try again.',
      );
    }
  }

  Future<MenuPreview> createPreview({
    required PublicMenuConfiguration configuration,
    required PublicMenuSnapshot snapshot,
  }) async {
    _ensureConfigured();
    try {
      final response = await _dio.postUri(
        _uri('/v1/menu-previews'),
        data: _publicationBody(configuration, snapshot),
      );
      final data = _map(response.data);
      final url = data['previewUrl'];
      final expiresAt = DateTime.tryParse(data['expiresAt'] as String? ?? '');
      if (url is! String || !_isWebUrl(url) || expiresAt == null) {
        throw const FormatException();
      }
      return MenuPreview(url: url, expiresAt: expiresAt.toUtc());
    } on DioException catch (error) {
      throw PublicMenuRemoteException.fromDio(error);
    } on PublicMenuRemoteException {
      rethrow;
    } on FormatException {
      throw const PublicMenuRemoteException(
        'The preview response was invalid. Try creating the preview again.',
      );
    } on TypeError {
      throw const PublicMenuRemoteException(
        'The preview response was invalid. Try creating the preview again.',
      );
    }
  }

  Future<MenuPublication> createMenu({
    required PublicMenuConfiguration configuration,
    required PublicMenuSnapshot snapshot,
    required String ownerCapability,
    required String snapshotHash,
  }) async {
    _ensureSecureTransport();
    try {
      final response = await _dio.postUri(
        _uri('/v1/menus'),
        data: _publicationBody(configuration, snapshot),
        options: Options(headers: _authorization(ownerCapability)),
      );
      return _publicationFromResponse(
        _map(response.data),
        configuration: configuration,
        snapshotHash: snapshotHash,
      );
    } on DioException catch (error) {
      throw PublicMenuRemoteException.fromDio(error);
    } on PublicMenuRemoteException {
      rethrow;
    } on FormatException {
      throw const PublicMenuRemoteException(
        'The publication response was invalid. Check the menu status before retrying.',
      );
    } on TypeError {
      throw const PublicMenuRemoteException(
        'The publication response was invalid. Check the menu status before retrying.',
      );
    }
  }

  Future<MenuPublication> updateMenu({
    required MenuPublication publication,
    required PublicMenuConfiguration configuration,
    required PublicMenuSnapshot snapshot,
    required String ownerCapability,
    required String snapshotHash,
  }) async {
    _ensureSecureTransport();
    try {
      final response = await _dio.putUri(
        _uri('/v1/menus/${Uri.encodeComponent(publication.remoteMenuId)}'),
        data: _publicationBody(configuration, snapshot),
        options: Options(headers: _authorization(ownerCapability)),
      );
      return _publicationFromResponse(
        _map(response.data),
        configuration: configuration,
        snapshotHash: snapshotHash,
        expectedMenuId: publication.remoteMenuId,
        expectedPublicUrl: publication.publicUrl,
      );
    } on DioException catch (error) {
      throw PublicMenuRemoteException.fromDio(error);
    } on PublicMenuRemoteException {
      rethrow;
    } on FormatException {
      throw const PublicMenuRemoteException(
        'The publication response was invalid. Check the menu status before retrying.',
      );
    } on TypeError {
      throw const PublicMenuRemoteException(
        'The publication response was invalid. Check the menu status before retrying.',
      );
    }
  }

  Future<void> deleteMenu({
    required String menuId,
    required String ownerCapability,
  }) async {
    _ensureSecureTransport();
    try {
      await _dio.deleteUri(
        _uri('/v1/menus/${Uri.encodeComponent(menuId)}'),
        options: Options(headers: _authorization(ownerCapability)),
      );
    } on DioException catch (error) {
      throw PublicMenuRemoteException.fromDio(error);
    }
  }

  Map<String, dynamic> _publicationBody(
    PublicMenuConfiguration configuration,
    PublicMenuSnapshot snapshot,
  ) => {
    'templateId': configuration.templateId,
    'templateVersion': configuration.templateVersion,
    'snapshot': snapshot.toJson(),
  };

  Map<String, String> _authorization(String capability) => {
    'Authorization': 'Bearer $capability',
  };

  Map<String, dynamic> _map(Object? value) {
    if (value is Map<String, dynamic>) return value;
    if (value is String) {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    throw const FormatException();
  }

  bool _isWebUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || uri.scheme == 'http');
  }

  MenuPublication _publicationFromResponse(
    Map<String, dynamic> data, {
    required PublicMenuConfiguration configuration,
    required String snapshotHash,
    String? expectedMenuId,
    String? expectedPublicUrl,
  }) {
    final menuId = data['menuId'];
    final publicUrl = data['publicUrl'];
    final publishedAt = DateTime.tryParse(data['publishedAt'] as String? ?? '');
    if (menuId is! String ||
        menuId.isEmpty ||
        publicUrl is! String ||
        !_isWebUrl(publicUrl) ||
        publishedAt == null ||
        (expectedMenuId != null && menuId != expectedMenuId) ||
        (expectedPublicUrl != null && publicUrl != expectedPublicUrl)) {
      throw const FormatException();
    }
    return MenuPublication(
      remoteMenuId: menuId,
      publicUrl: publicUrl,
      templateId: configuration.templateId!,
      templateVersion: configuration.templateVersion!,
      snapshotHash: snapshotHash,
      publishedAt: publishedAt.toUtc(),
    );
  }
}

class PublicMenuRemoteException extends PublicMenuException {
  const PublicMenuRemoteException(
    super.message, {
    this.statusCode,
    this.code,
    super.isOffline,
  });

  final int? statusCode;
  final String? code;

  factory PublicMenuRemoteException.fromDio(DioException error) {
    final response = error.response;
    final data = response?.data;
    final body = data is Map<String, dynamic> ? data : null;
    final code = body?['error'] as String?;
    final statusCode = response?.statusCode;
    final offline =
        response == null &&
        const {
          DioExceptionType.connectionError,
          DioExceptionType.connectionTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.receiveTimeout,
        }.contains(error.type);
    final message = switch (statusCode) {
      400 =>
        'Check the menu title, template, and visible items, then try again.',
      401 =>
        'This device is not authorized to manage this menu. The public menu may still be online.',
      404 => 'The selected template or published menu is no longer available.',
      410 => 'This public menu is no longer available and cannot be updated.',
      413 =>
        'The menu is too large to publish. Reduce the number or length of visible items.',
      415 =>
        'The menu could not be sent in the required format. Update Agora and try again.',
      429 => 'Too many requests. Wait a moment and try again.',
      500 =>
        'The public menu service is temporarily unavailable. Try again later.',
      _ =>
        offline
            ? 'You appear to be offline. Reconnect and try again; nothing has been queued.'
            : 'Could not reach the public menu service. Check your connection and try again.',
    };
    return PublicMenuRemoteException(
      message,
      statusCode: statusCode,
      code: code,
      isOffline: offline,
    );
  }

  @override
  String toString() => message;
}
