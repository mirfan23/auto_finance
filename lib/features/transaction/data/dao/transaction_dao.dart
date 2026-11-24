import 'dart:convert';

import 'package:auto_finance/core/helpers/gopay_jago_payment.dart';
import 'package:auto_finance/features/transaction/domain/usecases/duplicate_transaction_usecase.dart';

import 'package:auto_finance/features/transaction/domain/usecases/transfer/transfer_pairing_usecase.dart';
import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/core/helpers/jago_notification_helper.dart';
import 'package:auto_finance/core/helpers/notification_text_merger.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:drift/drift.dart';

class TransactionDao {
  final AppDatabase db;

  TransactionDao(this.db);

  //==========================
  // INSERT SINGLE
  //==========================

  Future<bool> insert(
    Transaction trx, {
    bool allowExactDuplicate = false,
  }) async {
    print(
      "💽 TRANSACTION DAO INSERT => "
      "${trx.id} | "
      "${trx.bank} | "
      "${trx.amount}",
    );
    final inserted = await db.transaction(() async {
      if (await exists(trx.id)) return false;

      final start = trx.time.subtract(const Duration(seconds: 5));
      final end = trx.time.add(const Duration(seconds: 5));
      final possibleMatches =
          await (db.select(db.transactionsTable)..where(
                (table) =>
                    table.bank.equals(trx.bank) &
                    table.amount.equals(trx.amount) &
                    table.time.isBetweenValues(start, end),
              ))
              .get();
      final isDuplicate =
          !allowExactDuplicate &&
          possibleMatches.any(
            (row) =>
                row.type == trx.type.name &&
                row.fromWallet == trx.fromWallet &&
                row.toWallet == trx.toWallet &&
                _normalize(row.rawText) == _normalize(trx.rawText),
          );
      if (isDuplicate) return false;

      await db
          .into(db.transactionsTable)
          .insert(
            TransactionsTableCompanion.insert(
              id: trx.id,
              bank: trx.bank,
              fromWallet: Value(trx.fromWallet),
              toWallet: Value(trx.toWallet),
              amount: trx.amount,
              type: trx.type.name,
              category: trx.category.name,
              rawText: trx.rawText,
              time: trx.time,
            ),
          );
      return true;
    });

    if (!inserted) {
      print("⛔ DUPLICATE TRANSACTION INSERT BLOCKED");
      return false;
    }
    print("✅ TRANSACTION INSERTED TO DATABASE");
    return true;
  }

  Future<void> applySuggestedCategory(
    Transaction original,
    TransactionCategory category,
  ) async {
    await (db.update(db.transactionsTable)..where(
          (table) =>
              table.id.equals(original.id) &
              table.type.equals(original.type.name) &
              table.category.equals(TransactionCategory.other.name) &
              table.rawText.equals(original.rawText),
        ))
        .write(TransactionsTableCompanion(category: Value(category.name)));
  }

  //==========================
  // INSERT TRANSFER
  //==========================

  Future<void> insertTransfer({
    required String id,
    required String bank,
    required String fromWallet,
    required String toWallet,
    required int amount,
    required String rawText,
    required DateTime time,
  }) async {
    if (await exists(id)) {
      return;
    }

    await db
        .into(db.transactionsTable)
        .insert(
          TransactionsTableCompanion.insert(
            id: id,
            bank: bank,
            fromWallet: Value(fromWallet),
            toWallet: Value(toWallet),
            amount: amount,
            type: TransactionType.transfer.name,
            category: TransactionCategory.transfer.name,
            rawText: rawText,
            time: time,
          ),
        );
  }

  Future<void> mergeReviewedTransfer({
    required Transaction expectedDebit,
    required Transaction expectedCredit,
  }) => db.transaction(() async {
    final ids = [expectedDebit.id, expectedCredit.id];
    final (debit, credit) = await _currentTransferLegs(
      expectedDebit,
      expectedCredit,
    );
    await _ensureTransferUndecided(debit.id, credit.id);
    final from = debit.fromWallet;
    final to = credit.toWallet;
    if (debit.type != TransactionType.expense ||
        credit.type != TransactionType.income ||
        debit.amount <= 0 ||
        debit.amount != credit.amount ||
        from == null ||
        from.isEmpty ||
        to == null ||
        to.isEmpty ||
        from == to ||
        debit.toWallet != null ||
        credit.fromWallet != null ||
        debit.time.difference(credit.time).abs() >
            TransferPairingUseCase.pairingWindow) {
      throw StateError('Pasangan transfer tidak valid.');
    }
    final bill =
        await (db.select(db.recurringBillPayments)
              ..where((table) => table.transactionId.isIn(ids))
              ..limit(1))
            .getSingleOrNull();
    if (bill != null) {
      throw StateError(
        'Lepaskan tautan pembayaran di Statistik → Berulang terlebih dahulu.',
      );
    }
    final pending =
        await (db.select(db.pendingTransactionsTable)
              ..where((table) => table.id.isIn(ids))
              ..limit(1))
            .getSingleOrNull();
    if (pending != null)
      throw StateError('Salah satu transaksi masih diproses.');

    final id = 'transfer_reviewed_${debit.id}_${credit.id}';
    if (await exists(id)) throw StateError('Transfer sudah tercatat.');
    await insertTransfer(
      id: id,
      bank: '${debit.bank} → ${credit.bank}',
      fromWallet: from,
      toWallet: to,
      amount: debit.amount,
      rawText: NotificationTextMerger.merge(debit.rawText, credit.rawText),
      time: debit.time,
    );
    await _recordTransferDecision(debit, credit, transferId: id);
    await (db.delete(
      db.transactionsTable,
    )..where((table) => table.id.isIn(ids))).go();
    // Both original legs already affected their wallets by the transfer amount.
  });

