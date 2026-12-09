import 'dart:async';

import 'package:app_settings/repositories/settings_repository.dart';
import 'package:catalog/models/category.dart';
import 'package:catalog/models/combo.dart';
import 'package:catalog/models/product.dart';
import 'package:catalog/models/product_status.dart';
import 'package:catalog/repositories/categories_repository.dart';
import 'package:catalog/repositories/combos_repository.dart';
import 'package:catalog/repositories/products_repository.dart';
import 'package:feature_settings/data/repositories/public_menu_repository_impl.dart';
import 'package:feature_settings/data/sources/remote/public_menu_remote_data_source.dart';
import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:result/result.dart';

class _MockRemote extends Mock implements PublicMenuRemoteDataSource {}

class _FakeSettingsRepository implements SettingsRepository {
  final values = <String, String>{};
  Exception? deleteError;

  @override
  Future<Result<String?>> getString(String key) async => Result.ok(values[key]);

  @override
  Future<Result<AppSetting>> setString(String key, String value) async {
    values[key] = value;
    return Result.ok((key: key, value: value, type: 'string'));
  }

  @override
  Future<Result<String>> deleteSetting(String key) async {
    final error = deleteError;
    if (error != null) throw error;
    values.remove(key);
    return Result.ok(key);
  }

  @override
  Stream<List<AppSetting>> watchAllSettings() => const Stream.empty();
  @override
  Stream<String?> watchSettingValue(String key) => const Stream.empty();
  @override
  Stream<List<AppSetting>> watchSettingsByPrefix(String prefix) =>
      const Stream.empty();
  @override
  Future<Result<int?>> getInt(String key) async => const Result.ok(null);
  @override
  Future<Result<bool?>> getBool(String key) async => const Result.ok(null);
  @override
  Future<Result<double?>> getDouble(String key) async => const Result.ok(null);
  @override
  Future<Result<List<AppSetting>>> getPrinterSettings() async =>
      const Result.ok([]);
  @override
  Future<Result<List<AppSetting>>> getReceiptSettings() async =>
      const Result.ok([]);
  @override
  Future<Result<AppSetting>> setInt(String key, int value) =>
      throw UnimplementedError();
  @override
  Future<Result<AppSetting>> setBool(String key, bool value) =>
      throw UnimplementedError();
  @override
  Future<Result<AppSetting>> setDouble(String key, double value) =>
      throw UnimplementedError();
  @override
  Future<Result<int>> deleteSettingsByPrefix(String prefix) =>
      throw UnimplementedError();
}

class _FakeCategoriesRepository implements CategoriesRepository {
  var categories = const [Category(id: 1, name: 'Primi')];
  final changes = StreamController<List<Category>>.broadcast();

  @override
  Stream<List<Category>> watchAllCategories() async* {
    yield categories;
    yield* changes.stream;
  }

  void notify() => changes.add(categories);

  @override
  Stream<Category?> watchCategoryById(int id) => throw UnimplementedError();
  @override
  Future<Result<Category?>> getCategoryById(int id) =>
      throw UnimplementedError();
  @override
  Future<Result<int>> getCategoriesCount() => throw UnimplementedError();
  @override
  Future<Result<Category>> createCategory(Category category) =>
      throw UnimplementedError();
  @override
  Future<Result<Category>> updateCategory(Category category) =>
      throw UnimplementedError();
  @override
  Future<Result<int>> deleteCategory(int id) => throw UnimplementedError();
  @override
  Future<Result<bool>> restoreCategory(int id) => throw UnimplementedError();
}

class _FakeProductsRepository implements ProductsRepository {
  var products = const [
    Product(
      id: 1,
      name: 'Tagliatelle',
      description: 'Al ragù',
      sku: 'PRIVATE-SKU',
      imageUrl: '/private/image.jpg',
      categoryId: 1,
      priceCents: 800,
      costCents: 200,
      stockQuantity: 4,
      prepStation: 'Kitchen',
      status: ProductStatus.active,
    ),
  ];
  final changes = StreamController<List<Product>>.broadcast();

  @override
  Stream<List<Product>> watchAllProducts() async* {
    yield products;
    yield* changes.stream;
  }

  void notify() => changes.add(products);

