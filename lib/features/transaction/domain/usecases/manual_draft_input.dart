import '../entities/transaction_categories.dart';
import '../entities/transaction_type.dart';
import 'categorize_transaction.dart';

class ManualDraftInput {
  static final _number = RegExp(
    r'(?<![\p{L}\p{N}.,/:-])(?:(rp\.?|idr)\s*)?'
    r'(\d{1,3}(?:\.\d{3})+|\d+(?:[.,]\d+)?)'
    r'(?:\s*(juta|ribu|jt|rb|k))?(?![\p{L}\p{N}]|[.,/:-]\d)',
    caseSensitive: false,
    unicode: true,
  );
  static final _expense = RegExp(
    r'\b(?:bayar|membayar|beli|membeli|keluar|pengeluaran|jajan)\b',
    caseSensitive: false,
  );
  static final _income = RegExp(
    r'\b(?:terima|menerima|pemasukan|gajian|gaji masuk|uang masuk'
    r'|dapat uang|dapet uang|refund|reimburse(?:ment)?|cashback'
    r'|uang\s+[^,\d]+\s+masuk|(?:aku|saya|kami|gue|gw)\s+dibayar'
    r'|(?:klien|pelanggan)\s+melunasi)\b',
    caseSensitive: false,
  );
  static final _excluded = RegExp(
    r'\b(?:belum|besok|lusa|simulasi|estimasi|anggaran|antar\s+(?:dompet|rekening)'
    r'|pindah\s+(?:saldo|dana)|rencana|mau|promo|gratis|penawaran)\b',
    caseSensitive: false,
  );
  static final _timeWords = RegExp(
    r'\b(?:kemarin|tanggal|tgl|jam|pukul|senin|selasa|rabu|kamis|jumat|sabtu|minggu)\b',
  );
  static final _clock = RegExp(
    r'(?:\b(?:jam|pukul)\s+(\d{1,2})(?:(?:[:.])(\d{2}))?|(?<![\d/])\b(\d{1,2}):(\d{2}))'
    r'(?:\s+(pagi|siang|sore|malam))?(?![\w]|[:.]\d)',
  );
  static final _date = RegExp(
    r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b'
    r'|\b(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b',
  );
  static const _months = [
    'januari',
    'februari',
    'maret',
    'april',
    'mei',
    'juni',
    'juli',
    'agustus',
    'september',
    'oktober',
    'november',
    'desember',
  ];
  static final _namedDate = RegExp(
    r'\b(\d{1,2})\s+(' + _months.join('|') + r')(?:\s+(\d{4}))?\b',
  );
  static final _dayOfMonth = RegExp(r'\b(?:tanggal|tgl)\s+(\d{1,2})\b');
  static final _quantity = RegExp(
    r'^\s+(?:buah|pcs|pieces|kg|gram|liter|botol|bungkus|porsi|lembar|pasang|orang|roti)\b',
  );
  static final _categories = <TransactionCategory, RegExp>{
    TransactionCategory.housing: RegExp(
      r'\b(?:kos|kost|kontrakan|sewa rumah)\b',
    ),
    TransactionCategory.food: RegExp(
      r'\b(?:makan|minum|ngopi|sarapan|kopi|roti)\b',
    ),
    TransactionCategory.shopping: RegExp(
      r'\b(?:odol|pasta gigi|sabun|sampo|belanja bulanan)\b',
    ),
    TransactionCategory.health: RegExp(r'\b(?:obat|vitamin|dokter)\b'),
    TransactionCategory.entertainment: RegExp(r'\b(?:bioskop|konser)\b'),
  };

  static ({
    int? amount,
    String? amountText,
    int? amountStart,
    TransactionType? type,
    TransactionCategory category,
    bool excluded,
    bool hasExplicitTime,
    bool invalidTime,
    DateTime? time,
  })
  read(String input, {DateTime? now}) {
    final text = input.toLowerCase().trim();
    final dates = _date.allMatches(text).toList();
    final namedDates = _namedDate.allMatches(text).toList();
    final clocks = _clock.allMatches(text).toList();
    final days = _dayOfMonth.allMatches(text).toList();
    final timeParts = [...dates, ...namedDates, ...clocks, ...days];
    final resolvedTime = _resolveTime(
      text,
      now ?? DateTime.now(),
      dates,
      namedDates,
      clocks,
      days,
    );
    final numbers = _number.allMatches(text).where((match) {
      if (timeParts.any(
        (part) => match.start >= part.start && match.end <= part.end,
      ))
        return false;
      if (RegExp(r'^\s*%').hasMatch(text.substring(match.end))) return false;
      return match.group(1) != null ||
          match.group(3) != null ||
          !_quantity.hasMatch(text.substring(match.end));
    }).toList();
    final number = numbers.length == 1 ? numbers.single : null;
    final amount =
        number == null ||
            RegExp(r'[-−]\s*$').hasMatch(text.substring(0, number.start))
        ? null
        : _amount(number);

    final customCategory = _categories.entries
        .where((entry) => entry.value.hasMatch(text))
        .firstOrNull
        ?.key;
    final category = customCategory ?? CategorizeTransactionUseCase()(text);
    final income = _income.hasMatch(text);
    final expense = _expense.hasMatch(text);
    final type = switch ((income, expense)) {
      (true, false) => TransactionType.income,
      (false, true) => TransactionType.expense,
      (true, true) => null,
      (false, false) when category == TransactionCategory.salary =>
        TransactionType.income,
      (false, false)
          when transactionCategoriesFor(
                TransactionType.expense,
              ).contains(category) &&
              category != TransactionCategory.other =>
        TransactionType.expense,
      _ => null,
    };
    return (
      amount: amount,
      amountText: amount == null
          ? null
          : input.trim().substring(number!.start, number.end),
      amountStart: amount == null ? null : number!.start,
      type: type,
      category: category,
      excluded:
          _excluded.hasMatch(text) ||
          (category == TransactionCategory.transfer && !income),
      hasExplicitTime: timeParts.isNotEmpty || _timeWords.hasMatch(text),
      invalidTime: timeParts.isNotEmpty && resolvedTime == null,
      time: resolvedTime,
    );
  }

