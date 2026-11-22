import 'package:auto_finance/features/transaction/domain/entities/parser_result.dart';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/usecases/parser/parser_dispatcher.dart';
import 'package:auto_finance/features/local_ai/data/services/local_ai_transaction_parser.dart';

class TransactionPipelineUseCase {
  final ParserDispatcher _dispatcher = ParserDispatcher();
  final LocalAiTransactionParser _localAiParser = LocalAiTransactionParser();

  TransactionPipelineUseCase({
    Future<bool?> Function(Map, ParserResult)? verifyJago,
  }) : _verifyJago = verifyJago ?? LocalAiTransactionParser().verifyTransaction;

  final Future<bool?> Function(Map, ParserResult) _verifyJago;

  static final _reward = RegExp(r'\b(?:bonus|cashback|promo)\b');
  static final _offer = RegExp(
    r'\b(?:dapetin|dapatkan|dapatin|klaim|raih|nikmati)\s+(?:hadiah\s+)?'
    r'(?:bonus|cashback|promo)\b',
  );
  static final _completed = RegExp(
    r'\b(?:pembayaran berhasil|berhasil dibayar|telah membayar|membayar rp|'
    r'transfer berhasil|telah mengirim|menerima rp|telah diterima|'
    r'(?:bonus|cashback) (?:telah |sudah )?(?:diterima|dikreditkan|masuk))\b',
  );

  Future<({Transaction? transaction, bool needsReview})> call(Map data) async {
    print("🔵 PIPELINE START");
    print("🔵 DATA => $data");

    var result = _dispatcher.parse(data);
    final packageName = (data['packageName'] ?? '').toString();
    if (result == null &&
        !_dispatcher.recognizesPackage(packageName) &&
        (data['walletBank'] ?? '').toString().isNotEmpty) {
      result = await _localAiParser.parse(data);
    }

    if (result == null) {
      print("❌ PIPELINE RESULT NULL");
      return (transaction: null, needsReview: false);
    }

    if (packageName.toLowerCase().contains('jago')) {
      final message = '${data['title'] ?? ''} ${data['text'] ?? ''}'
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ');
      final offer = _offer.hasMatch(message);
      if (offer && !_completed.hasMatch(message)) {
        return (transaction: null, needsReview: false);
      }
      if (offer ||
          (_reward.hasMatch(message) && !_completed.hasMatch(message))) {
        final verified = await _verifyJago(data, result);
        if (verified == false) {
          print('JAGO AI REVIEW: NON_TRANSACTION');
          return (transaction: null, needsReview: false);
        }
        if (verified != true || offer) {
          print('JAGO AI REVIEW: WAITING_REVIEW');
          return (transaction: null, needsReview: true);
        }
        print('JAGO AI REVIEW: CONFIRMED');
      }
    }

    print(
      "✅ PARSER SUCCESS => "
      "${result.bank} | "
      "${result.amount} | "
      "${result.type} | "
      "${result.category}",
    );

    final rawNotificationId = data['id'];
    final notificationIdentity = rawNotificationId == null
        ? sha256
              .convert(
                utf8.encode(
                  '${data['packageName']}|${data['timestamp']}|${data['title']}|${data['text']}',
                ),
              )
              .toString()
        : rawNotificationId.toString();
    final transaction = Transaction(
      id: 'notification_$notificationIdentity',
      bank: result.bank,
      fromWallet: null,
      toWallet: null,
      amount: result.amount,
      type: result.type,
      category: result.category,
      rawText: result.rawText,
      time: result.time,
    );

    print(
      "✅ TRANSACTION CREATED => "
      "${transaction.id} | "
      "${transaction.amount}",
    );

    return (transaction: transaction, needsReview: false);
  }
}
