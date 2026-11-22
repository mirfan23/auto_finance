import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/data/dao/merchant_category_rule_dao.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/presentation/pages/manual_transaction_page.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

class _EmptyMerchantRules extends MerchantCategoryRuleDao {
  _EmptyMerchantRules(super.db);

  @override
  Future<TransactionCategory?> categoryForText(String rawText) async => null;
}

void main() {
  const bca = Wallet(id: 'bca', name: 'BCA', bank: 'BCA', balance: 100000);
  const jago = Wallet(id: 'jago', name: 'Jago', bank: 'Jago', balance: 100000);
  const cases = [
    (
      input: 'terima refund 25rb ke BCA',
      type: TransactionType.income,
      wallet: 'bca',
      balance: 125000,
      wallets: [bca, jago],
    ),
    (
      input: 'beli odol 25rb via BCA atau Jago',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'beli 2 roti 25rb jam 8 malam',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'uang les masuk 25rb ke dompet BCA',
      type: TransactionType.income,
      wallet: 'bca',
      balance: 125000,
      wallets: [bca, jago],
    ),

    (
      input: 'barusan beli sampo 25rb via BCA',
      type: TransactionType.expense,
      wallet: 'bca',
      balance: 75000,
      wallets: [bca, jago],
    ),
    (
      input: 'barusan beli sampo 25rb',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'tadi terima uang freelance 25rb dari BCA',
      type: TransactionType.income,
      wallet: 'bca',
      balance: 125000,
      wallets: [bca, jago],
    ),
    (
      input: 'tadi terima uang freelance 25rb',
      type: TransactionType.income,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'beli sampo 25rb pakai bank fiktif',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'beli sampo 25rb pakai BCA atau pakai Jago',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: [bca, jago],
    ),
    (
      input: 'beli sampo 25rb',
      type: TransactionType.expense,
      wallet: null,
      balance: 100000,
      wallets: <Wallet>[],
    ),
    (
      input: 'terima uang freelance 25rb',
      type: TransactionType.income,
      wallet: null,
      balance: 100000,
      wallets: <Wallet>[],
    ),
  ];

  for (final sample in cases) {
    testWidgets(
      'Saves ${sample.input} with ${sample.wallet} and ${sample.wallets.length} available wallets',
      (tester) async {
        await initializeDateFormatting('id');
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final walletDao = WalletDao(db);
        addTearDown(db.close);
        await tester.runAsync(() async {
          for (final wallet in sample.wallets) {
            await walletDao.insert(
              id: wallet.id,
              name: wallet.name,
              bank: wallet.bank,
              balance: wallet.balance,
            );
          }
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dbProvider.overrideWithValue(db),
              merchantCategoryRuleDaoProvider.overrideWithValue(
                _EmptyMerchantRules(db),
              ),
              walletStreamProvider.overrideWith(
                (ref) => Stream.value(sample.wallets),
              ),
            ],
            child: MaterialApp(
              home: Consumer(
                builder: (context, ref, child) {
                  ref.watch(walletStreamProvider);
                  return const Scaffold(body: HomeTransactionChat());
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), sample.input);
        await tester.tap(find.byTooltip('Buat draf dengan AI'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('Tinjau draf'), findsOneWidget);
        final walletField = tester.state<FormFieldState<String>>(
          find.byType(DropdownButtonFormField<String>),
        );
        expect(walletField.value, sample.wallet ?? '');
        final save = find.widgetWithText(FilledButton, 'Simpan transaksi');
        await tester.runAsync(() async {
          await tester.tap(save);
          for (var attempt = 0; attempt < 40; attempt++) {
            final rows = await db.select(db.transactionsTable).get();
            final current = await walletDao.getById('bca');
            if (rows.isNotEmpty &&
                (sample.wallets.isEmpty ||
                    current?.balance == sample.balance)) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        await tester.pumpAndSettle();

        final row = (await tester.runAsync(
          () => db.select(db.transactionsTable).getSingle(),
        ))!;
        expect(row.amount, 25000);
        expect(row.type, sample.type.name);
        if (sample.input.endsWith('jam 8 malam')) {
          expect(row.time.hour, 20);
          expect(row.time.minute, 0);
        }
        expect(
          row.fromWallet,
          sample.type == TransactionType.expense ? sample.wallet : null,
        );
        expect(
          row.toWallet,
          sample.type == TransactionType.income ? sample.wallet : null,
        );

        final flow = const PaydaySettings().flowFor(
          Transaction(
            id: row.id,
            bank: row.bank,
            fromWallet: row.fromWallet,
            toWallet: row.toWallet,
            amount: row.amount,
            type: sample.type,
            category: TransactionCategory.values.byName(row.category),
            rawText: row.rawText,
            time: row.time,
          ),
        );
        expect(
          flow,
          sample.type == TransactionType.income
              ? CycleCashFlow.income
              : CycleCashFlow.expense,
        );
        if (sample.wallets.isNotEmpty) {
          expect(
            await tester.runAsync(
              () async => (await walletDao.getById('bca'))?.balance,
            ),
            sample.balance,
          );
          expect(
            await tester.runAsync(
              () async => (await walletDao.getById('jago'))?.balance,
            ),
            100000,
          );
        }
        expect(find.text('Tinjau draf'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  const rejected = {
    'belum bayar kos 1,5jt': 'Tulis transaksi yang sudah terjadi',
    'promo bonus 5000': 'Tulis transaksi yang sudah terjadi',
    'pindah saldo antar dompet 100rb': 'Transfer antar dompet',
    'bayar makan 45rb lalu kopi 25rb': 'Tulis satu nominal',
    'belanja Rp70,50': 'Tulis satu nominal',
    'bayar laundry': 'Tulis satu nominal',
  };
  for (final example in rejected.entries) {
    testWidgets('Rejects ${example.key} before opening a draft', (
      tester,
    ) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dbProvider.overrideWithValue(db),
            walletStreamProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: const MaterialApp(home: Scaffold(body: HomeTransactionChat())),
        ),
      );
      await tester.enterText(find.byType(TextField), example.key);
      await tester.tap(find.byTooltip('Buat draf dengan AI'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.textContaining(example.value), findsOneWidget);
      expect(find.text('Tinjau draf'), findsNothing);
      expect(
        await tester.runAsync(() => db.select(db.transactionsTable).get()),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
