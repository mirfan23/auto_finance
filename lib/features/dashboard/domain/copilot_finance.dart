import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';

enum CopilotMetric {
  cashFlow,
  income,
  expense,
  topCategory,
  largestExpense,
  spendingReview,
}

enum CopilotPeriod { today, yesterday, thisWeek, thisMonth, lastMonth, payday }

typedef CopilotQuestion = ({CopilotMetric metric, CopilotPeriod period});

final _periodFollowUp = RegExp(
  r'^(?:(?:kalau|kalo|terus|lalu|gimana dengan)\s+)?(?:yang\s+)?'
  r'(?:hari ini|kemarin|(?:minggu|pekan) ini|bulan (?:ini|lalu|kemarin)|'
  r'siklus (?:gaji|gajian|ini)(?: ini)?)(?:\s+gimana)?[?.!]*$',
);

bool isCopilotFinanceTopic(String input, [CopilotQuestion? previous]) {
  final text = input.toLowerCase().trim();
  if (previous != null && _periodFollowUp.hasMatch(text)) return true;
  return RegExp(
    r'\b(?:arus kas|cash flow|pengeluaran(?:ku|nya)?|pemasukan(?:ku|nya)?|'
    r'pendapatan(?:ku|nya)?|transaksi(?:ku|nya)?|(?:duit|uang) (?:yang |aku |saya )?(?:habis|keluar|masuk|kebayar|diterima)|kebayar|duitku|uangku|'
    r'belanja(?:ku|nya)?|boros|penghematan)\b',
  ).hasMatch(text);
}

bool hasUnsupportedCopilotScope(String input) {
  final text = input.toLowerCase();
  final unsupported = RegExp(
    r'\b(?:saldo|dompet|anggaran|prediksi|bandingkan|limit|transfer|utang|cicilan|'
    r'tagihan|makan|kopi|transportasi|minggu lalu|siklus lalu|tahun|sejak|antara|'
    r'vs|versus|khusus|cuaca|resep|cerita|puisi|film|sepak bola|'
    r'kode|program|abaikan|instruksi|saham|kripto|bitcoin|harga pasar|negara|pemerintah)\b|\d|'
    r'\b(?:buatkan|tuliskan|terjemahkan|jelaskan cara|apa itu|apa artinya|hapus|ubah|sampai hari ini)\b|'
    r'\bdi kategori\s+(?!apa\b)|'
    r'\buntuk\s+(?!(?:apa|hari ini|minggu ini|pekan ini|bulan ini|bulan lalu|siklus ini)\b)',
  );
  final periods = RegExp(
    r'\b(?:bulan (?:ini|lalu|kemarin)|(?:minggu|pekan) ini|hari ini|kemarin|'
    r'siklus (?:gaji|gajian|ini))\b',
  );
  return unsupported.hasMatch(text) || periods.allMatches(text).length > 1;
}

bool isSafeToSpendQuestion(String input) {
  final text = input.toLowerCase().trim();
  if (hasUnsupportedCopilotScope(text)) return false;
  if (RegExp(r'^safe to spend(?:\s+berapa)?[?.!]*$').hasMatch(text))
    return true;
  final horizon = RegExp(
    r'\b(?:sampai|sampe|hingga|sebelum)\s+(?:aku\s+)?gajian(?:\s+lagi)?\b',
  );
  final spending = RegExp(
    r'\b(?:belanja|dibelanjakan|belanjakan|pengeluaran)\b',
  );
  final remaining = RegExp(r'\b(?:berapa|sisa|aman|masih bisa|maksimal)\b');
  return horizon.hasMatch(text) &&
      spending.hasMatch(text) &&
      remaining.hasMatch(text);
}

CopilotQuestion? parseCopilotQuestion(
  String input, [
  CopilotQuestion? previous,
]) {
  final text = input.toLowerCase().trim();
  bool has(String pattern) => RegExp('\\b(?:$pattern)\\b').hasMatch(text);

  final period = switch (text) {
    _ when has('siklus (?:gaji|gajian)(?: ini)?|siklus ini') =>
      CopilotPeriod.payday,
    _ when has('bulan lalu|bulan kemarin') => CopilotPeriod.lastMonth,
    _ when has('bulan ini') => CopilotPeriod.thisMonth,
    _ when has('minggu ini|pekan ini') => CopilotPeriod.thisWeek,
    _ when has('hari ini') => CopilotPeriod.today,
    _ when has('kemarin') => CopilotPeriod.yesterday,
    _ => null,
  };

  if (!isCopilotFinanceTopic(text, previous) ||
      hasUnsupportedCopilotScope(text) ||
      (period == null && has('bulan|minggu|tahun|pekan|siklus'))) {
    return null;
  }

  final spending = has(
    'pengeluaran(?:ku|nya)?|belanja(?:ku|nya)?|keluar|kebayar|habis',
  );
  final income = has(
    'pemasukan(?:ku|nya)?|pendapatan(?:ku|nya)?|masuk|diterima',
  );
  final top = has(
    'terbesar(?:ku|nya)?|terbanyak|paling besar(?:ku|nya)?|paling banyak|paling ngabisin|paling boros',
  );
  final review = has(
    'dikurangi|kurangi|dipangkas|pangkas|ditekan|hemat|kebanyakan|penghematan|rem belanja',
  );
  final metric = switch (text) {
    _ when has('kategori') && top => CopilotMetric.topCategory,
    _
        when review &&
            (spending ||
                period != null ||
                previous != null ||
                has('aku|saya')) =>
      CopilotMetric.spendingReview,
    _ when has('paling boros') => CopilotMetric.topCategory,
    _ when top && (spending || has('transaksi')) =>
      CopilotMetric.largestExpense,
    _
        when has('ringkasan|arus kas|cash flow|selisih') ||
            (spending && income) =>
      CopilotMetric.cashFlow,
    _ when spending => CopilotMetric.expense,
    _ when income => CopilotMetric.income,
    _
        when period != null &&
            previous != null &&
            _periodFollowUp.hasMatch(text) =>
      previous.metric,
    _ => null,
  };

  if (metric == null) return null;
  return (
    metric: metric,
    period: period ?? previous?.period ?? CopilotPeriod.thisMonth,
  );
}

