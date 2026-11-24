import 'package:auto_finance/core/helpers/gopay_jago_payment.dart';
import 'package:auto_finance/features/transaction/domain/entities/parser_result.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/parser/base_parser.dart';

class GopayParser extends BaseParser {
  ParserResult? parse(Map data) {
    final text = (data["text"] ?? "").toString();

    final match = RegExp(r'Rp([\d\.]+)').firstMatch(text);

    if (match == null) return null;

    final amount = int.parse(match.group(1)!.replaceAll(".", ""));

    final usesJago = GoPayJagoPayment.receipt(text) != null;
    return ParserResult(
      bank: usesJago ? "Jago" : "GoPay",
      amount: amount,
      type: usesJago ? TransactionType.expense : classifier(text),
      category: categorizer(text),
      rawText: text,
      time: DateTime.fromMillisecondsSinceEpoch(
        (data["timestamp"] as num).toInt(),
      ),
    );
  }
}
