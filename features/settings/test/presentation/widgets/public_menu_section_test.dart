import 'package:bloc_exports/bloc_exports.dart';
import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:feature_settings/domain/repositories/public_menu_repository.dart';
import 'package:feature_settings/presentation/blocs/public_menu_cubit.dart';
import 'package:feature_settings/presentation/widgets/public_menu/public_menu_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher/launcher.dart';
import 'package:mocktail/mocktail.dart';
import 'package:result/result.dart';
import 'package:utils/utils.dart';

class _MockUrlLauncherBloc extends Mock implements UrlLauncherBloc {}

class _FakePublicMenuRepository implements PublicMenuRepository {
  _FakePublicMenuRepository(this.data);

  PublicMenuData data;
  Exception? refreshError;
  int publishCalls = 0;
  int unpublishCalls = 0;
  PublicMenuConfiguration? savedConfiguration;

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
    savedConfiguration = configuration;
    data = PublicMenuData(
      configuration: configuration,
      templates: data.templates,
      publication: data.publication,
      hasUpdate: data.publication != null,
      hasOwnerCapability: data.hasOwnerCapability,
    );
    return Result.ok(configuration);
  }

  @override
  Future<Result<MenuPreview>> preview(
    PublicMenuConfiguration configuration,
  ) async => Result.ok(
    MenuPreview(
      url: 'https://agora.fres.space/p/token',
      expiresAt: DateTime.now().add(const Duration(minutes: 15)),
    ),
  );

  @override
  Future<Result<MenuPublication>> publish(
    PublicMenuConfiguration configuration,
  ) async {
    publishCalls += 1;
    final publication = MenuPublication(
      remoteMenuId: 'menu-1',
      publicUrl: 'https://agora.fres.space/m/public-slug',
      templateId: configuration.templateId!,
      templateVersion: configuration.templateVersion!,
      snapshotHash: 'hash',
      publishedAt: DateTime.utc(2026),
    );
    data = PublicMenuData(
      configuration: configuration,
      templates: data.templates,
      publication: publication,
      hasUpdate: false,
    );
    return Result.ok(publication);
  }

  @override
  Future<Result<void>> unpublish() async {
    unpublishCalls += 1;
    return const Result.ok(null);
  }

  @override
  Stream<bool> watchUpdateAvailability() => const Stream.empty();
}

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
    description: 'Warm, large type for outdoor reading',
    thumbnailUrl: null,
    options: ['subtitle', 'descriptions', 'categoryIcons', 'disclaimer'],
  );

  late _FakePublicMenuRepository repository;
  late PublicMenuCubit cubit;
  late _MockUrlLauncherBloc launcher;

  setUpAll(() {
    registerFallbackValue(Uri());
    registerFallbackValue(LaunchMode.platformDefault);
  });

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
    launcher = _MockUrlLauncherBloc();
    when(() => launcher.stream).thenAnswer((_) => const Stream.empty());
    when(() => launcher.state).thenReturn(const UrlLauncherState.checking());
  });

  tearDown(() async {
    await cubit.close();
  });

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  Future<void> pumpSection(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          BlocProvider<PublicMenuCubit>.value(value: cubit),
          BlocProvider<UrlLauncherBloc>.value(value: launcher),
        ],
        child: const MaterialApp(home: Scaffold(body: PublicMenuSection())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows server template description, version, and options', (
    tester,
  ) async {
    await pumpSection(tester);

    expect(find.text('Rustic festival'), findsOneWidget);
    expect(find.text('Warm, large type for outdoor reading'), findsOneWidget);
    expect(find.text('Version 1'), findsOneWidget);
    expect(find.textContaining('subtitle'), findsOneWidget);
    expect(find.text('Publish & generate QR'), findsOneWidget);
    expect(repository.publishCalls, 0);
  });

  testWidgets(
    'publish is explicit and displays the stable URL and QR actions',
    (tester) async {
      await pumpSection(tester);

      await tapVisible(tester, find.text('Publish & generate QR'));
      await tester.pumpAndSettle();

      expect(repository.publishCalls, 1);
      expect(
        find.text('https://agora.fres.space/m/public-slug'),
        findsOneWidget,
      );
      expect(find.text('Copy public link'), findsOneWidget);
      expect(find.text('Open public menu'), findsOneWidget);
      expect(find.text('Share QR PNG'), findsOneWidget);
      expect(find.text('Share A4 poster'), findsOneWidget);
    },
  );

  testWidgets('open action launches only the public URL', (tester) async {
    repository.data = PublicMenuData(
      configuration: configuration,
      templates: const [template],
      publication: MenuPublication(
        remoteMenuId: 'menu-1',
        publicUrl: 'https://agora.fres.space/m/public-slug',
        templateId: 'rustic-festival',
        templateVersion: 1,
        snapshotHash: 'hash',
        publishedAt: DateTime.utc(2026),
      ),
      hasUpdate: false,
    );
    await pumpSection(tester);

    await tapVisible(tester, find.text('Open public menu'));

    verify(
      () => launcher.execute(
        Uri.parse('https://agora.fres.space/m/public-slug'),
        mode: LaunchMode.externalApplication,
      ),
    ).called(1);
  });

  testWidgets(
    'update availability is visible and requires tapping Update menu',
    (tester) async {
      repository.data = PublicMenuData(
        configuration: configuration,
        templates: const [template],
        publication: MenuPublication(
          remoteMenuId: 'menu-1',
          publicUrl: 'https://agora.fres.space/m/public-slug',
          templateId: 'rustic-festival',
          templateVersion: 1,
          snapshotHash: 'old-hash',
          publishedAt: DateTime.utc(2026),
        ),
        hasUpdate: true,
      );
      await pumpSection(tester);

      expect(find.textContaining('Update available'), findsOneWidget);
      expect(repository.publishCalls, 0);
      await tapVisible(tester, find.text('Update menu'));
      await tester.pumpAndSettle();
      expect(repository.publishCalls, 1);
    },
  );

  testWidgets('offline cached manifest is read-only for remote operations', (
    tester,
  ) async {
    repository.refreshError = const PublicMenuException(
      'You appear to be offline. Reconnect and try again; nothing has been queued.',
      isOffline: true,
    );
    await pumpSection(tester);

    expect(find.textContaining('Offline'), findsOneWidget);
    expect(find.text('Rustic festival'), findsOneWidget);
    expect(repository.publishCalls, 0);
    final publishButton = tester.widget<TextButton>(
      find.ancestor(
        of: find.text('Publish & generate QR'),
        matching: find.byType(TextButton),
      ),
    );
    expect(publishButton.onPressed, isNull);
  });

  testWidgets('missing capability explains that public menu remains online', (
    tester,
  ) async {
    repository.data = PublicMenuData(
      configuration: configuration,
      templates: const [template],
      publication: MenuPublication(
        remoteMenuId: 'menu-1',
        publicUrl: 'https://agora.fres.space/m/public-slug',
        templateId: 'rustic-festival',
        templateVersion: 1,
        snapshotHash: 'hash',
        publishedAt: DateTime.utc(2026),
      ),
      hasUpdate: true,
      hasOwnerCapability: false,
    );
    await pumpSection(tester);

    expect(find.textContaining('remains published'), findsOneWidget);
    expect(find.textContaining('cannot update or unpublish'), findsOneWidget);
  });

  testWidgets('unpublish requires destructive confirmation', (tester) async {
    repository.data = PublicMenuData(
      configuration: configuration,
      templates: const [template],
      publication: MenuPublication(
        remoteMenuId: 'menu-1',
        publicUrl: 'https://agora.fres.space/m/public-slug',
        templateId: 'rustic-festival',
        templateVersion: 1,
        snapshotHash: 'hash',
        publishedAt: DateTime.utc(2026),
      ),
      hasUpdate: false,
    );
    await pumpSection(tester);

    await tapVisible(tester, find.text('Unpublish'));
    await tester.pumpAndSettle();
    expect(find.text('Unpublish public menu?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.unpublishCalls, 0);

    await tapVisible(tester, find.text('Unpublish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unpublish').last);
    await tester.pumpAndSettle();
    expect(repository.unpublishCalls, 1);
  });
}
