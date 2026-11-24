class GoPayJagoPayment {
  static const window = Duration(seconds: 60);
  static const repeatedReceiptWindow = Duration(seconds: 30);

  static final _receipt = RegExp(
    r'^kamu baru aja bayar rp\s*[\d.]+ ke .+? (?:pake|pakai|menggunakan) jago[.!]?$',
    caseSensitive: false,
  );
  static final _debit = RegExp(
    r'^kamu telah melakukan transaksi sebesar rp\s*[\d.]+ melalui gopay(?:[.!]|$)',
    caseSensitive: false,
  );

  static String? receipt(String text) {
    for (final line in text.split('\n')) {
      if (_receipt.hasMatch(line.trim())) return line.trim();
    }
    return null;
  }

  static bool isBankDebit(String text) =>
      text.split('\n').any((line) => _debit.hasMatch(line.trim()));
}
