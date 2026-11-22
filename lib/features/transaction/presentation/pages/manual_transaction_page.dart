import 'package:auto_finance/core/services/notification_db_service.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/transaction/domain/usecases/parser/parser_dispatcher.dart';
import 'dart:convert';
import 'package:auto_finance/features/transaction/data/dao/merchant_category_rule_dao.dart';

import 'package:auto_finance/app/theme.dart';
import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:auto_finance/core/helpers/merchant_name_helper.dart';
import 'package:auto_finance/features/local_ai/data/services/local_ai_service.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/manual_draft_input.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

typedef _ChatDraft = ({
  TransactionType type,
  TransactionCategory category,
  int amount,
  String description,
  String? walletId,
  DateTime time,
  String input,
});

class ManualTransactionPage extends ConsumerStatefulWidget {
  const ManualTransactionPage({
    super.key,
    this.notification,
    this.showChat = true,
  }) : _draft = null;

  const ManualTransactionPage._fromDraft(this._draft)
    : notification = null,
      showChat = false;

  final ReceivedNotification? notification;
  final bool showChat;
  final _ChatDraft? _draft;

  @override
  ConsumerState<ManualTransactionPage> createState() =>
      _ManualTransactionPageState();
}

class _ManualTransactionPageState extends ConsumerState<ManualTransactionPage> {
  final _formKey = GlobalKey<FormState>();
  final _chatController = TextEditingController();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  TransactionType _type = TransactionType.expense;
  TransactionCategory _category = TransactionCategory.other;
  String? _walletId;
  DateTime _time = DateTime.now();
  bool _saving = false;
  bool _parsingChat = false;
  bool _chatDraftReady = false;

  List<TransactionCategory> get _categories => transactionCategoriesFor(_type);

  String _originalText(ReceivedNotification notification) =>
      notification.text.trim().isEmpty ? notification.title : notification.text;

  @override
  void initState() {
    super.initState();
    if (widget._draft case final draft?) {
      _applyDraft(draft);
      return;
    }
    final notification = widget.notification;
    if (notification == null) return;
    final original = _originalText(notification);
    final parsed = ParserDispatcher().parse({
      'title': notification.title,
      'text': notification.text,
      'packageName': notification.packageName,
      'timestamp': notification.timestamp,
    });
    _time = notification.time;
    _descriptionController.text = original;
    if (parsed == null || parsed.type == TransactionType.transfer) return;
    _type = parsed.type;
    if (_categories.contains(parsed.category)) _category = parsed.category;
    _amountController.text = NumberFormat.decimalPattern(
      'id',
    ).format(parsed.amount);
  }

  @override
  void dispose() {
    _chatController.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  void _applyDraft(_ChatDraft draft) {
    _type = draft.type;
    _category = draft.category;
    _amountController.text = NumberFormat.decimalPattern(
      'id',
    ).format(draft.amount);
    _descriptionController.text = draft.description;
    _walletId = draft.walletId;
    _time = draft.time;
    _chatDraftReady = true;
    _chatController.text = draft.input;
  }

  Future<void> _createChatDraft(List<Wallet> wallets) async {
    if (_parsingChat || _chatController.text.trim().isEmpty) return;
    setState(() => _parsingChat = true);
    try {
      final draft = await _requestChatDraft(
        context,
        ref,
        _chatController.text.trim(),
        wallets,
      );
      if (!mounted || draft == null) return;
      setState(() => _applyDraft(draft));
    } finally {
      if (mounted) setState(() => _parsingChat = false);
    }
  }

  void _setType(TransactionType type) {
    setState(() {
      _type = type;
      if (!_categories.contains(_category)) {
        _category = TransactionCategory.other;
      }
    });
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _time,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    setState(() {
      _time = DateTime(
        date.year,
        date.month,
        date.day,
        _time.hour,
        _time.minute,
      );
    });
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_time),
    );
    if (time == null || !mounted) return;
    setState(() {
      _time = DateTime(
        _time.year,
        _time.month,
        _time.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<bool?> _confirmPossibleDuplicate({
    required Transaction transaction,
    required Wallet? wallet,
    required String description,
  }) async {
    final normalizedDescription = MerchantNameHelper.normalize(description);
    if (normalizedDescription.isEmpty) return false;

    final existing = await ref.read(transactionDaoProvider).getAll();
    final possible = existing.where((row) {
      if (row.amount != transaction.amount ||
          row.type != transaction.type.name ||
          row.time.year != transaction.time.year ||
          row.time.month != transaction.time.month ||
          row.time.day != transaction.time.day) {
        return false;
      }
      final sameWallet = transaction.type == TransactionType.expense
          ? row.fromWallet == wallet?.id
          : row.toWallet == wallet?.id;
      if (!sameWallet ||
          row.time.difference(transaction.time).inSeconds.abs() > 300) {
        return false;
      }
      final storedText = MerchantNameHelper.normalize(row.rawText);
      final storedMerchant = MerchantNameHelper.suggest(row.rawText);
      return storedText.contains(normalizedDescription) ||
          (storedMerchant != null &&
              MerchantNameHelper.normalize(storedMerchant) ==
                  normalizedDescription);
    }).toList();
    if (possible.isEmpty) return false;
    if (!mounted) return null;

    final match = possible.first;
    final location = wallet == null ? 'tanpa dompet' : 'di ${wallet.name}';
    final sign = transaction.type == TransactionType.expense ? '−' : '+';
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Mungkin transaksi duplikat'),
        content: Text(
          'Ada transaksi ${FormatterHelper.formatRupiah(match.amount)} '
          '$location pada waktu yang berdekatan. Tetap simpan '
          '$sign${FormatterHelper.formatRupiah(transaction.amount)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Periksa dulu'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Tetap simpan'),
          ),
        ],
      ),
    );
  }