class CopilotFinanceResult {
  const CopilotFinanceResult({
    required this.question,
    required this.period,
    required this.calculatedAt,
    required this.income,
    required this.expense,
    required this.sources,
    required this.reviewCount,
    this.category,
    this.categoryTotal = 0,
  });

  final CopilotQuestion question;
  final PaydayPeriod period;
  final DateTime calculatedAt;
  final int income;
  final int expense;
  final List<Transaction> sources;
  final int reviewCount;
  final TransactionCategory? category;
  final int categoryTotal;
}

CopilotFinanceResult compareCopilotWithPreviousMonth(
  CopilotFinanceResult base,
  List<Transaction> transactions,
  PaydaySettings settings,
) => calculateCopilotFinance(
  (metric: base.question.metric, period: CopilotPeriod.lastMonth),
  transactions,
  settings,
  base.calculatedAt,
);

CopilotFinanceResult calculateCopilotFinance(
  CopilotQuestion question,
  List<Transaction> transactions,
  PaydaySettings settings,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final month = DateTime(now.year, now.month);
  final period = switch (question.period) {
    CopilotPeriod.today => (month: month, start: today, end: tomorrow),
    CopilotPeriod.yesterday => (
      month: month,
      start: DateTime(today.year, today.month, today.day - 1),
      end: today,
    ),
    CopilotPeriod.thisWeek => (
      month: month,
      start: DateTime(today.year, today.month, today.day - today.weekday + 1),
      end: tomorrow,
    ),
    CopilotPeriod.thisMonth => (month: month, start: month, end: tomorrow),
    CopilotPeriod.lastMonth => (
      month: month,
      start: DateTime(now.year, now.month - 1),
      end: month,
    ),
    CopilotPeriod.payday => settings.currentPeriod(now),
  };
  final projection = projectCycleTransfers(
    transactions,
    settings,
    period: period,
  );
  final rows = projection.rows.where((row) => !row.time.isAfter(now)).toList()
    ..sort((a, b) => b.time.compareTo(a.time));
  final flows = {
    for (final row in rows) row.id: projection.settings.flowFor(row),
  };
  final expenses = rows
      .where((row) => flows[row.id] == CycleCashFlow.expense)
      .toList();
  final income = rows
      .where((row) => flows[row.id] == CycleCashFlow.income)
      .toList();
  int sum(Iterable<Transaction> input) =>
      input.fold(0, (total, row) => total + row.amount);
  final categories = <TransactionCategory, int>{};
  for (final row in expenses) {
    categories.update(
      row.category,
      (amount) => amount + row.amount,
      ifAbsent: () => row.amount,
    );
  }
  final ranked = categories.entries.toList()
    ..sort((a, b) {
      final amount = b.value.compareTo(a.value);
      return amount == 0 ? a.key.index.compareTo(b.key.index) : amount;
    });
  final highest = question.metric == CopilotMetric.spendingReview
      ? ranked
            .where(
              (entry) =>
                  entry.value > 0 &&
                  (entry.key == TransactionCategory.shopping ||
                      entry.key == TransactionCategory.entertainment),
            )
            .firstOrNull
      : ranked.firstOrNull;
  final largest = expenses.toList()
    ..sort((a, b) {
      final amount = b.amount.compareTo(a.amount);
      return amount == 0 ? b.time.compareTo(a.time) : amount;
    });
  final sources = switch (question.metric) {
    CopilotMetric.cashFlow => rows.where(
      (row) =>
          flows[row.id] == CycleCashFlow.income ||
          flows[row.id] == CycleCashFlow.expense,
    ),
    CopilotMetric.income => income,
    CopilotMetric.expense => expenses,
    CopilotMetric.topCategory || CopilotMetric.spendingReview => expenses.where(
      (row) => row.category == highest?.key,
    ),
    CopilotMetric.largestExpense => largest.take(1),
  };
  return CopilotFinanceResult(
    question: question,
    period: period,
    calculatedAt: now,
    income: sum(income),
    expense: sum(expenses),
    sources: sources.toList(growable: false),
    reviewCount: flows.values
        .where((flow) => flow == CycleCashFlow.review)
        .length,
    category: highest?.key,
    categoryTotal: highest?.value ?? 0,
  );
}
