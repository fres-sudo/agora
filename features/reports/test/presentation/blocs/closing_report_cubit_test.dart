import 'dart:async';

import 'package:feature_reports/domain/models/closing_report.dart';
import 'package:feature_reports/domain/repositories/closing_report_repository.dart';
import 'package:feature_reports/presentation/blocs/closing_report/closing_report_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result/result.dart';

void main() {
  late _FakeClosingReportRepository repository;
  late ClosingReportCubit cubit;

  setUp(() async {
    repository = _FakeClosingReportRepository();
    cubit = ClosingReportCubit(closingReportRepository: repository);
    await cubit.load();
  });

  tearDown(() => cubit.close());

  test('a failed save can be retried', () async {
    repository.onSave = (report) {
      if (repository.saveCalls == 1) {
        return Future.value(Result.error(Exception('temporarily unavailable')));
      }
      return Future.value(
        Result.ok(report.copyWith(id: 1, createdAt: DateTime(2026, 9, 27))),
      );
    };

    await cubit.save();

    expect(cubit.state.status, ClosingReportStatus.error);
    expect(cubit.state.isReady, isTrue);
    expect(cubit.state.currentReport?.isSaved, isFalse);

    await cubit.save();

    expect(cubit.state.status, ClosingReportStatus.saved);
    expect(cubit.state.currentReport?.id, 1);
    expect(repository.saveCalls, 2);
  });

  test('concurrent and repeated saves do not duplicate a closure', () async {
    final pendingSave = Completer<Result<ClosingReport>>();
    repository.onSave = (_) => pendingSave.future;

    final firstSave = cubit.save();
    final secondSave = cubit.save();
    pendingSave.complete(
      Result.ok(_report.copyWith(id: 1, createdAt: DateTime(2026, 9, 27))),
    );
    await Future.wait([firstSave, secondSave]);
    await cubit.save();

    expect(repository.saveCalls, 1);
    expect(cubit.state.status, ClosingReportStatus.saved);
    expect(cubit.state.currentReport?.id, 1);
  });
}

final _report = ClosingReport(
  periodStart: DateTime(2026, 9, 27),
  periodEnd: DateTime(2026, 9, 27, 23),
  totalOrders: 1,
  totalRevenueCents: 1000,
  totalTaxCents: 100,
  totalDiscountCents: 0,
  cashRevenueCents: 1000,
  cardRevenueCents: 0,
  voidedOrders: 0,
);

class _FakeClosingReportRepository implements ClosingReportRepository {
  int saveCalls = 0;
  Future<Result<ClosingReport>> Function(ClosingReport report)? onSave;

  @override
  Future<Result<ClosingReport>> buildForPeriod(
    DateTime start,
    DateTime end,
  ) async => Result.ok(_report.copyWith(periodStart: start, periodEnd: end));

  @override
  Future<Result<ClosingReport>> save(ClosingReport report) {
    saveCalls++;
    final handler = onSave;
    if (handler != null) return handler(report);
    return Future.value(
      Result.ok(
        report.copyWith(id: saveCalls, createdAt: DateTime(2026, 9, 27)),
      ),
    );
  }

  @override
  Stream<List<ClosingReport>> watchAll() => Stream.value(const []);
}