  @override
  Stream<List<Product>> watchProductsByCategory(int categoryId) =>
      throw UnimplementedError();
  @override
  Stream<Product?> watchProductById(int id) => throw UnimplementedError();
  @override
  Future<Result<Product?>> getProductById(int id) => throw UnimplementedError();
  @override
  Future<Result<Product?>> getProductBySku(String sku) =>
      throw UnimplementedError();
  @override
  Future<Result<int>> getProductsCount({int? categoryId, String? searchTerm}) =>
      throw UnimplementedError();
  @override
  Future<Result<List<String>>> getPrepStations() => throw UnimplementedError();
  @override
  Future<Result<Product>> createProduct(Product product) =>
      throw UnimplementedError();
  @override
  Future<Result<Product>> updateProduct(Product product) =>
      throw UnimplementedError();
  @override
  Future<Result<int>> deleteProduct(int id) => throw UnimplementedError();
  @override
  Future<Result<bool>> restoreProduct(int id) => throw UnimplementedError();
}

class _FakeCombosRepository implements CombosRepository {
  var combos = const <Combo>[];
  final changes = StreamController<List<Combo>>.broadcast();

  @override
  Stream<List<Combo>> watchAllCombos() async* {
    yield combos;
    yield* changes.stream;
  }

  void notify() => changes.add(combos);

  @override
  Stream<Combo?> watchComboById(int id) => throw UnimplementedError();
  @override
  Future<Result<Combo?>> getComboById(int id) => throw UnimplementedError();
  @override
  Future<Result<int>> getCombosCount() => throw UnimplementedError();
  @override
  Future<Result<Combo>> createCombo(Combo combo) => throw UnimplementedError();
  @override
  Future<Result<Combo>> updateCombo(Combo combo) => throw UnimplementedError();
  @override
  Future<Result<int>> deleteCombo(int id) => throw UnimplementedError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const configuration = PublicMenuConfiguration(
    title: 'Sagra di San Rocco',
    templateId: 'rustic-festival',
    templateVersion: 1,
  );
  const template = MenuTemplate(
    id: 'rustic-festival',
    version: 1,
    name: 'Rustic festival',
    description: 'Warm, large type',
    thumbnailUrl: 'https://agora.fres.space/thumbnail.svg',
    options: ['descriptions'],
  );

  late _MockRemote remote;
  late _FakeSettingsRepository settings;
  late _FakeCategoriesRepository categories;
  late _FakeProductsRepository products;
  late _FakeCombosRepository combos;
  late FlutterSecureStorage secureStorage;
  late PublicMenuRepositoryImpl repository;
  late List<String> createdCapabilities;

  MenuPublication publicationFrom(Invocation invocation) {
    final hash = invocation.namedArguments[#snapshotHash] as String;
    return MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: 'rustic-festival',
      templateVersion: 1,
      snapshotHash: hash,
      publishedAt: DateTime.utc(2026),
    );
  }

