import 'package:feature_reports/domain/mappers/closing_report_receipt_mapper.dart';
import 'package:feature_reports/domain/models/closing_report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';

void main() {
  test('discounted closing receipt totals reconcile', () {
    final report = ClosingReport(
      periodStart: DateTime(2026, 9, 27),
      periodEnd: DateTime(2026, 9, 27, 23),
      totalOrders: 4,
      totalRevenueCents: 10000,
      totalTaxCents: 1000,
      totalDiscountCents: 500,
      cashRevenueCents: 6000,
      cardRevenueCents: 4000,
      voidedOrders: 1,
      cashCountedCents: 5900,
      notes: 'Checked',
      createdAt: DateTime(2026, 9, 27, 23, 5),
    );

    final receipt = report.toZReportReceipt(
      const ReceiptConfig(storeName: 'Sagra'),
    );

    expect(receipt.subtotalCents, 9500);
    expect(
      receipt.subtotalCents - receipt.discountCents + receipt.taxCents,
      receipt.totalCents,
    );
    expect(receipt.totalCents, 10000);
    expect(receipt.header, contains('Ordini completati: 4'));
    expect(receipt.header, contains('Contanti:  €60.00'));
    expect(receipt.footer, contains('Diff.:    €-1.00'));
    expect(receipt.footer, contains('Note: Checked'));
  });
}
