import 'dart:async';

import 'package:bloc_exports/bloc_exports.dart';
import 'package:feature_settings/domain/models/public_menu_models.dart';
import 'package:feature_settings/domain/repositories/public_menu_repository.dart';
import 'package:result/result.dart';

sealed class PublicMenuState {
  const PublicMenuState();
}

class PublicMenuLoading extends PublicMenuState {
  const PublicMenuLoading();
}

enum PublicMenuOperation {
  saving,
  refreshing,
  previewing,
  publishing,
  unpublishing,
}

class PublicMenuReady extends PublicMenuState {
  const PublicMenuReady(this.data, {this.operation, this.isOffline = false});

  final PublicMenuData data;
  final PublicMenuOperation? operation;
  final bool isOffline;

  bool get isWorking => operation != null;

  PublicMenuReady copyWith({
    PublicMenuData? data,
    PublicMenuOperation? operation,
    bool? isOffline,
    bool clearOperation = false,
  }) => PublicMenuReady(
    data ?? this.data,
    operation: clearOperation ? null : operation ?? this.operation,
    isOffline: isOffline ?? this.isOffline,
  );
}

class PublicMenuFailure extends PublicMenuState {
  const PublicMenuFailure(
    this.message, {
    this.previous,
    this.isOffline = false,
  });

  final String message;
  final PublicMenuData? previous;
  final bool isOffline;
}

/// Settings -> Public Menu coordinator. Publishing is invoked explicitly from
/// the UI; local catalog observation only recalculates the change indicator.
class PublicMenuCubit extends Cubit<PublicMenuState> {
  PublicMenuCubit({required PublicMenuRepository publicMenuRepository})
    : _repository = publicMenuRepository,
      super(const PublicMenuLoading());

  final PublicMenuRepository _repository;
  StreamSubscription<bool>? _updateSubscription;

  Future<void> load() async {
    await _updateSubscription?.cancel();
    emit(const PublicMenuLoading());
    final result = await _repository.load();
    result.when(
      success: (data) {
        emit(PublicMenuReady(data));
        _updateSubscription = _repository.watchUpdateAvailability().listen(
          _onUpdateAvailability,
        );
      },
      error: (error) => emit(
        PublicMenuFailure(error.toString(), isOffline: _isOffline(error)),
      ),
    );
  }

  Future<Result<void>> refreshTemplates() async {
    final current = _readyData;
    if (current == null) return _notLoaded();
    emit(PublicMenuReady(current, operation: PublicMenuOperation.refreshing));
    final result = await _repository.refreshTemplates();
    return switch (result) {
      Ok<List<MenuTemplate>>(:final value) => _replaceData(
        current.copyWith(templates: value),
      ),
      Error<List<MenuTemplate>>(:final error) => _fail(error, current),
    };
  }

  Future<Result<void>> saveConfiguration(
    PublicMenuConfiguration configuration,
  ) async {
    final current = _readyData;
    if (current == null) return _notLoaded();
    emit(PublicMenuReady(current, operation: PublicMenuOperation.saving));
    final result = await _repository.saveConfiguration(configuration);
    if (result case Error<PublicMenuConfiguration>(:final error)) {
      return _fail(error, current);
    }

    final refreshed = await _repository.load();
    return switch (refreshed) {
      Ok<PublicMenuData>(:final value) => _replaceData(value),
      Error<PublicMenuData>() => _replaceData(
        current.copyWith(configuration: configuration),
      ),
    };
  }

  Future<Result<MenuPreview>> preview(
    PublicMenuConfiguration configuration,
  ) async {
    final current = _readyData;
    if (current == null) {
      return const Result.error(
        PublicMenuCubitException('Menu is not loaded.'),
      );
    }
    emit(PublicMenuReady(current, operation: PublicMenuOperation.previewing));
    final result = await _repository.preview(configuration);
    return switch (result) {
      Ok<MenuPreview>() => _previewSucceeded(result, current),
      Error<MenuPreview>(:final error) => _previewFailed(error, current),
    };
  }