  Future<void> _save(List<Wallet> wallets) async {
    if (_saving || _formKey.currentState?.validate() != true) return;
    final matchingWallets = wallets
        .where((item) => item.id == _walletId)
        .toList();
    final wallet = matchingWallets.isEmpty ? null : matchingWallets.first;
    if (wallet == null && (widget.notification != null || _walletId != null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih dompet terlebih dahulu.')),
      );
      return;
    }

    final amount = int.tryParse(
      _amountController.text.replaceAll('.', '').trim(),
    );
    if (amount == null || amount <= 0) return;
    final description = _descriptionController.text.trim();
    final notification = widget.notification;
    final transaction = Transaction(
      id: notification == null
          ? const Uuid().v4()
          : 'notification_${notification.id}',
      bank: wallet?.bank ?? 'Tanpa dompet',
      fromWallet: _type == TransactionType.expense ? wallet?.id : null,
      toWallet: _type == TransactionType.income ? wallet?.id : null,
      amount: amount,
      type: _type,
      category: _category,
      rawText: notification != null
          ? [
              if (description != _originalText(notification)) description,
              _originalText(notification),
              reviewedNotificationMarker,
            ].join('\n')
          : _chatDraftReady
          ? '$description (input manual AI: ${_chatController.text.trim()})'
          : '$description (input manual)',
      time: _time,
    );

    setState(() => _saving = true);
    try {
      final allowExactDuplicate = await _confirmPossibleDuplicate(
        transaction: transaction,
        wallet: wallet,
        description: description,
      );
      if (allowExactDuplicate == null || !mounted) return;

      if (notification == null) {
        await ref
            .read(saveTransactionProvider)
            .saveSingle(transaction, allowExactDuplicate: allowExactDuplicate);
      } else {
        final dao = ref.read(transactionDaoProvider);
        await ref.read(transactionActionProvider).withNotificationLock(
          notification.id,
          () async {
            await dao.saveReviewedNotification(
              transaction,
              originalText: _originalText(notification),
            );
            try {
              await NotificationDbService.markProcessed(notification.id);
            } on PlatformException {
              // The saved review also handles retries from Android.
            }
          },
        );
        if (mounted) ref.invalidate(notificationSummaryProvider);
      }
      if (!mounted) return;
      if (widget._draft != null) {
        Navigator.of(context).pop(true);
      } else if (notification == null) {
        context.pop();
      } else {
        context.pop(true);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transaksi berhasil disimpan.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Transaksi belum bisa disimpan: $error')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildChatDraftCard(List<Wallet> wallets) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_rounded),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Catat dengan chat',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Tulis transaksi dengan kalimat biasa. AI lokal akan membuat draf untuk kamu periksa.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _chatController,
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Contoh: Tadi makan bakso Rp5.000 pakai Cash',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              onChanged: (_) {
                if (_chatDraftReady) setState(() => _chatDraftReady = false);
              },
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _parsingChat || _saving
                    ? null
                    : () => _createChatDraft(wallets),
                icon: _parsingChat
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  _parsingChat ? 'Membaca kalimat…' : 'Buat draf dengan AI',
                ),
              ),
            ),
            if (_chatDraftReady) ...[
              const SizedBox(height: 8),
              const Text(
                'Draf siap ditinjau. Periksa nominal, kategori, dompet, dan waktu sebelum menyimpan.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final walletsAsync = ref.watch(walletStreamProvider);
    final body = walletsAsync.when(
      loading: () =>
          const Center(heightFactor: 2, child: CircularProgressIndicator()),
      error: (error, _) => Center(
        heightFactor: 2,
        child: Text('Dompet belum bisa dimuat: $error'),
      ),
      data: (wallets) {
        final availableWallets = wallets
            .where((wallet) => wallet.active)
            .toList();
        return Form(
          key: _formKey,
          child: ListView(
            shrinkWrap: widget._draft != null,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              if (widget.notification case final notification?)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SelectableText(_originalText(notification)),
                  ),
                )
              else if (widget.showChat)
                _buildChatDraftCard(availableWallets),
              const SizedBox(height: 18),
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: TransactionType.expense,
                    label: Text('Pengeluaran'),
                    icon: Icon(Icons.north_east_rounded),
                  ),
                  ButtonSegment(
                    value: TransactionType.income,
                    label: Text('Pemasukan'),
                    icon: Icon(Icons.south_west_rounded),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (selection) => _setType(selection.first),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _amountController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  const _ThousandsSeparatorFormatter(),
                ],
                decoration: const InputDecoration(
                  labelText: 'Nominal',
                  prefixText: 'Rp ',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final amount = int.tryParse(
                    (value ?? '').replaceAll('.', ''),
                  );
                  return amount == null || amount <= 0
                      ? 'Masukkan nominal yang valid.'
                      : null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nama transaksi',
                  hintText: 'Contoh: ShopeeFood, Laundry, Gaji',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Masukkan nama transaksi.'
                    : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<TransactionCategory>(
                key: ValueKey((_type, _category)),
                initialValue: _categories.contains(_category)
                    ? _category
                    : _categories.first,
                decoration: InputDecoration(
                  labelText: 'Kategori',
                  helperText:
                      _chatDraftReady && _category == TransactionCategory.other
                      ? 'Perlu ditinjau'
                      : null,
                  border: OutlineInputBorder(),
                ),
                items: _categories
                    .map(
                      (category) => DropdownMenuItem(
                        value: category,
                        child: Text(CategoryHelper.title(category)),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _category = value);
                },
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: ValueKey(_walletId),
                isExpanded: true,
                initialValue:
                    availableWallets.any((wallet) => wallet.id == _walletId)
                    ? _walletId
                    : widget.notification == null
                    ? ''
                    : null,
                decoration: InputDecoration(
                  labelText: widget.notification == null
                      ? 'Dompet (opsional)'
                      : 'Dompet',
                  border: const OutlineInputBorder(),
                ),
                items: [
                  if (widget.notification == null)
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Tanpa dompet'),
                    ),
                  for (final wallet in availableWallets)
                    DropdownMenuItem(
                      value: wallet.id,
                      child: Text('${wallet.name} • ${wallet.bank}'),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _walletId = value == '' ? null : value),
                validator: (value) =>
                    widget.notification != null && value == null
                    ? 'Pilih dompet terlebih dahulu.'
                    : null,
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_today_rounded),
                      label: Text(DateFormat('d MMM yyyy', 'id').format(_time)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: _pickTime,
                    icon: const Icon(Icons.access_time_rounded),
                    label: Text(DateFormat('HH:mm').format(_time)),
                  ),
                ],
              ),
              if (widget.notification != null && availableWallets.isEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Buat dompet terlebih dahulu sebelum mencatat transaksi.',
                  style: TextStyle(color: AppColors.expense),
                ),
              ],
              const SizedBox(height: 20),
              Text(
                _walletId == null && widget.notification == null
                    ? 'Transaksi tetap masuk laporan. Saldo dompet tidak berubah.'
                    : 'Saldo dompet akan diperbarui saat transaksi disimpan.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        );
      },
    );
    final saveButton = SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: SizedBox(
        height: 52,
        child: FilledButton.icon(
          onPressed: _saving || _parsingChat
              ? null
              : () => _save(
                  walletsAsync.valueOrNull
                          ?.where((wallet) => wallet.active)
                          .toList() ??
                      const [],
                ),
          icon: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.check_rounded),
          label: Text(_saving ? 'Menyimpan…' : 'Simpan transaksi'),
        ),
      ),
    );

    if (widget._draft != null) {
      return AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Tinjau draf',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              trailing: IconButton(
                tooltip: 'Tutup draf',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            Flexible(child: body),
            saveButton,
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.notification == null
              ? 'Tambah transaksi'
              : 'Draf dari notifikasi',
        ),
      ),
      body: body,
      bottomNavigationBar: saveButton,
    );
  }
}

