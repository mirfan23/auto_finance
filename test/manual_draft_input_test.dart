import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/manual_draft_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads common expense and income notes', () {
    const cases = {
      'bayar kos 1500000 pake bca': (1500000, TransactionCategory.housing),
      'belanja bulanan 650rb': (650000, TransactionCategory.shopping),
      'beli odol 18000': (18000, TransactionCategory.shopping),
      'parkir motor 5000': (5000, TransactionCategory.transport),
      'laundry 35rb': (35000, TransactionCategory.laundry),
      'token listrik 100000': (100000, TransactionCategory.electricity),
      'isi pulsa 50rb': (50000, TransactionCategory.bills),
      'vitamin 27000': (27000, TransactionCategory.health),
      'tiket bioskop 45000': (45000, TransactionCategory.entertainment),
      'gaji masuk 6500000 dari bca': (6500000, TransactionCategory.salary),
      'makan steak, 175000 pake bca': (175000, TransactionCategory.food),
      'makan 5000': (5000, TransactionCategory.food),
      'kopi 25rb': (25000, TransactionCategory.food),
      'bayar kos 1,5jt': (1500000, TransactionCategory.housing),
    };
    for (final entry in cases.entries) {
      final draft = ManualDraftInput.read(entry.key);
      final (amount, category) = entry.value;
      expect(draft.amount, amount, reason: entry.key);
      expect(draft.category, category, reason: entry.key);
      expect(
        draft.type,
        category == TransactionCategory.salary
            ? TransactionType.income
            : TransactionType.expense,
        reason: entry.key,
      );
      expect(draft.excluded, false, reason: entry.key);
    }
  });

  test('ignores a calendar day when reading the amount', () {
    final draft = ManualDraftInput.read('Tadi terima Rp 70.500 tanggal 19');
    expect(draft.amount, 70500);
    expect(draft.type, TransactionType.income);
    expect(draft.hasExplicitTime, true);
  });

  test('recognizes quantities, percentages, and conversational income', () {
    final groceries = ManualDraftInput.read(
      'beli 2 kg beras Rp30.000 diskon 10%',
    );
    expect(groceries.amount, 30000);
    expect(ManualDraftInput.read('beli 2 roti 18000').amount, 18000);
    expect(
      ManualDraftInput.read('dua roti total 18rb').type,
      TransactionType.expense,
    );
    expect(
      ManualDraftInput.read('uang les masuk 80rb').type,
      TransactionType.income,
    );
    expect(
      ManualDraftInput.read('refund 75rb ke bca').type,
      TransactionType.income,
    );
    final repeated = ManualDraftInput.read('beli 2 roti 2');
    expect(
      ManualDraftInput.description(
        'beli 2 roti 2',
        '',
        repeated.amountText!,
        amountStart: repeated.amountStart,
      ),
      'beli 2 roti',
    );
  });

  test('resolves explicit dates and times and rejects invalid values', () {
    final now = DateTime(2026, 11, 22, 16, 13);
    expect(
      ManualDraftInput.read(
        'bayar kos 1,5jt tanggal 4 desember 2025',
        now: now,
      ).time,
      DateTime(2025, 12, 4, 16, 13),
    );

    expect(
      ManualDraftInput.read('kemarin bayar laundry 35rb', now: now).time,
      DateTime(2026, 11, 21, 16, 13),
    );
    expect(
      ManualDraftInput.read('bayar kopi 45rb jam 8', now: now).time,
      DateTime(2026, 11, 22, 8),
    );
    expect(
      ManualDraftInput.read(
        'bayar kopi 45rb 21/11/2026 jam 8 malam',
        now: now,
      ).time,
      DateTime(2026, 11, 21, 20),
    );
    expect(
      ManualDraftInput.read('bayar kopi 45rb 31/11/2026', now: now).invalidTime,
      true,
    );
    expect(
      ManualDraftInput.read('bayar kopi 45rb jam 8:99', now: now).invalidTime,
      true,
    );
    expect(ManualDraftInput.read('bayar kopi 45rb', now: now).time, isNull);
  });

  test('retains unknown intent for the model to interpret', () {
    final draft = ManualDraftInput.read('patungan 80rb');
    expect(draft.amount, 80000);
    expect(draft.type, isNull);
  });

  test('does not guess ambiguous amounts or accept promotions', () {
    for (final input in [
      'Bayar Rp70,50',
      'Bayar 70000 lalu Rp5000',
      'Beli 2 roti',
      'Bayar - 5000',
      'Tagihan tanggal 25',
    ]) {
      expect(ManualDraftInput.read(input).amount, isNull, reason: input);
    }
    expect(ManualDraftInput.read('makan promo 5000').excluded, true);
    expect(ManualDraftInput.read('transfer antar dompet 100rb').excluded, true);
  });

  test('keeps the activity without copying invented words', () {
    expect(
      ManualDraftInput.description('makan 5000', 'Beli bakso', '5000'),
      'makan',
    );
    expect(
      ManualDraftInput.description('ngopi 25rb', 'Kopi susu', '25rb'),
      'ngopi',
    );
    expect(
      ManualDraftInput.description(
        'makan steak, 175000',
        'Makan steak',
        '175000',
      ),
      'Makan steak',
    );
  });
}
