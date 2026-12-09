import 'package:dio/dio.dart';
import 'package:feature_settings/data/sources/remote/public_menu_remote_data_source.dart';
import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockDio extends Mock implements Dio {}

void main() {
  const baseUrl = 'https://agora.fres.space';
  const configuration = PublicMenuConfiguration(
    title: 'Sagra di San Rocco',
    templateId: 'rustic-festival',
    templateVersion: 1,
  );
  const snapshot = PublicMenuSnapshot(
    menu: {'title': 'Sagra di San Rocco', 'currency': 'EUR'},
    categories: [],
    combos: [
      {'kind': 'combo', 'name': 'Menu completo', 'priceCents': 1200},
    ],
  );
  final publicationJson = <String, dynamic>{
    'menuId': 'menu-1',
    'publicUrl': 'https://agora.fres.space/m/public-slug',
    'qrUrl': 'https://agora.fres.space/m/public-slug/qr.png',
    'posterUrl': 'https://agora.fres.space/m/public-slug/poster.pdf',
    'templateId': 'rustic-festival',
    'templateVersion': 1,
    'snapshotHash': 'a' * 64,
    'publishedAt': '2026-01-01T12:00:00.000Z',
    'publicationVersion': 1,
    'expiresAt': '2026-04-01T12:00:00.000Z',
  };

  late Dio dio;
  late PublicMenuRemoteDataSource source;

  setUpAll(() {
    registerFallbackValue(Uri());
    registerFallbackValue(Options());
  });

  setUp(() {
    dio = _MockDio();
    source = PublicMenuRemoteDataSource(dio: dio, baseUrl: baseUrl);
  });

  Response<dynamic> response(
    Object? data, {
    int statusCode = 200,
    String path = '/',
    Map<String, List<String>> headers = const {},
  }) => Response(
    data: data,
    statusCode: statusCode,
    headers: Headers.fromMap(headers),
    requestOptions: RequestOptions(path: path),
  );

  group('template manifest', () {
    test('parses the server-owned manifest', () async {
      when(
        () => dio.getUri(Uri.parse('$baseUrl/v1/menu-templates')),
      ).thenAnswer(
        (_) async => response({
          'templates': [
            {
              'id': 'rustic-festival',
              'version': 1,
              'name': 'Rustic festival',
              'description': 'Warm, large type',
              'thumbnailUrl':
                  '$baseUrl/v1/menu-templates/rustic-festival/1/thumbnail.svg',
              'options': ['subtitle', 'descriptions'],
            },
          ],
        }),
      );

      final templates = await source.getTemplates();

      expect(templates, hasLength(1));
      expect(templates.single.id, 'rustic-festival');
      expect(templates.single.version, 1);
      expect(templates.single.thumbnailUrl, endsWith('thumbnail.svg'));
      expect(templates.single.options, ['subtitle', 'descriptions']);
    });

    test('rejects a malformed manifest with an actionable message', () async {
      when(
        () => dio.getUri(any()),
      ).thenAnswer((_) async => response({'templates': 'not-a-list'}));

      expect(
        () => source.getTemplates(),
        throwsA(
          isA<PublicMenuRemoteException>().having(
            (error) => error.message,
            'message',
            'The template manifest could not be read. Refresh and try again.',
          ),
        ),
      );
    });
  });

  group('preview', () {
    test('parses the preview URL and expiry', () async {
      when(
        () => dio.postUri(
          Uri.parse('$baseUrl/v1/menu-previews'),
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => response({
          'previewUrl': '$baseUrl/p/preview-token',
          'expiresAt': '2026-01-01T12:15:00.000Z',
        }, statusCode: 201),
      );

      final preview = await source.createPreview(
        configuration: configuration,
        snapshot: snapshot,
      );

      expect(preview.url, '$baseUrl/p/preview-token');
      expect(preview.expiresAt, DateTime.utc(2026, 1, 1, 12, 15));
      expect(preview.isExpiredAt(DateTime.utc(2026, 1, 1, 12, 14)), isFalse);
      expect(preview.isExpiredAt(DateTime.utc(2026, 1, 1, 12, 15)), isTrue);
    });

    test('rejects a response without a valid expiry', () async {
      when(() => dio.postUri(any(), data: any(named: 'data'))).thenAnswer(
        (_) async => response({
          'previewUrl': '$baseUrl/p/preview-token',
          'expiresAt': 'not-a-date',
        }, statusCode: 201),
      );

      expect(
        () => source.createPreview(
          configuration: configuration,
          snapshot: snapshot,
        ),
        throwsA(
          isA<PublicMenuRemoteException>().having(
            (error) => error.message,
            'message',
            'The preview response was invalid. Try creating the preview again.',
          ),
        ),
      );
    });

    test('rejects a cleartext preview URL', () async {
      when(() => dio.postUri(any(), data: any(named: 'data'))).thenAnswer(
        (_) async => response({
          'previewUrl': 'http://agora.fres.space/p/preview-token',
          'expiresAt': '2026-01-01T12:15:00.000Z',
        }, statusCode: 201),
      );

      expect(
        () => source.createPreview(
          configuration: configuration,
          snapshot: snapshot,
        ),
        throwsA(isA<PublicMenuRemoteException>()),
      );
    });

    test('requires HTTPS before sending a preview', () async {
      source = PublicMenuRemoteDataSource(
        dio: dio,
        baseUrl: 'http://localhost:3001',
      );

      expect(
        () => source.createPreview(
          configuration: configuration,
          snapshot: snapshot,
        ),
        throwsA(
          isA<PublicMenuRemoteException>().having(
            (error) => error.message,
            'message',
            'A secure HTTPS connection is required to manage a public menu.',
          ),
        ),
      );
      verifyNever(() => dio.postUri(any(), data: any(named: 'data')));
    });

    test('classifies a connection failure as offline', () async {
      when(() => dio.postUri(any(), data: any(named: 'data'))).thenThrow(
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionError,
        ),
      );

      expect(
        () => source.createPreview(
          configuration: configuration,
          snapshot: snapshot,
        ),
        throwsA(
          isA<PublicMenuRemoteException>().having(
            (error) => error.isOffline,
            'isOffline',
            isTrue,
          ),
        ),
      );
    });
  });

  group('authorized publication writes', () {
    const capability = 'owner-capability';
    final publication = MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: 'rustic-festival',
      templateVersion: 1,
      snapshotHash: 'local-hash',
      publishedAt: DateTime.utc(2026),
    );

    test(
      'create sends only a bearer capability and parses the response',
      () async {
        when(
          () => dio.postUri(
            Uri.parse('$baseUrl/v1/menus'),
            data: any(named: 'data'),
            options: any(named: 'options'),
          ),
        ).thenAnswer((_) async => response(publicationJson, statusCode: 201));

        final created = await source.createMenu(
          configuration: configuration,
          snapshot: snapshot,
          ownerCapability: capability,
          snapshotHash: 'local-hash',
        );

        final captured = verify(
          () => dio.postUri(
            Uri.parse('$baseUrl/v1/menus'),
            data: captureAny(named: 'data'),
            options: captureAny(named: 'options'),
          ),
        ).captured;
        final body = captured[0] as Map<String, dynamic>;
        final options = captured[1] as Options;
        expect(body['templateId'], 'rustic-festival');
        expect(body['templateVersion'], 1);
        expect(body['snapshot'], snapshot.toJson());
        expect(options.headers, {'Authorization': 'Bearer $capability'});
        expect(created.remoteMenuId, 'menu-1');
        expect(created.publicUrl, publication.publicUrl);
        expect(created.snapshotHash, 'local-hash');
      },
    );

    test(
      'update uses the matching menu ID and keeps the stable public URL',
      () async {
        when(
          () => dio.putUri(
            Uri.parse('$baseUrl/v1/menus/menu-1'),
            data: any(named: 'data'),
            options: any(named: 'options'),
          ),
        ).thenAnswer(
          (_) async => response({...publicationJson, 'publicationVersion': 2}),
        );

        final updated = await source.updateMenu(
          publication: publication,
          configuration: configuration,
          snapshot: snapshot,
          ownerCapability: capability,
          snapshotHash: 'new-local-hash',
        );

        verify(
          () => dio.putUri(
            Uri.parse('$baseUrl/v1/menus/menu-1'),
            data: any(named: 'data'),
            options: any(
              named: 'options',
              that: isA<Options>().having(
                (options) => options.headers,
                'headers',
                {'Authorization': 'Bearer $capability'},
              ),
            ),
          ),
        ).called(1);
        expect(updated.publicUrl, publication.publicUrl);
        expect(updated.snapshotHash, 'new-local-hash');
      },
    );

    test('update rejects a response that changes the public URL', () async {
      when(
        () => dio.putUri(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => response({
          ...publicationJson,
          'publicUrl': 'https://agora.fres.space/m/a-different-slug',
        }),
      );

      expect(
        () => source.updateMenu(
          publication: publication,
          configuration: configuration,
          snapshot: snapshot,
          ownerCapability: capability,
          snapshotHash: 'new-local-hash',
        ),
        throwsA(isA<PublicMenuRemoteException>()),
      );
    });

    test('unpublish sends the bearer capability and accepts 204', () async {
      when(
        () => dio.deleteUri(
          Uri.parse('$baseUrl/v1/menus/menu-1'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => response(null, statusCode: 204));

      await source.deleteMenu(menuId: 'menu-1', ownerCapability: capability);

      verify(
        () => dio.deleteUri(
          Uri.parse('$baseUrl/v1/menus/menu-1'),
          options: any(
            named: 'options',
            that: isA<Options>().having(
              (options) => options.headers,
              'headers',
              {'Authorization': 'Bearer $capability'},
            ),
          ),
        ),
      ).called(1);
    });

    test('never sends a capability over cleartext HTTP', () async {
      source = PublicMenuRemoteDataSource(
        dio: dio,
        baseUrl: 'http://localhost:3001',
      );

      expect(
        () => source.createMenu(
          configuration: configuration,
          snapshot: snapshot,
          ownerCapability: capability,
          snapshotHash: 'local-hash',
        ),
        throwsA(
          isA<PublicMenuRemoteException>().having(
            (error) => error.message,
            'message',
            'A secure HTTPS connection is required to manage a public menu.',
          ),
        ),
      );
      verifyNever(
        () => dio.postUri(
          any(),
          data: any(named: 'data'),
          options: any(named: 'options'),
        ),
      );
    });
  });

  group('backend errors', () {
    const cases = <int, String>{
      400: 'Check the menu title, template, and visible items, then try again.',
      401:
          'This device is not authorized to manage this menu. The public menu may still be online.',
      404: 'The selected template or published menu is no longer available.',
      410: 'This public menu is no longer available and cannot be updated.',
      413:
          'The menu is too large to publish. Reduce the number or length of visible items.',
      415:
          'The menu could not be sent in the required format. Update Agora and try again.',
      429: 'Too many requests. Wait a moment and try again.',
      500:
          'The public menu service is temporarily unavailable. Try again later.',
    };

    for (final entry in cases.entries) {
      test('maps HTTP ${entry.key} to an actionable safe message', () async {
        when(() => dio.getUri(any())).thenThrow(
          DioException(
            requestOptions: RequestOptions(),
            response: response({
              'error': 'test_error',
              'message': 'Internal implementation detail',
            }, statusCode: entry.key),
            type: DioExceptionType.badResponse,
          ),
        );

        expect(
          () => source.getTemplates(),
          throwsA(
            isA<PublicMenuRemoteException>()
                .having((error) => error.statusCode, 'statusCode', entry.key)
                .having((error) => error.code, 'code', 'test_error')
                .having((error) => error.message, 'message', entry.value),
          ),
        );
      });
    }
  });
}