class _ThousandsSeparatorFormatter extends TextInputFormatter {
  const _ThousandsSeparatorFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final formatted = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

Future<_ChatDraft> _parseChatDraft(
  String input,
  List<Wallet> wallets,
  MerchantCategoryRuleDao rules, {
  required bool useAi,
}) async {
  final explicit = ManualDraftInput.read(input);
  final amount = explicit.amount;
  if (explicit.excluded) {
    throw const FormatException(
      'Tulis transaksi yang sudah terjadi. Transfer antar dompet belum didukung lewat chat.',
    );
  }
  if (amount == null) {
    throw const FormatException(
      'Tulis satu nominal transaksi yang jelas, misalnya Rp50.000 atau 50rb.',
    );
  }

  if (explicit.invalidTime) {
    throw const FormatException('Tanggal atau jam di luar rentang yang valid.');
  }

  Map<dynamic, dynamic> result = const {};
  if (useAi) {
    final output = await LocalAiService.parseManualTransaction(
      input: input,
      now: DateTime.now(),
    );
    final start = output.indexOf('{');
    final end = output.lastIndexOf('}');
    if (start >= 0 && end > start) {
      final decoded = jsonDecode(output.substring(start, end + 1));
      if (decoded is Map && decoded['is_transaction'] == true) result = decoded;
    }
  }

  final aiType = switch (result['type']) {
    'income' => TransactionType.income,
    'expense' => TransactionType.expense,
    _ => null,
  };
  final type = explicit.type ?? aiType;
  if (type == null) {
    throw const FormatException(
      'Jenis transaksi belum jelas. Tambahkan keterangan pemasukan atau pengeluaran.',
    );
  }
  final parsedCategory = TransactionCategory.values
      .where((category) => category.name == result['category'])
      .firstOrNull;
  final learnedCategory = type == TransactionType.expense
      ? await rules.categoryForText(input)
      : null;
  final inputCategory = explicit.category;
  final availableCategories = transactionCategoriesFor(type);
  final walletPrefix = type == TransactionType.income
      ? r'(?:ke|masuk ke|pake|pakai|via|dari|lewat|dengan|dompet)'
      : r'(?:pake|pakai|via|dari|lewat|dengan|dompet)';
  final namedWallets = <(Wallet, RegExpMatch)>[];
  for (final wallet in wallets) {
    final labels =
        [
            wallet.name.trim(),
            wallet.bank.trim(),
          ].where((label) => label.isNotEmpty).toSet().toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    if (labels.isEmpty) continue;
    final pattern = RegExp(
      r'\b' +
          walletPrefix +
          r'\s+(?:dompet\s+)?(' +
          labels.map(RegExp.escape).join('|') +
          r')(?![\w])',
      caseSensitive: false,
    );
    for (final match in pattern.allMatches(input)) {
      namedWallets.add((wallet, match));
    }
  }
  final specificMatches = namedWallets
      .where(
        (entry) => !namedWallets.any(
          (other) =>
              other.$2.start == entry.$2.start && other.$2.end > entry.$2.end,
        ),
      )
      .toList();
  final matchedIds = specificMatches.map((entry) => entry.$1.id).toSet();
  final walletMention = matchedIds.length == 1 ? specificMatches.last : null;
  final ambiguous =
      walletMention != null &&
      RegExp(
        r'^\s*(?:atau\b|/|\bvs\b)',
        caseSensitive: false,
      ).hasMatch(input.substring(walletMention.$2.end));
  final matchedWallet = ambiguous ? null : walletMention?.$1;
  final descriptionInput = matchedWallet == null
      ? input
      : input.replaceRange(
          walletMention!.$2.start,
          walletMention.$2.end,
          ' ' * (walletMention.$2.end - walletMention.$2.start),
        );
  final description = ManualDraftInput.description(
    descriptionInput,
    result['description']?.toString() ?? '',
    explicit.amountText!,
    amountStart: explicit.amountStart,
  );
  final parsedTime =
      explicit.time ??
      (explicit.hasExplicitTime
          ? DateTime.tryParse(result['date_time']?.toString() ?? '')
          : null);
  if (explicit.hasExplicitTime && parsedTime == null) {
    throw const FormatException(
      'Tanggal atau jam belum terbaca. Coba tulis tanggal seperti 22/11/2026 atau jam seperti 08:00.',
    );
  }
  final category =
      [
        learnedCategory,
        inputCategory,
        if (type == aiType || aiType == null) parsedCategory,
      ].whereType<TransactionCategory>().firstWhere(
        (category) =>
            category != TransactionCategory.other &&
            availableCategories.contains(category),
        orElse: () => TransactionCategory.other,
      );
  return (
    type: type,
    category: learnedCategory == TransactionCategory.other
        ? TransactionCategory.other
        : category,
    amount: amount,
    description: description.isNotEmpty ? description : input,
    walletId: matchedWallet?.id,
    time: parsedTime?.toLocal() ?? DateTime.now(),
    input: input,
  );
}

Future<_ChatDraft?> _requestChatDraft(
  BuildContext context,
  WidgetRef ref,
  String input,
  List<Wallet> wallets,
) async {
  final rules = ref.read(merchantCategoryRuleDaoProvider);
  try {
    final explicit = ManualDraftInput.read(input);
    if (explicit.amount == null ||
        explicit.excluded ||
        explicit.invalidTime ||
        (explicit.type != null &&
            (!explicit.hasExplicitTime || explicit.time != null))) {
      return await _parseChatDraft(input, wallets, rules, useAi: false);
    }
    if (!LocalAiService.isSupported) {
      return await _parseChatDraft(input, wallets, rules, useAi: false);
    }
    final status = await LocalAiService.modelStatus();
    if (status['downloaded'] != true && explicit.type != null) {
      return await _parseChatDraft(input, wallets, rules, useAi: false);
    }
    if (status['downloaded'] != true) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Unduh model AI lokal terlebih dahulu.'),
            action: SnackBarAction(
              label: 'Buka pengaturan',
              onPressed: () => context.push('/settings/local-ai'),
            ),
          ),
        );
      }
      return null;
    }
    return await _parseChatDraft(input, wallets, rules, useAi: true);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is FormatException && error.source == null
                ? error.message
                : 'Draf belum bisa dibuat. Coba lagi.',
          ),
        ),
      );
    }
    return null;
  }
}