  Future<Result<MenuPublication>> publish(
    PublicMenuConfiguration configuration,
  ) async {
    final current = _readyData;
    if (current == null) {
      return const Result.error(
        PublicMenuCubitException('Menu is not loaded.'),
      );
    }
    emit(PublicMenuReady(current, operation: PublicMenuOperation.publishing));
    final result = await _repository.publish(configuration);
    return switch (result) {
      Ok<MenuPublication>(:final value) => await _publishSucceeded(
        value,
        configuration,
      ),
      Error<MenuPublication>(:final error) => _publishFailed(error, current),
    };
  }

  Future<Result<void>> unpublish() async {
    final current = _readyData;
    if (current == null) return _notLoaded();
    emit(PublicMenuReady(current, operation: PublicMenuOperation.unpublishing));
    final result = await _repository.unpublish();
    return switch (result) {
      Ok<void>() => _replaceData(
        current.copyWith(clearPublication: true, hasUpdate: false),
      ),
      Error<void>(:final error) => _fail(error, current),
    };
  }

  PublicMenuData? get _readyData => switch (state) {
    PublicMenuReady(:final data) => data,
    PublicMenuFailure(:final previous) => previous,
    _ => null,
  };

  Result<void> _notLoaded() =>
      const Result.error(PublicMenuCubitException('Menu is not loaded.'));

  Result<void> _replaceData(PublicMenuData data) {
    emit(PublicMenuReady(data));
    return const Result.ok(null);
  }

  Result<void> _fail(Exception error, PublicMenuData previous) {
    emit(
      PublicMenuFailure(
        error.toString(),
        previous: previous,
        isOffline: _isOffline(error),
      ),
    );
    return Result.error(error);
  }

  Result<MenuPreview> _previewSucceeded(
    Ok<MenuPreview> result,
    PublicMenuData previous,
  ) {
    emit(PublicMenuReady(previous));
    return result;
  }

  Result<MenuPreview> _previewFailed(Exception error, PublicMenuData previous) {
    emit(
      PublicMenuFailure(
        error.toString(),
        previous: previous,
        isOffline: _isOffline(error),
      ),
    );
    return Result.error(error);
  }

  Future<Result<MenuPublication>> _publishSucceeded(
    MenuPublication publication,
    PublicMenuConfiguration configuration,
  ) async {
    final refreshed = await _repository.load();
    if (refreshed case Ok<PublicMenuData>(:final value)) {
      emit(PublicMenuReady(value));
      return Result.ok(publication);
    }

    final current = _readyData!;
    emit(
      PublicMenuReady(
        current.copyWith(
          configuration: configuration,
          publication: publication,
          hasOwnerCapability: true,
        ),
      ),
    );
    return Result.ok(publication);
  }

  Result<MenuPublication> _publishFailed(
    Exception error,
    PublicMenuData previous,
  ) {
    emit(
      PublicMenuFailure(
        error.toString(),
        previous: previous,
        isOffline: _isOffline(error),
      ),
    );
    return Result.error(error);
  }

  void _onUpdateAvailability(bool hasUpdate) {
    final current = _readyData;
    if (current == null || current.hasUpdate == hasUpdate) return;
    final updated = current.copyWith(hasUpdate: hasUpdate);
    switch (state) {
      case PublicMenuReady(:final operation, :final isOffline):
        emit(
          PublicMenuReady(updated, operation: operation, isOffline: isOffline),
        );
      case PublicMenuFailure(:final message, :final isOffline):
        emit(
          PublicMenuFailure(message, previous: updated, isOffline: isOffline),
        );
      case PublicMenuLoading():
        break;
    }
  }

  bool _isOffline(Exception error) =>
      error is PublicMenuException && error.isOffline;

  @override
  Future<void> close() async {
    await _updateSubscription?.cancel();
    await super.close();
  }
}

extension on PublicMenuData {
  PublicMenuData copyWith({
    PublicMenuConfiguration? configuration,
    List<MenuTemplate>? templates,
    MenuPublication? publication,
    bool? hasUpdate,
    bool? hasOwnerCapability,
    bool clearPublication = false,
  }) => PublicMenuData(
    configuration: configuration ?? this.configuration,
    templates: templates ?? this.templates,
    publication: clearPublication ? null : publication ?? this.publication,
    hasUpdate: hasUpdate ?? this.hasUpdate,
    hasOwnerCapability: hasOwnerCapability ?? this.hasOwnerCapability,
  );
}

class PublicMenuCubitException implements Exception {
  const PublicMenuCubitException(this.message);

  final String message;

  @override
  String toString() => message;
}