  static DateTime? _resolveTime(
    String text,
    DateTime now,
    List<RegExpMatch> dates,
    List<RegExpMatch> namedDates,
    List<RegExpMatch> clocks,
    List<RegExpMatch> days,
  ) {
    if (dates.length + namedDates.length > 1 ||
        clocks.length > 1 ||
        days.length > 1)
      return null;
    final yesterday = RegExp(r'\bkemarin\b').hasMatch(text);
    final weekdays = const [
      'senin',
      'selasa',
      'rabu',
      'kamis',
      'jumat',
      'sabtu',
      'minggu',
    ];
    final weekday = weekdays.indexWhere(
      (day) => RegExp(r'\b' + day + r'\b').hasMatch(text),
    );
    if (dates.isEmpty &&
        namedDates.isEmpty &&
        days.isEmpty &&
        clocks.isEmpty &&
        !yesterday &&
        weekday < 0)
      return null;
    final offset = yesterday
        ? 1
        : weekday < 0
        ? 0
        : (now.weekday - weekday - 1) % 7;
    final relative = DateTime(now.year, now.month, now.day - offset);
    final date = dates.firstOrNull;
    final namedDate = namedDates.firstOrNull;
    final year =
        int.tryParse(
          date?.group(1) ?? date?.group(6) ?? namedDate?.group(3) ?? '',
        ) ??
        relative.year;
    final month =
        int.tryParse(date?.group(2) ?? date?.group(5) ?? '') ??
        (namedDate == null
            ? relative.month
            : _months.indexOf(namedDate.group(2)!) + 1);
    final day =
        int.tryParse(
          date?.group(3) ??
              date?.group(4) ??
              namedDate?.group(1) ??
              days.firstOrNull?.group(1) ??
              '',
        ) ??
        relative.day;
    final clock = clocks.firstOrNull;
    var hour =
        int.tryParse(clock?.group(1) ?? clock?.group(3) ?? '') ?? now.hour;
    final minute =
        int.tryParse(clock?.group(2) ?? clock?.group(4) ?? '') ??
        (clock == null ? now.minute : 0);
    final period = clock?.group(5);
    if (hour < 12 &&
        (period == 'siang' || period == 'sore' || period == 'malam'))
      hour += 12;
    if (hour == 24 || hour > 23 || minute > 59) return null;
    final resolved = DateTime(year, month, day, hour, minute);
    return resolved.year == year &&
            resolved.month == month &&
            resolved.day == day
        ? resolved
        : null;
  }

  static int? _amount(RegExpMatch match) {
    final text = match.group(2)!;
    final suffix = match.group(3);
    final grouped = RegExp(r'^\d{1,3}(?:\.\d{3})+$').hasMatch(text);
    final number = grouped
        ? text.replaceAll('.', '')
        : text.replaceAll(',', '.');
    final multiplier = switch (suffix) {
      'juta' || 'jt' => 1000000,
      'ribu' || 'rb' || 'k' => 1000,
      _ => 1,
    };
    if (multiplier == 1) {
      final amount = int.tryParse(number);
      return amount != null && amount > 0 ? amount : null;
    }
    final amount = (double.tryParse(number) ?? 0) * multiplier;
    return amount > 0 &&
            amount < 9007199254740992 &&
            amount == amount.truncateToDouble()
        ? amount.toInt()
        : null;
  }

  static bool containsPhrase(String input, String phrase) {
    final words = RegExp(r'[\p{L}\p{N}]+', unicode: true);
    String normalize(String text) => words
        .allMatches(text.toLowerCase())
        .map((match) => match.group(0))
        .join(' ');
    final key = normalize(phrase);
    return key.isNotEmpty && ' ${normalize(input)} '.contains(' $key ');
  }

  static String description(
    String input,
    String suggestion,
    String amountText, {
    int? amountStart,
  }) {
    final withoutAmount = amountStart == null
        ? input.replaceFirst(
            RegExp(RegExp.escape(amountText), caseSensitive: false),
            ' ',
          )
        : input.replaceRange(amountStart, amountStart + amountText.length, ' ');
    final cleaned = withoutAmount.replaceAll(RegExp(r'[\s,]+'), ' ').trim();
    if (containsPhrase(cleaned, suggestion)) return suggestion.trim();
    return cleaned.isEmpty ? 'Transaksi' : cleaned;
  }
}
