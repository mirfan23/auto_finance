import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:auto_finance/core/helpers/merchant_name_helper.dart';
import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final _merchantRulesProvider =
    StreamProvider.autoDispose<List<MerchantCategoryRulesTableData>>(
      (ref) => ref.watch(merchantCategoryRuleDaoProvider).watchRules(),
    );

class MerchantRulesPage extends ConsumerWidget {
  const MerchantRulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aturan kategori merchant')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add),
        label: const Text('Tambah aturan'),
      ),
      body: ref
          .watch(_merchantRulesProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) =>
                const Center(child: Text('Aturan belum bisa dimuat.')),
            data: (rules) => rules.isEmpty
                ? const Center(
                    child: Text('Belum ada aturan kategori merchant.'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
                    itemCount: rules.length,
                    itemBuilder: (context, index) {
                      final rule = rules[index];
                      final category = TransactionCategory.values
                          .where((value) => value.name == rule.category)
                          .firstOrNull;
                      return Card(
                        child: ListTile(
                          title: Text(rule.merchantName),
                          subtitle: Text(
                            CategoryHelper.title(
                              category ?? TransactionCategory.other,
                            ),
                          ),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _edit(context, rule),
                        ),
                      );
                    },
                  ),
          ),
    );
  }

  Future<void> _edit(
    BuildContext context, [
    MerchantCategoryRulesTableData? rule,
  ]) => showDialog<void>(
    context: context,
    builder: (_) => _MerchantRuleDialog(rule: rule),
  );
}

class _MerchantRuleDialog extends ConsumerStatefulWidget {
  const _MerchantRuleDialog({this.rule});
  final MerchantCategoryRulesTableData? rule;

  @override
  ConsumerState<_MerchantRuleDialog> createState() =>
      _MerchantRuleDialogState();
}

class _MerchantRuleDialogState extends ConsumerState<_MerchantRuleDialog> {
  late final TextEditingController _merchant;
  late TransactionCategory _category;
  bool _saving = false;
  String? _error;

  static const _incomeCategories = {
    TransactionCategory.salary,
    TransactionCategory.investment,
    TransactionCategory.cashback,
    TransactionCategory.gift,
  };

  @override
  void initState() {
    super.initState();
    _merchant = TextEditingController(text: widget.rule?.merchantName);
    _category =
        TransactionCategory.values
            .where((value) => value.name == widget.rule?.category)
            .firstOrNull ??
        TransactionCategory.other;
  }

  @override
  void dispose() {
    _merchant.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (MerchantNameHelper.normalize(_merchant.text).isEmpty) {
      setState(() => _error = 'Masukkan nama merchant.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(merchantCategoryRuleDaoProvider)
          .saveAndApplyRule(merchantName: _merchant.text, category: _category);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'Aturan belum bisa disimpan.';
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.rule == null ? 'Tambah aturan' : 'Edit kategori'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _merchant,
            enabled: widget.rule == null && !_saving,
            decoration: InputDecoration(
              labelText: 'Merchant',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<TransactionCategory>(
            initialValue: _category,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Kategori pengeluaran',
            ),
            items: [
              for (final category in TransactionCategory.values)
                if (category == _category ||
                    (category != TransactionCategory.transfer &&
                        !_incomeCategories.contains(category)))
                  DropdownMenuItem(
                    value: category,
                    child: Text(CategoryHelper.title(category)),
                  ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) setState(() => _category = value);
                  },
          ),
          const SizedBox(height: 12),
          const Text(
            'Kategori berlaku untuk pengeluaran lama dan baru yang cocok.',
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: const Text('Simpan aturan'),
      ),
    ],
  );
}