  setUpAll(() {
    registerFallbackValue(configuration);
    registerFallbackValue(
      const PublicMenuSnapshot(menu: {}, categories: [], combos: []),
    );
    registerFallbackValue(
      MenuPublication(
        remoteMenuId: 'fallback',
        publicUrl: 'https://example.com/m/fallback',
        templateId: 'fallback',
        templateVersion: 1,
        snapshotHash: 'fallback',
        publishedAt: DateTime.utc(2026),
      ),
    );
  });

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    remote = _MockRemote();
    settings = _FakeSettingsRepository();
    categories = _FakeCategoriesRepository();
    products = _FakeProductsRepository();
    combos = _FakeCombosRepository();
    secureStorage = const FlutterSecureStorage();
    createdCapabilities = [];
    repository = PublicMenuRepositoryImpl(
      settingsRepository: settings,
      categoriesRepository: categories,
      productsRepository: products,
      combosRepository: combos,
      secureStorage: secureStorage,
      remoteDataSource: remote,
    );
    when(
      () => remote.createMenu(
        configuration: any(named: 'configuration'),
        snapshot: any(named: 'snapshot'),
        ownerCapability: any(named: 'ownerCapability'),
        snapshotHash: any(named: 'snapshotHash'),
      ),
    ).thenAnswer((invocation) async {
      createdCapabilities.add(
        invocation.namedArguments[#ownerCapability] as String,
      );
      return publicationFrom(invocation);
    });
    when(
      () => remote.updateMenu(
        publication: any(named: 'publication'),
        configuration: any(named: 'configuration'),
        snapshot: any(named: 'snapshot'),
        ownerCapability: any(named: 'ownerCapability'),
        snapshotHash: any(named: 'snapshotHash'),
      ),
    ).thenAnswer((invocation) async => publicationFrom(invocation));
  });

  tearDown(() async {
    await categories.changes.close();
    await products.changes.close();
    await combos.changes.close();
  });

  test('template manifest is cached and remains readable offline', () async {
    when(() => remote.getTemplates()).thenAnswer((_) async => [template]);
    await repository.refreshTemplates().unwrapAsync();

    when(
      () => remote.getTemplates(),
    ).thenThrow(const PublicMenuRemoteException('Offline', isOffline: true));
    final refresh = await repository.refreshTemplates();
    final loaded = await repository.load().unwrapAsync();

    expect(refresh, isA<Error<List<MenuTemplate>>>());
    expect(loaded.templates, hasLength(1));
    expect(loaded.templates.single.id, template.id);
  });

  test('preview builds a fresh privacy-safe snapshot every time', () async {
    when(
      () => remote.createPreview(
        configuration: any(named: 'configuration'),
        snapshot: any(named: 'snapshot'),
      ),
    ).thenAnswer(
      (_) async => MenuPreview(
        url: 'https://agora.fres.space/p/token',
        expiresAt: DateTime.utc(2026, 1, 1, 12, 15),
      ),
    );

    await repository.preview(configuration).unwrapAsync();
    products.products = [products.products.single.copyWith(priceCents: 900)];
    await repository.preview(configuration).unwrapAsync();

    final snapshots = verify(
      () => remote.createPreview(
        configuration: any(named: 'configuration'),
        snapshot: captureAny(named: 'snapshot'),
      ),
    ).captured.cast<PublicMenuSnapshot>();
    expect(snapshots, hasLength(2));
    expect(snapshots[0].categories.single['items'], [
      {
        'kind': 'product',
        'name': 'Tagliatelle',
        'description': 'Al ragù',
        'priceCents': 800,
      },
    ]);
    expect(
      (snapshots[1].categories.single['items'] as List).single['priceCents'],
      900,
    );
    expect(
      snapshots[1].canonicalJson,
      isNot(anyOf(contains('PRIVATE-SKU'), contains('/private/image.jpg'))),
    );
  });

  test(
    'create generates a 43-character capability stored only by menu ID',
    () async {
      final publication = await repository.publish(configuration).unwrapAsync();

      expect(createdCapabilities.single, hasLength(43));
      expect(
        createdCapabilities.single,
        matches(RegExp(r'^[A-Za-z0-9_-]{43}$')),
      );
      expect(
        await secureStorage.read(key: 'public_menu.owner_capability.menu-1'),
        createdCapabilities.single,
      );
      expect(publication.remoteMenuId, 'menu-1');
      expect(
        settings.values.values,
        isNot(anyElement(contains(createdCapabilities.single))),
      );
      expect(
        (await repository.load().unwrapAsync()).hasOwnerCapability,
        isTrue,
      );
    },
  );

  test(
    'stable hashing detects content changes but not source reordering',
    () async {
      await repository.publish(configuration).unwrapAsync();
      expect((await repository.load().unwrapAsync()).hasUpdate, isFalse);

      categories.categories = [
        const Category(id: 2, name: 'Secondi'),
        ...categories.categories,
      ];
      products.products = [
        ...products.products,
        Product(
          id: 2,
          name: 'Secondo',
          categoryId: 2,
          priceCents: 500,
          costCents: 100,
          stockQuantity: 0,
          status: ProductStatus.active,
        ),
      ];
      await repository.saveConfiguration(configuration).unwrapAsync();
      expect((await repository.load().unwrapAsync()).hasUpdate, isTrue);

      await repository.publish(configuration).unwrapAsync();
      products.products = products.products.reversed.toList();
      categories.categories = categories.categories.reversed.toList();
      expect((await repository.load().unwrapAsync()).hasUpdate, isFalse);

      products.products = [
        products.products.first,
        products.products.last.copyWith(priceCents: 999),
      ];
      expect((await repository.load().unwrapAsync()).hasUpdate, isTrue);
    },
  );

  test('update reuses the same capability and stable public URL', () async {
    final created = await repository.publish(configuration).unwrapAsync();
    when(
      () => remote.updateMenu(
        publication: any(named: 'publication'),
        configuration: any(named: 'configuration'),
        snapshot: any(named: 'snapshot'),
        ownerCapability: any(named: 'ownerCapability'),
        snapshotHash: any(named: 'snapshotHash'),
      ),
    ).thenAnswer((invocation) async => publicationFrom(invocation));
    products.products = [products.products.single.copyWith(priceCents: 900)];

    final updated = await repository.publish(configuration).unwrapAsync();

    expect(updated.publicUrl, created.publicUrl);
    verify(
      () => remote.updateMenu(
        publication: any(named: 'publication'),
        configuration: any(named: 'configuration'),
        snapshot: any(named: 'snapshot'),
        ownerCapability: createdCapabilities.single,
        snapshotHash: any(named: 'snapshotHash'),
      ),
    ).called(1);
  });

  test(
    'capability loss is visible and blocks update without a remote call',
    () async {
      await repository.publish(configuration).unwrapAsync();
      await secureStorage.delete(key: 'public_menu.owner_capability.menu-1');
      products.products = [products.products.single.copyWith(priceCents: 900)];

      final loaded = await repository.load().unwrapAsync();
      final update = await repository.publish(configuration);

      expect(loaded.hasOwnerCapability, isFalse);
      expect(loaded.publication, isNotNull);
      expect(update, isA<Error<MenuPublication>>());
      expect(
        (update as Error<MenuPublication>).error,
        isA<PublicMenuCapabilityException>(),
      );
      verifyNever(
        () => remote.updateMenu(
          publication: any(named: 'publication'),
          configuration: any(named: 'configuration'),
          snapshot: any(named: 'snapshot'),
          ownerCapability: any(named: 'ownerCapability'),
          snapshotHash: any(named: 'snapshotHash'),
        ),
      );
    },
  );

  test(
    'capability loss blocks unpublish and retains publication metadata',
    () async {
      await repository.publish(configuration).unwrapAsync();
      await secureStorage.delete(key: 'public_menu.owner_capability.menu-1');

      final result = await repository.unpublish();

      expect(result, isA<Error<void>>());
      expect((await repository.load().unwrapAsync()).publication, isNotNull);
      verifyNever(
        () => remote.deleteMenu(
          menuId: any(named: 'menuId'),
          ownerCapability: any(named: 'ownerCapability'),
        ),
      );
    },
  );

  test(
    'successful unpublish deletes remote menu before local capability',
    () async {
      await repository.publish(configuration).unwrapAsync();
      when(
        () => remote.deleteMenu(
          menuId: any(named: 'menuId'),
          ownerCapability: any(named: 'ownerCapability'),
        ),
      ).thenAnswer((_) async {});

      await repository.unpublish().unwrapAsync();

      verify(
        () => remote.deleteMenu(
          menuId: 'menu-1',
          ownerCapability: createdCapabilities.single,
        ),
      ).called(1);
      expect(
        await secureStorage.read(key: 'public_menu.owner_capability.menu-1'),
        isNull,
      );
      expect((await repository.load().unwrapAsync()).publication, isNull);
    },
  );

  test(
    'failed local cleanup preserves the capability for an idempotent retry',
    () async {
      await repository.publish(configuration).unwrapAsync();
      when(
        () => remote.deleteMenu(
          menuId: any(named: 'menuId'),
          ownerCapability: any(named: 'ownerCapability'),
        ),
      ).thenAnswer((_) async {});
      settings.deleteError = const FormatException('storage unavailable');

      final firstAttempt = await repository.unpublish();

      expect(firstAttempt, isA<Error<void>>());
      expect(settings.values['public_menu.publication'], isNotNull);
      expect(
        await secureStorage.read(key: 'public_menu.owner_capability.menu-1'),
        createdCapabilities.single,
      );

      settings.deleteError = null;
      when(
        () => remote.deleteMenu(
          menuId: any(named: 'menuId'),
          ownerCapability: any(named: 'ownerCapability'),
        ),
      ).thenThrow(
        const PublicMenuRemoteException('Already removed', statusCode: 404),
      );

      await repository.unpublish().unwrapAsync();

      expect(settings.values['public_menu.publication'], isNull);
      expect(
        await secureStorage.read(key: 'public_menu.owner_capability.menu-1'),
        isNull,
      );
    },
  );

  test(
    'local changes never trigger automatic publication while offline',
    () async {
      await repository.publish(configuration).unwrapAsync();
      final updates = repository.watchUpdateAvailability().listen((_) {});
      await Future<void>.delayed(Duration.zero);
      clearInteractions(remote);
      when(
        () => remote.getTemplates(),
      ).thenThrow(const PublicMenuRemoteException('Offline', isOffline: true));

      products.products = [products.products.single.copyWith(priceCents: 900)];
      products.notify();
      await Future<void>.delayed(Duration.zero);
      await repository.refreshTemplates();

      verify(() => remote.getTemplates()).called(1);
      verifyNoMoreInteractions(remote);
      await updates.cancel();
    },
  );
}