class HomeTransactionChat extends ConsumerStatefulWidget {
  const HomeTransactionChat({super.key});

  @override
  ConsumerState<HomeTransactionChat> createState() =>
      _HomeTransactionChatState();
}

class _HomeTransactionChatState extends ConsumerState<HomeTransactionChat> {
  final _controller = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final input = _controller.text.trim();
    if (_busy || input.isEmpty) return;
    final wallets = ref.read(walletStreamProvider).valueOrNull;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final draft = await _requestChatDraft(
        context,
        ref,
        input,
        wallets?.where((wallet) => wallet.active).toList() ?? const [],
      );
      if (!mounted ||
          draft == null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final saved = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => ManualTransactionPage._fromDraft(draft),
      );
      if (saved == true && mounted) _controller.clear();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
    child: TextField(
      controller: _controller,
      readOnly: _busy,
      textInputAction: TextInputAction.send,
      textCapitalization: TextCapitalization.sentences,
      onSubmitted: (_) => _submit(),
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      decoration: InputDecoration(
        hintText: 'Catat transaksi dengan AI',
        prefixIcon: const Icon(Icons.auto_awesome_outlined),
        suffixIcon: _busy
            ? const Padding(
                padding: EdgeInsets.all(14),
                child: SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : IconButton(
                onPressed: _submit,
                tooltip: 'Buat draf dengan AI',
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
      ),
    ),
  );
}
