import 'package:auto_finance/features/transaction/domain/usecases/transaction_pipeline_usecase.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const promo = 'Bayar tagihan pake Jago Syariah buat dapetin BONUS Rp5000';
  Map<String, Object> notification(String text) => {
    'id': 42,
    'packageName': 'com.jago.digitalBanking',
    'title': 'Jago',
    'text': text,
    'timestamp': 1795040713000,
  };

  test('clear Jago promotion bypasses AI and stays out of review', () async {
    final pipeline = TransactionPipelineUseCase(
      verifyJago: (_, _) async => fail('Clear promotions do not require AI'),
    );
    expect(await pipeline(notification(promo)), (
      transaction: null,
      needsReview: false,
    ));
  });

  test(
    'ambiguous cashback requires review when the model cannot verify it',
    () async {
      final pipeline = TransactionPipelineUseCase(
        verifyJago: (_, _) async => null,
      );
      expect(await pipeline(notification('Tagihan Rp5000 dan cashback')), (
        transaction: null,
        needsReview: true,
      ));
    },
  );

  test('confirmed ambiguous Jago message keeps the parser result', () async {
    final pipeline = TransactionPipelineUseCase(
      verifyJago: (_, _) async => true,
    );
    final result = await pipeline(notification('Tagihan Rp5000 dan cashback'));
    expect(result.needsReview, isFalse);
    expect(result.transaction?.amount, 5000);
  });

  test('successful Jago payment bypasses AI', () async {
    final pipeline = TransactionPipelineUseCase(
      verifyJago: (_, _) async => fail('Confirmed payments bypass AI'),
    );
    final result = await pipeline(
      notification('Pembayaran berhasil Rp5000. Cashback Rp500.'),
    );
    expect(result.needsReview, isFalse);
    expect(result.transaction?.amount, 5000);
  });
}
