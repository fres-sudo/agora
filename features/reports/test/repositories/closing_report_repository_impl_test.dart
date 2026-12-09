import 'package:database/database.dart';
import 'package:drift/native.dart';
import 'package:feature_reports/data/repositories/closing_report_repository_impl.dart';
import 'package:feature_reports/data/sources/local/daos/closing_reports_dao.dart';
import 'package:feature_reports/domain/models/closing_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:order_management/models/order.dart';
import 'package:order_management/models/payment_method.dart';
import 'package:order_management/repositories/orders_repository.dart';

void main() {
  late AgoraDatabase database;
  late _FakeOrdersRepository ordersRepository;
  late ClosingReportRepositoryImpl repository;

  setUp(() {
    database = AgoraDatabase(NativeDatabase.memory());
    ordersRepository = _FakeOrdersRepository();
    repository = ClosingReportRepositoryImpl(
      ordersRepository: ordersRepository,
      dao: ClosingReportsDao(database),
    );
  });

  tearDown(() => database.close());

  test(
    'buildForPeriod aggregates completed revenue and counts voided orders',
    () async {
      ordersRepository.orders = [
        _order(
          id: 1,
          status: OrderStatus.completed,
          paymentMethod: PaymentMethod.cash.label,
          subtotalCents: 1000,
          taxCents: 100,
          discountCents: 50,
          grandTotalCents: 1050,
        ),
        _order(
          id: 2,
          status: OrderStatus.completed,
          paymentMethod: PaymentMethod.card.label,
          subtotalCents: 2000,
          taxCents: 200,
          discountCents: 100,
          grandTotalCents: 2100,
        ),
        _order(id: 3, status: OrderStatus.completed, grandTotalCents: 500),
        _order(id: 4, status: OrderStatus.voided, grandTotalCents: 9999),
        _order(id: 5, status: OrderStatus.pending, grandTotalCents: 9999),
        _order(
          id: 6,
          status: OrderStatus.paymentPending,
          grandTotalCents: 9999,
        ),
      ];

      final report = (await repository.buildForPeriod(
        DateTime(2026, 9, 27),
        DateTime(2026, 9, 27, 23, 59, 59),
      )).unwrap();

      expect(report.totalOrders, 3);
      expect(report.totalRevenueCents, 3650);
      expect(report.totalTaxCents, 300);
      expect(report.totalDiscountCents, 150);
      expect(report.cashRevenueCents, 1050);
      expect(report.cardRevenueCents, 2100);
      expect(report.voidedOrders, 1);
    },
  );

  test(
    'save persists reconciliation details and watchAll returns them',
    () async {
      final report = _report();

      final saved = (await repository.save(report)).unwrap();
      final history = await repository.watchAll().first;

      expect(saved.id, isNotNull);
      expect(saved.createdAt, isNotNull);
      expect(history, hasLength(1));
      expect(history.single.id, saved.id);
      expect(history.single.periodStart, report.periodStart);
      expect(history.single.periodEnd, report.periodEnd);
      expect(history.single.totalRevenueCents, report.totalRevenueCents);
      expect(history.single.cashCountedCents, 1200);
      expect(history.single.cashVarianceCents, 200);
      expect(history.single.notes, 'Shift closed');
    },
  );
}

Order _order({
  required int id,
  required OrderStatus status,
  String? paymentMethod,
  int subtotalCents = 0,
  int taxCents = 0,
  int discountCents = 0,
  required int grandTotalCents,
}) => Order(
  id: id,
  createdAt: DateTime(2026, 9, 27, 12),
  status: status,
  items: const [],
  note: null,
  paymentMethod: paymentMethod,
  subtotalCents: subtotalCents,
  taxCents: taxCents,
  discountCents: discountCents,
  grandTotalCents: grandTotalCents,
);

ClosingReport _report() => ClosingReport(
  periodStart: DateTime(2026, 9, 27),
  periodEnd: DateTime(2026, 9, 27, 23),
  totalOrders: 2,
  totalRevenueCents: 2000,
  totalTaxCents: 200,
  totalDiscountCents: 100,
  cashRevenueCents: 1000,
  cardRevenueCents: 1000,
  voidedOrders: 1,
  cashCountedCents: 1200,
  notes: 'Shift closed',
);

class _FakeOrdersRepository implements OrdersRepository {
  List<Order> orders = [];

  @override
  Stream<List<Order>> watchOrdersByDateRange({
    DateTime? startDate,
    DateTime? endDate,
  }) => Stream.value(
    orders.where((order) {
      return (startDate == null || !order.createdAt.isBefore(startDate)) &&
          (endDate == null || !order.createdAt.isAfter(endDate));
    }).toList(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}
