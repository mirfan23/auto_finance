import 'dart:convert';
import 'dart:math' as math;

import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/dashboard/domain/copilot_finance.dart';
import 'package:auto_finance/features/dashboard/presentation/widgets/safe_to_spend_card.dart';
import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/local_ai/data/services/local_ai_service.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

typedef _Turn = ({
  String question,
  CopilotFinanceResult? result,
  String? message,
  bool safeToSpend,
  CopilotFinanceResult? comparisonBase,
});

class CopilotAiPage extends ConsumerStatefulWidget {
  const CopilotAiPage({super.key});

  @override
  ConsumerState<CopilotAiPage> createState() => _CopilotAiPageState();
}

class _CopilotAiPageState extends ConsumerState<CopilotAiPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  CopilotQuestion? _previous;
  bool _busy = false;
  late final _questionFocus = FocusNode()..addListener(_onQuestionFocus);
  double? _chatViewport;

  void _onQuestionFocus() {
    if (_questionFocus.hasFocus) _scrollToEnd(animated: false);
  }

  bool _onChatMetricsChanged(ScrollMetricsNotification notification) {
    if (notification.depth != 0) return false;
    final viewport = notification.metrics.viewportDimension;
    final resized = _chatViewport != null && _chatViewport != viewport;
    _chatViewport = viewport;
    if (resized && _questionFocus.hasFocus) {
      if (!_scroll.hasClients) return false;
      final position = _scroll.position;
      if (position.extentAfter > 0) {
        position.jumpTo(position.maxScrollExtent);
      }
    }
    return false;
  }

  @override
  void dispose() {
    _questionFocus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<CopilotQuestion?> _interpret(String input) async {
    final parsed = parseCopilotQuestion(input, _previous);
    if (parsed != null) return parsed;
    if (!isCopilotFinanceTopic(input, _previous) || hasUnsupportedCopilotScope(input) || !LocalAiService.isSupported) {
      return null;
    }
    try {
      final status = await LocalAiService.modelStatus();
      if (status['downloaded'] != true) return null;
      final previous = _previous;
      final response = await LocalAiService.interpretFinanceQuestion(
        question: input,
        metrics: CopilotMetric.values.map((value) => value.name).toList(),
        periods: CopilotPeriod.values.map((value) => value.name).toList(),
        previous: previous == null ? null : {'metric': previous.metric.name, 'period': previous.period.name},
      ).timeout(const Duration(seconds: 20));
      final decoded = jsonDecode(response.trim());
      if (decoded is! Map<String, dynamic> || decoded.length != 2) return null;
      final metric = CopilotMetric.values.where((m) => m.name == decoded['metric']).firstOrNull;
      final period = CopilotPeriod.values.where((p) => p.name == decoded['period']).firstOrNull;
      return metric == null || period == null ? null : (metric: metric, period: period);
    } on Exception {
      return null;
    }
  }

  Future<void> _ask(String value, {CopilotFinanceResult? comparisonBase}) async {
    final input = value.trim();
    if (_busy || input.isEmpty) return;
    FocusScope.of(context).unfocus();
    final safeToSpend = isSafeToSpendQuestion(input);
    setState(() {
      _busy = !safeToSpend;
      _turns.add((
        question: input,
        result: null,
        message: null,
        safeToSpend: safeToSpend,
        comparisonBase: comparisonBase,
      ));
      if (_turns.length > 12) _turns.removeAt(0);
    });
    _input.clear();
    _scrollToEnd();
    if (safeToSpend) return;
    CopilotFinanceResult? result;
    String? message;
    try {
      final question = comparisonBase == null
          ? await _interpret(input)
          : (metric: comparisonBase.question.metric, period: CopilotPeriod.lastMonth);
      if (!mounted) return;
      if (question == null) {
        message = isCopilotFinanceTopic(input, _previous)
            ? 'Pertanyaan ini belum bisa dijawab dari cakupan Copilot. Coba tanyakan '
                  'arus kas, pemasukan, pengeluaran, atau saran penghematan dari transaksi tercatat.'
            : 'Copilot hanya menjawab pertanyaan tentang catatan keuanganmu di Auto Finance.';
      } else {
        final transactions = await ref.read(transactionStreamProvider.future);
        if (!mounted) return;
        final settings = await ref.read(paydaySettingsProvider.future);
        if (!mounted) return;
        result = comparisonBase == null
            ? calculateCopilotFinance(question, transactions, settings, DateTime.now())
            : compareCopilotWithPreviousMonth(comparisonBase, transactions, settings);
        _previous = question;
      }
    } catch (_) {
      message = 'Data transaksi belum bisa dibaca. Coba kirim pertanyaan lagi.';
    }
    if (!mounted) return;
    setState(() {
      _turns[_turns.length - 1] = (
        question: input,
        result: result,
        message: message,
        safeToSpend: false,
        comparisonBase: comparisonBase,
      );
      _busy = false;
    });
    _scrollToEnd();
  }

  void _scrollToEnd({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final end = _scroll.position.maxScrollExtent;
      if (!animated) {
        _scroll.jumpTo(end);
        return;
      }
      _scroll.animateTo(end, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('AI'), actions: const [InboxButton()]),
      body: Column(
        children: [
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: _onChatMetricsChanged,
              child: ListView(
                controller: _scroll,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  // const HomeTransactionChat(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('Tanya keuangan', style: theme.textTheme.titleLarge),
                        if (_turns.isEmpty)
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final prompt in [
                                'Arus kas bulan ini',
                                'Pengeluaran siklus ini',
                                'Berapa yang bisa aku belanjakan sampai gajian?',
                                'Pengeluaran apa yang bisa dikurangi?',
                              ])
                                ActionChip(label: Text(prompt), onPressed: () => _ask(prompt)),
                            ],
                          ),
                        for (final (index, turn) in _turns.indexed) ...[
                          Align(
                            alignment: Alignment.centerRight,
                            child: Card(
                              color: theme.colorScheme.primaryContainer,
                              child: Padding(padding: const EdgeInsets.all(12), child: Text(turn.question)),
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (turn.safeToSpend)
                            const SafeToSpendCard(inConversation: true)
                          else if (turn.result case final result?)
                            _FinanceAnswer(
                              result: result,
                              comparisonBase: turn.comparisonBase,
                              onCompare: _busy
                                  ? null
                                  : () => _ask('Bandingkan dengan bulan lalu', comparisonBase: result),
                            )
                          else if (turn.message case final message?)
                            Padding(padding: const EdgeInsets.all(12), child: Text(message))
                          else
                            const _ReplyLoadingDots(),
                          if (index < _turns.length - 1) const SizedBox(height: 20),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _input,
                focusNode: _questionFocus,
                maxLength: 250,
                textInputAction: TextInputAction.send,
                onSubmitted: _ask,
                onTapOutside: (_) => FocusScope.of(context).unfocus(),
                decoration: InputDecoration(
                  hintText: 'Tanya pengeluaran, arus kas, estimasi belanja…',
                  counterText: '',
                  suffixIcon: ValueListenableBuilder(
                    valueListenable: _input,
                    builder: (_, value, _) => IconButton(
                      tooltip: 'Kirim pertanyaan',
                      icon: const Icon(Icons.arrow_upward_rounded),
                      onPressed: _busy || value.text.trim().isEmpty ? null : () => _ask(value.text),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyLoadingDots extends StatefulWidget {
  const _ReplyLoadingDots();

  @override
  State<_ReplyLoadingDots> createState() => _ReplyLoadingDotsState();
}

class _ReplyLoadingDotsState extends State<_ReplyLoadingDots> with SingleTickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _animation.value = 0;
    } else if (!_animation.isAnimating) {
      _animation.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Semantics(
      label: 'Sedang menyiapkan jawaban',
      liveRegion: true,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: AnimatedBuilder(
              animation: _animation,
              builder: (context, _) => Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 5,
                children: [
                  for (var dot = 0; dot < 3; dot++)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withValues(
                          alpha: MediaQuery.disableAnimationsOf(context)
                              ? 0.7
                              : 0.65 + 0.35 * math.cos(2 * math.pi * (_animation.value - dot / 5)),
                        ),
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 7),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _rupiah(int amount) => NumberFormat.currency(locale: 'id', symbol: 'Rp', decimalDigits: 0).format(amount);

class _FinanceAnswer extends StatelessWidget {
  const _FinanceAnswer({required this.result, this.comparisonBase, this.onCompare});

  final CopilotFinanceResult result;
  final CopilotFinanceResult? comparisonBase;
  final VoidCallback? onCompare;

  int _total(CopilotFinanceResult value) => switch (value.question.metric) {
    CopilotMetric.cashFlow => value.income - value.expense,
    CopilotMetric.income => value.income,
    _ => value.expense,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String rangeFor(CopilotFinanceResult value) {
      final fullDate = DateFormat('d MMM yyyy', 'id');
      final start = value.period.start;
      final end = value.period.end;
      final lastDay = DateTime(end.year, end.month, end.day - 1);
      if (DateUtils.isSameDay(start, lastDay)) return fullDate.format(start);
      if (start.year == lastDay.year && start.month == lastDay.month) {
        return '${start.day}–${fullDate.format(lastDay)}';
      }
      return '${fullDate.format(start)} – ${fullDate.format(lastDay)}';
    }

    final title = switch (result.question.metric) {
      CopilotMetric.cashFlow => 'Arus kas bersih',
      CopilotMetric.income => 'Pemasukan nyata',
      CopilotMetric.expense => 'Pengeluaran nyata',
      CopilotMetric.topCategory => 'Kategori pengeluaran terbesar',
      CopilotMetric.largestExpense => 'Pengeluaran terbesar',
      CopilotMetric.spendingReview => 'Yang bisa ditinjau untuk berhemat',
    };
    final isReview = result.question.metric == CopilotMetric.spendingReview;
    final answer = switch (result.question.metric) {
      CopilotMetric.cashFlow => _rupiah(result.income - result.expense),
      CopilotMetric.income => _rupiah(result.income),
      CopilotMetric.expense => _rupiah(result.expense),
      CopilotMetric.topCategory =>
        result.category == null
            ? 'Belum ada pengeluaran'
            : '${CategoryHelper.title(result.category!)} · ${_rupiah(result.categoryTotal)}',
      CopilotMetric.largestExpense =>
        result.sources.isEmpty ? 'Belum ada pengeluaran' : _rupiah(result.sources.first.amount),
      CopilotMetric.spendingReview =>
        result.category == null
            ? 'Belum ada kandidat penghematan yang cukup jelas.'
            : '${CategoryHelper.title(result.category!)} · ${_rupiah(result.categoryTotal)}',
    };

    final canCompare =
        result.question.period == CopilotPeriod.thisMonth &&
        const {CopilotMetric.cashFlow, CopilotMetric.income, CopilotMetric.expense}.contains(result.question.metric);
    final base = comparisonBase;
    final difference = base == null ? null : _total(base) - _total(result);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            if (base == null) ...[
              Text(rangeFor(result), style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Text(answer, style: theme.textTheme.titleLarge),
            ] else ...[
              const SizedBox(height: 8),
              Text('${rangeFor(base)} · bulan berjalan'),
              Text(_rupiah(_total(base)), style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text('${rangeFor(result)} · bulan penuh'),
              Text(_rupiah(_total(result)), style: theme.textTheme.titleMedium),
            ],
            if (result.question.metric == CopilotMetric.largestExpense && result.sources.isNotEmpty)
              Text(CategoryHelper.title(result.sources.first.category)),
            if (result.question.metric == CopilotMetric.largestExpense &&
                result.sources.firstOrNull?.category == TransactionCategory.transfer)
              const Text('Dihitung sebagai pengeluaran nyata di Siklus Gajian.'),
            if (isReview && result.category != null)
              Text(
                'Ini kategori terbesar di antara belanja lainnya dan hiburan '
                '(${result.sources.length} transaksi). Coba tinjau mana yang bisa '
                'ditunda atau dikurangi. Total pengeluaran periode ini ${_rupiah(result.expense)}.',
              ),
            if (result.question.metric == CopilotMetric.cashFlow)
              Text('Masuk ${_rupiah(result.income)} · Keluar ${_rupiah(result.expense)}'),
            if (result.sources.isEmpty && result.question.metric.index <= CopilotMetric.expense.index)
              const Text('Belum ada transaksi yang dihitung.'),
            if (result.reviewCount > 0) Text('${result.reviewCount} transaksi perlu ditinjau dan belum dihitung.'),
            if (base != null && difference != null) ...[
              const SizedBox(height: 8),
              Text('Selisih · ${_rupiah(difference.abs())}', style: theme.textTheme.titleLarge),
              Text(
                difference == 0
                    ? 'Total kedua periode sama.'
                    : 'Total bulan berjalan '
                          '${difference > 0 ? 'lebih tinggi' : 'lebih rendah'} dari bulan penuh sebelumnya.',
              ),
            ],
            if (canCompare)
              TextButton.icon(
                onPressed: onCompare,
                icon: const Icon(Icons.compare_arrows_rounded),
                label: const Text('Bandingkan dengan bulan lalu'),
              ),
            if (result.sources.isNotEmpty)
              TextButton.icon(
                onPressed: () => _showSources(context),
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text('Lihat transaksi (${result.sources.length})'),
              ),
          ],
        ),
      ),
    );
  }

  void _showSources(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: result.sources.length,
          itemBuilder: (_, index) {
            final row = result.sources[index];
            return ListTile(
              leading: Icon(CategoryHelper.icon(row.category)),
              title: Text(CategoryHelper.title(row.category)),
              subtitle: Text('${row.bank} · ${DateFormat('d MMM, HH:mm', 'id').format(row.time)}'),
              trailing: Text(_rupiah(row.amount)),
              onTap: () {
                Navigator.of(sheet).pop();
                context.push('/transaction/${Uri.encodeComponent(row.id)}');
              },
            );
          },
        ),
      ),
    );
  }
}