  Stream<List<TransferReviewDecision>> watchTransferDecisions() => (db.select(
    db.transferReviewDecisions,
  )..orderBy([(row) => OrderingTerm.desc(row.decidedAt)])).watch();

  Future<void> rejectReviewedTransfer(
    Transaction expectedDebit,
    Transaction expectedCredit,
  ) => db.transaction(() async {
    final (debit, credit) = await _currentTransferLegs(
      expectedDebit,
      expectedCredit,
    );
    await _ensureTransferUndecided(debit.id, credit.id);
    await _recordTransferDecision(debit, credit);
  });

  Future<(Transaction, Transaction)> _currentTransferLegs(
    Transaction expectedDebit,
    Transaction expectedCredit,
  ) async {
    final ids = [expectedDebit.id, expectedCredit.id];
    final originals = await (db.select(
      db.transactionsTable,
    )..where((table) => table.id.isIn(ids))).get();
    final byId = {for (final row in originals) row.id: _toTransaction(row)};
    final debit = byId[expectedDebit.id];
    final credit = byId[expectedCredit.id];
    if (debit == null ||
        credit == null ||
        debit != expectedDebit ||
        credit != expectedCredit) {
      throw StateError(
        'Transaksi sudah berubah. Periksa kembali daftar pratinjau.',
      );
    }
    return (debit, credit);
  }

  Future<void> _ensureTransferUndecided(String debitId, String creditId) async {
    final decided =
        await (db.select(db.transferReviewDecisions)..where(
              (row) =>
                  row.debitId.equals(debitId) & row.creditId.equals(creditId),
            ))
            .getSingleOrNull();
    if (decided != null) throw StateError('Saran ini sudah ditinjau.');
  }

  Future<void> _recordTransferDecision(
    Transaction debit,
    Transaction credit, {
    String? transferId,
  }) async {
    await db
        .into(db.transferReviewDecisions)
        .insert(
          TransferReviewDecisionsCompanion.insert(
            debitId: debit.id,
            creditId: credit.id,
            debitSnapshot: jsonEncode(debit.toJson()),
            creditSnapshot: jsonEncode(credit.toJson()),
            transferId: Value(transferId),
            decidedAt: DateTime.now(),
          ),
        );
  }

