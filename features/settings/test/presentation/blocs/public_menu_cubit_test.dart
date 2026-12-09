import 'dart:async';

import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:feature_settings/domain/repositories/public_menu_repository.dart';
import 'package:feature_settings/presentation/blocs/public_menu_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result/result.dart';

class _FakePublicMenuRepository implements PublicMenuRepository {
  _FakePublicMenuRepository(this.data);

  PublicMenuData data;
  final updates = StreamController<bool>.broadcast();
  Completer<Result<MenuPublication>>? publishCompleter;
  Exception? publishError;
  Exception? refreshError;
  int publishCalls = 0;

  @override
  Future<Result<PublicMenuData>> load() async => Result.ok(data);

  @override
  Future<Result<List<MenuTemplate>>> refreshTemplates() async {
    final error = refreshError;
    if (error != null) return Result.error(error);
    return Result.ok(data.templates);
  }

  @override
  Future<Result<PublicMenuConfiguration>> saveConfiguration(
    PublicMenuConfiguration configuration,
  ) async {
    data = _copy(data, configuration: configuration, hasUpdate: true);
    return Result.ok(configuration);
  }

  @override
  Future<Result<MenuPreview>> preview(
    PublicMenuConfiguration configuration,
  ) async => Result.ok(
    MenuPreview(
      url: 'https://agora.fres.space/p/token',
      expiresAt: DateTime.utc(2026, 1, 1, 12, 15),
    ),
  );

  @override
  Future<Result<MenuPublication>> publish(
    PublicMenuConfiguration configuration,
  ) {
    publishCalls += 1;
    final completer = publishCompleter;
    if (completer != null) return completer.future;
    final error = publishError;
    if (error != null) return Future.value(Result.error(error));
    final publication = MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: configuration.templateId!,
      templateVersion: configuration.templateVersion!,
      snapshotHash: 'hash',
      publishedAt: DateTime.utc(2026),
    );
    data = _copy(
      data,
      configuration: configuration,
      publication: publication,
      hasUpdate: false,
    );
    return Future.value(Result.ok(publication));
  }

  @override
  Future<Result<void>> unpublish() async => const Result.ok(null);

  @override
  Stream<bool> watchUpdateAvailability() => updates.stream;
}

PublicMenuData _copy(
  PublicMenuData data, {
  PublicMenuConfiguration? configuration,
  MenuPublication? publication,
  bool? hasUpdate,
}) => PublicMenuData(
  configuration: configuration ?? data.configuration,
  templates: data.templates,
  publication: publication ?? data.publication,
  hasUpdate: hasUpdate ?? data.hasUpdate,
  hasOwnerCapability: data.hasOwnerCapability,
);

void main() {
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
    thumbnailUrl: null,
    options: ['descriptions'],
  );

  late _FakePublicMenuRepository repository;
  late PublicMenuCubit cubit;

  setUp(() {
    repository = _FakePublicMenuRepository(
      const PublicMenuData(
        configuration: configuration,
        templates: [template],
        publication: null,
        hasUpdate: false,
      ),
    );
    cubit = PublicMenuCubit(publicMenuRepository: repository);
  });

  tearDown(() async {
    await cubit.close();
    await repository.updates.close();
  });

  test('load transitions from loading to ready', () async {
    expect(cubit.state, isA<PublicMenuLoading>());

    await cubit.load();

    expect(cubit.state, isA<PublicMenuReady>());
    expect((cubit.state as PublicMenuReady).data.configuration, configuration);
  });

  test('publish exposes publishing then published states', () async {
    await cubit.load();
    repository.publishCompleter = Completer<Result<MenuPublication>>();

    final pending = cubit.publish(configuration);
    expect(
      (cubit.state as PublicMenuReady).operation,
      PublicMenuOperation.publishing,
    );

    final publication = MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: 'rustic-festival',
      templateVersion: 1,
      snapshotHash: 'hash',
      publishedAt: DateTime.utc(2026),
    );
    repository.data = _copy(
      repository.data,
      configuration: configuration,
      publication: publication,
      hasUpdate: false,
    );
    repository.publishCompleter!.complete(Result.ok(publication));
    await pending;

    final state = cubit.state as PublicMenuReady;
    expect(state.operation, isNull);
    expect(state.data.publication, publication);
    expect(state.data.hasUpdate, isFalse);
    expect(state.data.hasOwnerCapability, isTrue);
  });

  test('catalog changes during publishing keep update available', () async {
    await cubit.load();
    repository.publishCompleter = Completer<Result<MenuPublication>>();
    final pending = cubit.publish(configuration);
    final publication = MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: configuration.templateId!,
      templateVersion: configuration.templateVersion!,
      snapshotHash: 'published-hash',
      publishedAt: DateTime.utc(2026),
    );
    repository.data = _copy(
      repository.data,
      configuration: configuration,
      publication: publication,
      hasUpdate: true,
    );

    repository.publishCompleter!.complete(Result.ok(publication));
    await pending;

    final state = cubit.state as PublicMenuReady;
    expect(state.data.publication, publication);
    expect(state.data.hasUpdate, isTrue);
  });

  test('local snapshot updates are reflected without publishing', () async {
    await cubit.load();

    repository.updates.add(true);
    await Future<void>.delayed(Duration.zero);

    final state = cubit.state as PublicMenuReady;
    expect(state.data.hasUpdate, isTrue);
    expect(repository.publishCalls, 0);
  });

  test('saving configuration reloads local update availability', () async {
    await cubit.load();

    await cubit.saveConfiguration(configuration.copyWith(title: 'New title'));

    final state = cubit.state as PublicMenuReady;
    expect(state.data.configuration.title, 'New title');
    expect(state.data.hasUpdate, isTrue);
  });

  test(
    'offline refresh retains cached templates and exposes offline state',
    () async {
      await cubit.load();
      repository.refreshError = const PublicMenuException(
        'Offline; nothing has been queued.',
        isOffline: true,
      );

      final result = await cubit.refreshTemplates();

      expect(result, isA<Error<void>>());
      final state = cubit.state as PublicMenuFailure;
      expect(state.isOffline, isTrue);
      expect(state.previous?.templates.single, template);
      expect(repository.publishCalls, 0);
    },
  );

  test('publish failure preserves the last local data', () async {
    await cubit.load();
    repository.publishError = const PublicMenuException('Try again');

    final result = await cubit.publish(configuration);

    expect(result, isA<Error<MenuPublication>>());
    final state = cubit.state as PublicMenuFailure;
    expect(state.message, 'Try again');
    expect(state.previous?.configuration, configuration);
    expect(state.isOffline, isFalse);
  });

  test(
    'preview returns URL and expiry without marking menu published',
    () async {
      await cubit.load();

      final result = await cubit.preview(configuration);

      expect(result, isA<Ok<MenuPreview>>());
      expect((result as Ok<MenuPreview>).value.expiresAt, isNotNull);
      expect((cubit.state as PublicMenuReady).data.publication, isNull);
    },
  );
}