  Future<bool> isNotificationInReviewedTransfer(int notificationId) async {
    final reference = 'notification_$notificationId';
    final row =
        await (db.select(db.transactionsTable)
              ..where(
                (table) => _transferLegMatches(
                  table.id,
                  reference,
                  reviewedOnly: true,
                ),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<bool> hasSavedTransferForLeg(String legId) async {
    final row =
        await (db.select(db.transactionsTable)
              ..where(
                (table) =>
                    table.type.equals(TransactionType.transfer.name) &
                    _transferLegMatches(table.id, legId),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Expression<bool> _transferLegMatches(
    Expression<String> column,
    String id, {
    bool reviewedOnly = false,
  }) {
    final leg = id
        .replaceAll('!', '!!')
        .replaceAll('_', '!_')
        .replaceAll('%', '!%');
    final prefix = reviewedOnly ? 'transfer!_reviewed!_' : 'transfer!_';
    final matches =
        column.like('$prefix${leg}!_%', escapeChar: '!') |
        column.like('$prefix%!_$leg', escapeChar: '!');
    if (reviewedOnly) return matches;
    return matches |
        column.like('transfer!_reviewed!_${leg}!_%', escapeChar: '!');
  }

  /// Stores a paired bank transfer and reconciles any single-leg
  /// transactions that may already have been finalized from the same
  /// notifications. All ledger and balance changes happen atomically.
  Future<bool> insertTransferAndReconcile({
    required String id,
    required Transaction debit,
    required Transaction credit,
  }) {
    final fromWallet = debit.fromWallet;
    final toWallet = credit.toWallet;
    if (fromWallet == null || toWallet == null) {
      throw StateError('Transfer tidak memiliki dompet sumber atau tujuan.');
    }

    final bank = '${debit.bank} → ${credit.bank}';
    final rawText = '${debit.rawText}\n${credit.rawText}';
    final transferTime = credit.time;

    return db.transaction(() async {
      final existingById = await getById(id);
      if (existingById != null &&
          !_isSamePairedTransfer(
            existingById,
            bank: bank,
            fromWallet: fromWallet,
            toWallet: toWallet,
            amount: debit.amount,
            rawText: rawText,
          )) {
        throw StateError('ID transfer sudah digunakan transaksi lain.');
      }

      final start = transferTime.subtract(const Duration(seconds: 5));
      final end = transferTime.add(const Duration(seconds: 5));
      final nearbyTransfers =
          await (db.select(db.transactionsTable)..where(
                (table) =>
                    table.bank.equals(bank) &
                    table.type.equals(TransactionType.transfer.name) &
                    table.fromWallet.equals(fromWallet) &
                    table.toWallet.equals(toWallet) &
                    table.amount.equals(debit.amount) &
                    table.time.isBetweenValues(start, end),
              ))
              .get();
      final exactTransfers =
          nearbyTransfers
              .where(
                (row) =>
                    _normalize(row.rawText) == _normalize(rawText) &&
                    _isSamePairedTransfer(
                      row,
                      bank: bank,
                      fromWallet: fromWallet,
                      toWallet: toWallet,
                      amount: debit.amount,
                      rawText: rawText,
                    ),
              )
              .toList()
            ..sort((a, b) => a.time.compareTo(b.time));

      // The two notification legs might already exist as ordinary rows if
      // sync/finalization completed before their counterpart was paired.
      final legRows = <String, TransactionsTableData>{};
      for (final leg in [debit, credit]) {
        final legStart = leg.time.subtract(const Duration(seconds: 5));
        final legEnd = leg.time.add(const Duration(seconds: 5));
        final candidates =
            await (db.select(db.transactionsTable)..where(
                  (table) =>
                      table.bank.equals(leg.bank) &
                      table.amount.equals(leg.amount) &
                      table.time.isBetweenValues(legStart, legEnd),
                ))
                .get();

        for (final row in candidates) {
          if (row.type != leg.type.name ||
              row.fromWallet != leg.fromWallet ||
              row.toWallet != leg.toWallet ||
              _normalize(row.rawText) != _normalize(leg.rawText)) {
            continue;
          }
          legRows[row.id] = row;
        }
      }

      for (final row in legRows.values) {
        await _applyBalanceEffect(_toTransaction(row), -1);
        await (db.delete(
          db.transactionsTable,
        )..where((table) => table.id.equals(row.id))).go();
      }

      // Keep one exact transfer row if a previous attempt already saved it;
      // remove only exact duplicates and reverse their balance effects.
      final keepExistingTransfer = exactTransfers.isNotEmpty
          ? exactTransfers.first
          : existingById;
      for (final duplicate in exactTransfers.skip(1)) {
        await _applyBalanceEffect(_toTransaction(duplicate), -1);
        await (db.delete(
          db.transactionsTable,
        )..where((table) => table.id.equals(duplicate.id))).go();
      }

      if (keepExistingTransfer != null) return false;

      await db
          .into(db.transactionsTable)
          .insert(
            TransactionsTableCompanion.insert(
              id: id,
              bank: bank,
              fromWallet: Value(fromWallet),
              toWallet: Value(toWallet),
              amount: debit.amount,
              type: TransactionType.transfer.name,
              category: TransactionCategory.transfer.name,
              rawText: rawText,
              time: transferTime,
            ),
          );
      await _applyBalanceEffect(
        Transaction(
          id: id,
          bank: bank,
          fromWallet: fromWallet,
          toWallet: toWallet,
          amount: debit.amount,
          type: TransactionType.transfer,
          category: TransactionCategory.transfer,
          rawText: rawText,
          time: transferTime,
        ),
        1,
      );
      return true;
    });
  }

  /// Returns true when [leg] is already represented by a saved paired
  /// transfer. Any stale standalone copy of that leg is removed and its
  /// balance effect is reversed before returning.
  Future<bool> reconcileIfAlreadyPaired(Transaction leg) {
    final walletId = leg.type == TransactionType.expense
        ? leg.fromWallet
        : leg.type == TransactionType.income
        ? leg.toWallet
        : null;
    if (walletId == null || leg.rawText.trim().isEmpty) {
      return Future.value(false);
    }

    final start = leg.time.subtract(const Duration(seconds: 60));
    final end = leg.time.add(const Duration(seconds: 60));
    return db.transaction(() async {
      final transferRows =
          await (db.select(db.transactionsTable)..where(
                (table) =>
                    table.type.equals(TransactionType.transfer.name) &
                    table.amount.equals(leg.amount) &
                    (leg.type == TransactionType.expense
                        ? table.fromWallet.equals(walletId)
                        : table.toWallet.equals(walletId)) &
                    table.time.isBetweenValues(start, end),
              ))
              .get();
      final normalizedLegText = _normalize(leg.rawText);
      final isCoveredByTransfer = transferRows.any(
        (row) => _normalize(row.rawText).contains(normalizedLegText),
      );
      if (!isCoveredByTransfer) return false;

      final duplicateStart = leg.time.subtract(const Duration(seconds: 5));
      final duplicateEnd = leg.time.add(const Duration(seconds: 5));
      final standaloneRows =
          await (db.select(db.transactionsTable)..where(
                (table) =>
                    table.bank.equals(leg.bank) &
                    table.amount.equals(leg.amount) &
                    table.time.isBetweenValues(duplicateStart, duplicateEnd),
              ))
              .get();
      for (final row in standaloneRows) {
        if (row.type != leg.type.name ||
            row.fromWallet != leg.fromWallet ||
            row.toWallet != leg.toWallet ||
            _normalize(row.rawText) != normalizedLegText) {
          continue;
        }
        await _applyBalanceEffect(_toTransaction(row), -1);
        await (db.delete(
          db.transactionsTable,
        )..where((table) => table.id.equals(row.id))).go();
      }
      return true;
    });
  }

  //==========================
  // WATCH
  //==========================

  Stream<List<TransactionsTableData>> watchAll() {
    return (db.select(
      db.transactionsTable,
    )..orderBy([(t) => OrderingTerm.desc(t.time)])).watch();
  }

  //==========================
  // GET
  //==========================

  Future<List<TransactionsTableData>> getAll() {
    return db.select(db.transactionsTable).get();
  }

  Future<int> recategorizeOtherTransactions(
    String Function(String rawText) categorize,
  ) async {
    return db.transaction(() async {
      final rows = await (db.select(
        db.transactionsTable,
      )..where((table) => table.category.equals('other'))).get();
      var updated = 0;
      for (final row in rows) {
        final category = categorize(row.rawText);
        if (category == 'other') continue;
        await (db.update(db.transactionsTable)
              ..where((table) => table.id.equals(row.id)))
            .write(TransactionsTableCompanion(category: Value(category)));
        updated++;
      }
      return updated;
    });
  }

  /// Repairs old Jago pocket notifications that were saved as expenses before
  /// pocket withdrawals were recognized. A same-wallet transfer has no net
  /// balance effect, so reversing the old expense restores the wallet total.
  Future<int> reconcileJagoPocketMovements() {
    return db.transaction(() async {
      final rows = await db.select(db.transactionsTable).get();
      var reconciled = 0;

      for (final row in rows) {
        if (row.bank.toLowerCase() != 'jago' ||
            row.type == TransactionType.transfer.name ||
            !JagoNotificationHelper.isPocketMovement(row.rawText)) {
          continue;
        }

        final existing = _toTransaction(row);
        final jagoWalletId = existing.fromWallet ?? existing.toWallet;
        final corrected = existing.copyWith(
          type: TransactionType.transfer,
          category: TransactionCategory.transfer,
          fromWallet: jagoWalletId,
          toWallet: jagoWalletId,
        );

        // Reverse the previously applied income/expense effect, then apply
        // the corrected internal transfer in the same database transaction.
        await _applyBalanceEffect(existing, -1);
        await _applyBalanceEffect(corrected, 1);
        await (db.update(
          db.transactionsTable,
        )..where((table) => table.id.equals(row.id))).write(
          TransactionsTableCompanion(
            type: Value(corrected.type.name),
            category: Value(corrected.category.name),
            fromWallet: Value(corrected.fromWallet),
            toWallet: Value(corrected.toWallet),
          ),
        );
        reconciled++;
      }

      return reconciled;
    });
  }

  Future<List<TransactionsTableData>> getPotentialDuplicates(
    Transaction trx, {
    Duration window = const Duration(seconds: 5),
  }) {
    final start = trx.time.subtract(window);
    final end = trx.time.add(window);

    return (db.select(db.transactionsTable)..where(
          (t) =>
              t.bank.equals(trx.bank) &
              t.amount.equals(trx.amount) &
              t.time.isBetweenValues(start, end),
        ))
        .get();
  }

  Future<List<Transaction>> getPotentialTransferLegs(
    Transaction transaction, {
    required Duration window,
  }) async {
    final oppositeType = transaction.type == TransactionType.expense
        ? TransactionType.income
        : transaction.type == TransactionType.income
        ? TransactionType.expense
        : null;
    if (oppositeType == null) return const [];

    final start = transaction.time.subtract(window);
    final end = transaction.time.add(window);
    final rows =
        await (db.select(db.transactionsTable)..where(
              (table) =>
                  table.amount.equals(transaction.amount) &
                  table.bank.equals(transaction.bank).not() &
                  table.type.equals(oppositeType.name) &
                  table.time.isBetweenValues(start, end),
            ))
            .get();
    return rows.map(_toTransaction).toList();
  }

  Future<TransactionsTableData?> getById(String id) {
    return (db.select(
      db.transactionsTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<void> updateTransaction(Transaction updated) async {
    await db.transaction(() async {
      final row = await (db.select(
        db.transactionsTable,
      )..where((table) => table.id.equals(updated.id))).getSingleOrNull();
      if (row == null) throw StateError('Transaksi tidak ditemukan.');

      final current = Transaction(
        id: row.id,
        bank: row.bank,
        fromWallet: row.fromWallet,
        toWallet: row.toWallet,
        amount: row.amount,
        type: TransactionType.values.byName(row.type),
        category: TransactionCategory.values.byName(row.category),
        rawText: row.rawText,
        time: row.time,
      );
      final balanceEffectChanged =
          current.amount != updated.amount ||
          current.type != updated.type ||
          current.fromWallet != updated.fromWallet ||
          current.toWallet != updated.toWallet;

      if (balanceEffectChanged) {
        await _applyBalanceEffect(current, -1);
        await _applyBalanceEffect(updated, 1);
      }

      await (db.update(
        db.transactionsTable,
      )..where((table) => table.id.equals(updated.id))).write(
        TransactionsTableCompanion(
          fromWallet: Value(updated.fromWallet),
          toWallet: Value(updated.toWallet),
          amount: Value(updated.amount),
          type: Value(updated.type.name),
          category: Value(updated.category.name),
          time: Value(updated.time),
        ),
      );
    });
  }

  //==========================
  // DELETE
  //==========================

  Future<bool> delete(String id) async {
    return db.transaction(() async {
      final row = await (db.select(
        db.transactionsTable,
      )..where((table) => table.id.equals(id))).getSingleOrNull();
      if (row == null) return false;

      await _applyBalanceEffect(_toTransaction(row), -1);
      await (db.delete(
        db.transactionsTable,
      )..where((table) => table.id.equals(id))).go();
      return true;
    });
  }

  Stream<List<Map<String, dynamic>>> watchNotificationReviewRequests() => db
      .select(db.notificationReviewRequests)
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            Map<String, dynamic>.from(jsonDecode(row.payload) as Map),
        ],
      );

  Future<void> requestNotificationReview(int id, Map data) async {
    await db
        .into(db.notificationReviewRequests)
        .insertOnConflictUpdate(
          NotificationReviewRequestsCompanion.insert(
            notificationId: Value(id),
            payload: jsonEncode({
              'id': id,
              'packageName': (data['packageName'] ?? '').toString(),
              'title': (data['title'] ?? '').toString(),
              'text': (data['text'] ?? '').toString(),
              'timestamp': (data['timestamp'] as num).toInt(),
            }),
          ),
        );
  }

  Future<void> clearNotificationReview(int id) async {
    await (db.delete(
      db.notificationReviewRequests,
    )..where((row) => row.notificationId.equals(id))).go();
  }

  Future<void> _clearReviewByTransactionId(String id) async {
    final notificationId = int.tryParse(id.replaceFirst('notification_', ''));
    if (notificationId != null) await clearNotificationReview(notificationId);
  }

  Future<void> saveReviewedNotification(
    Transaction transaction, {
    required String originalText,
  }) {
    return db.transaction(() async {
      await _checkReviewAvailable(transaction.id);
      if (await isIgnoredNotification(originalText)) {
        throw StateError('Notifikasi sudah ditandai bukan transaksi.');
      }
      final walletId = switch (transaction.type) {
        TransactionType.expense => transaction.fromWallet,
        TransactionType.income => transaction.toWallet,
        TransactionType.transfer => null,
      };
      final wallet =
          await (db.select(db.walletTable)..where(
                (table) =>
                    table.id.equals(walletId ?? '') & table.active.equals(true),
              ))
              .getSingleOrNull();
      if (wallet == null) throw StateError('Pilih dompet aktif.');
      if (!await insert(transaction)) {
        throw StateError('Transaksi yang sama sudah tercatat.');
      }
      await _applyBalanceEffect(transaction, 1);
      await _clearReviewByTransactionId(transaction.id);
    });
  }

  Future<bool> hasReviewedNotification(String id) async {
    final row = await (db.select(
      db.transactionsTable,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
    return row?.rawText.endsWith('\n$reviewedNotificationMarker') ?? false;
  }

  Future<void> dismissNotification(String id, String body) {
    return db.transaction(() async {
      await _checkReviewAvailable(id);
      final normalized = _normalize(body).toLowerCase();
      if (normalized.isEmpty) throw StateError('Pesan notifikasi kosong.');
      await db
          .into(db.ignoredNotificationRulesTable)
          .insertOnConflictUpdate(
            IgnoredNotificationRulesTableCompanion.insert(
              normalizedText: normalized,
              createdAt: DateTime.now(),
            ),
          );
      await _clearReviewByTransactionId(id);
    });
  }

  Stream<Set<String>> watchIgnoredNotificationTexts() => db
      .select(db.ignoredNotificationRulesTable)
      .watch()
      .map((rows) => rows.map((row) => row.normalizedText).toSet());

  bool matchesIgnoredNotification(String body, Set<String> ignoredTexts) =>
      ignoredTexts.contains(_normalize(body).toLowerCase());

  Future<void> _checkReviewAvailable(String id) async {
    final recorded =
        await (db.select(db.transactionsTable)
              ..where(
                (table) =>
                    table.id.equals(id) | _transferLegMatches(table.id, id),
              )
              ..limit(1))
            .getSingleOrNull();
    if (recorded != null) throw StateError('Transaksi sudah tercatat.');
    final pending = await (db.select(
      db.pendingTransactionsTable,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
    if (pending != null) {
      throw StateError(
        'Notifikasi sedang diproses. Coba lagi setelah antrean selesai.',
      );
    }
  }

  /// Removes a notification transaction, reverses its wallet effect, and
  /// remembers each exact notification line so it is not recorded again.
  Future<bool> markNotTransaction(String id) async {
    return db.transaction(() async {
      final row = await (db.select(
        db.transactionsTable,
      )..where((table) => table.id.equals(id))).getSingleOrNull();
      if (row == null) return false;

      final notificationLines = row.rawText
          .split(RegExp(r'\r?\n'))
          .map((line) => _normalize(line).toLowerCase())
          .where((line) => line.isNotEmpty)
          .toSet();
      for (final normalizedText in notificationLines) {
        final existing =
            await (db.select(db.ignoredNotificationRulesTable)..where(
                  (table) => table.normalizedText.equals(normalizedText),
                ))
                .getSingleOrNull();
        if (existing != null) continue;
        await db
            .into(db.ignoredNotificationRulesTable)
            .insert(
              IgnoredNotificationRulesTableCompanion.insert(
                normalizedText: normalizedText,
                createdAt: DateTime.now(),
              ),
            );
      }

      await _applyBalanceEffect(_toTransaction(row), -1);
      await (db.delete(
        db.transactionsTable,
      )..where((table) => table.id.equals(id))).go();
      return true;
    });
  }

  Future<bool> isIgnoredNotification(String rawText) async {
    final normalizedText = _normalize(rawText).toLowerCase();
    if (normalizedText.isEmpty) return false;
    final rule =
        await (db.select(db.ignoredNotificationRulesTable)
              ..where((table) => table.normalizedText.equals(normalizedText)))
            .getSingleOrNull();
    return rule != null;
  }

  Future<int> removeJagoPromotionalTransactions() async {
    return db.transaction(() async {
      final rows = await (db.select(
        db.transactionsTable,
      )..where((table) => table.bank.equals('Jago'))).get();
      var removed = 0;

      for (final row in rows) {
        if (!JagoNotificationHelper.isPromotional(row.rawText)) continue;

        final transaction = Transaction(
          id: row.id,
          bank: row.bank,
          fromWallet: row.fromWallet,
          toWallet: row.toWallet,
          amount: row.amount,
          type: TransactionType.values.byName(row.type),
          category: TransactionCategory.values.byName(row.category),
          rawText: row.rawText,
          time: row.time,
        );
        await _applyBalanceEffect(transaction, -1);
        await (db.delete(
          db.transactionsTable,
        )..where((table) => table.id.equals(row.id))).go();
        removed++;
      }

      return removed;
    });
  }

  /// Removes one previously saved duplicate pair for the reported GoPay
  /// Google Play charge, preserving the initial payment notification.
  /// The receipt's expense effect is reversed in the same database transaction.
  Future<int> reconcileReportedGoPayGooglePlayDuplicate() {
    return db.transaction(() async {
      final rows =
          await (db.select(db.transactionsTable)..where(
                (table) =>
                    table.amount.equals(8880) &
                    table.type.equals(TransactionType.expense.name),
              ))
              .get();
      final initialNotices = rows
          .where(
            (row) =>
                row.bank.toLowerCase() == 'gopay' &&
                _isGoPayGooglePlayInitialPayment(row.rawText),
          )
          .toList();
      final receiptNotices = rows
          .where(
            (row) =>
                row.bank.toLowerCase() == 'gopay' &&
                _isGoPayGooglePlayReceipt(row.rawText),
          )
          .toList();

      TransactionsTableData? duplicateReceipt;
      TransactionsTableData? survivor;
      var closestDifference = const Duration(days: 1);
      for (final initial in initialNotices) {
        for (final receipt in receiptNotices) {
          if (initial.id == receipt.id ||
              initial.fromWallet != receipt.fromWallet) {
            continue;
          }
          final difference = initial.time.difference(receipt.time);
          final differenceMs = difference.inMilliseconds.abs();
          if (differenceMs > const Duration(minutes: 2).inMilliseconds ||
              differenceMs >= closestDifference.inMilliseconds) {
            continue;
          }
          closestDifference = Duration(milliseconds: differenceMs);
          duplicateReceipt = receipt;
          survivor = initial;
        }
      }

      final matchedReceipt = duplicateReceipt;
      final matchedSurvivor = survivor;
      if (matchedReceipt == null || matchedSurvivor == null) return 0;

      await _applyBalanceEffect(_toTransaction(matchedReceipt), -1);
      final mergedText = NotificationTextMerger.merge(
        matchedSurvivor.rawText,
        matchedReceipt.rawText,
      );
      await (db.update(db.transactionsTable)
            ..where((table) => table.id.equals(matchedSurvivor.id)))
          .write(TransactionsTableCompanion(rawText: Value(mergedText)));
      await (db.delete(
        db.transactionsTable,
      )..where((table) => table.id.equals(matchedReceipt.id))).go();
      return 1;
    });
  }

  Future<void> updateGoPayJagoDetails(Transaction transaction) async {
    await (db.update(
      db.transactionsTable,
    )..where((table) => table.id.equals(transaction.id))).write(
      TransactionsTableCompanion(
        category: Value(transaction.category.name),
        rawText: Value(transaction.rawText),
      ),
    );
  }

  Future<int> reconcileLegacyGoPayJagoTriples() => db.transaction(() async {
    final table = db.transactionsTable;
    final rows =
        await (db.select(table)
              ..where(
                (t) =>
                    t.id.like('notification%') &
                    t.type.equals(TransactionType.expense.name) &
                    t.fromWallet.isNotNull() &
                    (t.bank.equals('Jago') | t.bank.equals('GoPay')),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.time)]))
            .get();
    final receipts = rows
        .where(
          (r) =>
              r.bank == 'GoPay' && GoPayJagoPayment.receipt(r.rawText) != null,
        )
        .toList();
    final debits = rows
        .where(
          (r) =>
              r.bank == 'Jago' &&
              GoPayJagoPayment.receipt(r.rawText) == null &&
              GoPayJagoPayment.isBankDebit(r.rawText),
        )
        .toList();
    bool nearby(TransactionsTableData a, TransactionsTableData b) =>
        a.amount == b.amount &&
        a.time.difference(b.time).abs() <= GoPayJagoPayment.window;

    final duplicate = DuplicateTransactionUseCase();
    var removed = 0;
    for (final debit in debits) {
      final candidates = receipts
          .where((receipt) => nearby(receipt, debit))
          .toList();
      if (candidates.length != 2) continue;
      final first = candidates.first;
      final second = candidates.last;
      if (first.fromWallet != second.fromWallet ||
          !duplicate.sameNotificationText(first.rawText, second.rawText) ||
          first.time.difference(second.time).abs() >
              GoPayJagoPayment.repeatedReceiptWindow ||
          debits.any(
            (other) =>
                other.id != debit.id && candidates.any((r) => nearby(other, r)),
          )) {
        continue;
      }
      await updateGoPayJagoDetails(
        duplicate.enrichGoPayJago(_toTransaction(debit), _toTransaction(first)),
      );
      for (final receipt in candidates) {
        await delete(receipt.id);
        receipts.remove(receipt);
        removed++;
      }
    }
    return removed;
  });

  Future<void> appendNotificationText(String id, String additionalText) async {
    final row = await (db.select(
      db.transactionsTable,
    )..where((table) => table.id.equals(id))).getSingleOrNull();
    if (row == null) return;

    final merged = NotificationTextMerger.merge(row.rawText, additionalText);
    if (merged == row.rawText) return;
    await (db.update(db.transactionsTable)
          ..where((table) => table.id.equals(id)))
        .write(TransactionsTableCompanion(rawText: Value(merged)));
  }

  bool _isGoPayGooglePlayInitialPayment(String text) {
    final lower = text.toLowerCase();
    return lower.contains('kamu baru aja bayar') &&
        lower.contains('ke google play') &&
        lower.contains('gopay saldo');
  }

  bool _isGoPayGooglePlayReceipt(String text) {
    final lower = text.toLowerCase();
    return lower.contains('kamu sudah melakukan transaksi gopay') &&
        lower.contains('di google play');
  }

  Future<void> reconcileDuplicateNotifications({
    required List<Transaction> matches,
    required Transaction corrected,
  }) async {
    if (matches.isEmpty) return;

    await db.transaction(() async {
      final matchIds = matches.map((item) => item.id).toList();
      final rows = await (db.select(
        db.transactionsTable,
      )..where((table) => table.id.isIn(matchIds))).get();
      final currentMatches = rows
          .where(
            (row) =>
                row.bank == corrected.bank &&
                row.amount == corrected.amount &&
                _normalize(row.rawText) == _normalize(corrected.rawText) &&
                row.time.difference(corrected.time).inSeconds.abs() <= 5,
          )
          .map(
            (row) => Transaction(
              id: row.id,
              bank: row.bank,
              fromWallet: row.fromWallet,
              toWallet: row.toWallet,
              amount: row.amount,
              type: TransactionType.values.byName(row.type),
              category: TransactionCategory.values.byName(row.category),
              rawText: row.rawText,
              time: row.time,
            ),
          )
          .toList();
      if (currentMatches.isEmpty) return;

      final survivorId = currentMatches.first.id;

      for (final existing in currentMatches) {
        await _applyBalanceEffect(existing, -1);
      }
      await _applyBalanceEffect(corrected, 1);

      await (db.update(
        db.transactionsTable,
      )..where((table) => table.id.equals(survivorId))).write(
        TransactionsTableCompanion(
          type: Value(corrected.type.name),
          category: Value(corrected.category.name),
          fromWallet: Value(corrected.fromWallet),
          toWallet: Value(corrected.toWallet),
        ),
      );

      for (final duplicate in currentMatches.skip(1)) {
        await (db.delete(
          db.transactionsTable,
        )..where((table) => table.id.equals(duplicate.id))).go();
      }
    });
  }

  Future<void> _applyBalanceEffect(
    Transaction transaction,
    int multiplier,
  ) async {
    final amount = transaction.amount * multiplier;
    switch (transaction.type) {
      case TransactionType.income:
        if (transaction.toWallet != null) {
          await _changeBalance(transaction.toWallet!, amount);
        }
        break;
      case TransactionType.expense:
        if (transaction.fromWallet != null) {
          await _changeBalance(transaction.fromWallet!, -amount);
        }
        break;
      case TransactionType.transfer:
        if (transaction.fromWallet != null) {
          await _changeBalance(transaction.fromWallet!, -amount);
        }
        if (transaction.toWallet != null) {
          await _changeBalance(transaction.toWallet!, amount);
        }
        break;
    }
  }

  Transaction _toTransaction(TransactionsTableData row) => Transaction(
    id: row.id,
    bank: row.bank,
    fromWallet: row.fromWallet,
    toWallet: row.toWallet,
    amount: row.amount,
    type: TransactionType.values.byName(row.type),
    category: TransactionCategory.values.byName(row.category),
    rawText: row.rawText,
    time: row.time,
  );

  bool _isSamePairedTransfer(
    TransactionsTableData row, {
    required String bank,
    required String fromWallet,
    required String toWallet,
    required int amount,
    required String rawText,
  }) =>
      row.bank == bank &&
      row.type == TransactionType.transfer.name &&
      row.fromWallet == fromWallet &&
      row.toWallet == toWallet &&
      row.amount == amount &&
      _normalize(row.rawText) == _normalize(rawText);

  Future<void> _changeBalance(String walletId, int delta) async {
    final wallet = await (db.select(
      db.walletTable,
    )..where((table) => table.id.equals(walletId))).getSingleOrNull();
    if (wallet == null) return;
    await (db.update(db.walletTable)
          ..where((table) => table.id.equals(walletId)))
        .write(WalletTableCompanion(balance: Value(wallet.balance + delta)));
  }

  String _normalize(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();

  Future<void> deleteAll() async {
    await db.delete(db.transactionsTable).go();
  }

  //==========================
  // EXISTS
  //==========================

  Future<bool> exists(String id) async {
    final result = await (db.select(
      db.transactionsTable,
    )..where((t) => t.id.equals(id))).get();

    return result.isNotEmpty;
  }

  Future<List<TransactionsTableData>> getByWallet(String walletId) {
    return (db.select(db.transactionsTable)..where(
          (t) => t.fromWallet.equals(walletId) | t.toWallet.equals(walletId),
        ))
        .get();
  }
}
