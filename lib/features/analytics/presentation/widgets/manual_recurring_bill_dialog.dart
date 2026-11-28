import 'dart:math' as math;

import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:intl/intl.dart';

class ManualRecurringBillDialog extends ConsumerStatefulWidget {
  const ManualRecurringBillDialog({super.key, required this.transaction});

  final Transaction transaction;

  @override
  ConsumerState<ManualRecurringBillDialog> createState() =>
      _ManualRecurringBillDialogState();
}

class _ManualRecurringBillDialogState
    extends ConsumerState<ManualRecurringBillDialog> {
  final _form = GlobalKey<FormState>();
  late final _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _due = _initialDue();
  String _name = '';
  late int _amount = widget.transaction.amount;
  bool _monthly = true;
  bool _saving = false;
  String? _error;

  DateTime _initialDue() {
    final source = widget.transaction.time;
    DateTime dateInMonth(int year, int month) => DateTime(
      year,
      month,
      math.min(source.day, DateTime(year, month + 1, 0).day),
    );
    var due = dateInMonth(source.year, source.month + 1);
    if (due.isBefore(_today)) {
      due = dateInMonth(_today.year, _today.month);
      if (due.isBefore(_today))
        due = dateInMonth(_today.year, _today.month + 1);
    }
    return due;
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: _today,
      lastDate: DateTime(math.max(_today.year + 10, _due.year), 12, 31),
    );
    if (mounted && date != null) setState(() => _due = date);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    _form.currentState!.save();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await ref.read(recurringBillDaoProvider).create((
        name: _name,
        walletId: widget.transaction.fromWallet,
        monthly: _monthly,
        nextDate: _due,
        estimate: _amount,
      ));
      if (!mounted) return;
      if (created) {
        Navigator.of(context).pop(true);
      } else {
        setState(
          () => _error =
              'Nama dan jadwal ini sudah ada untuk dompet yang sama. Gunakan nama lain.',
        );
      }
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Jadwal belum tersimpan. Coba lagi.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Jadikan pembayaran berulang'),
    scrollable: true,
    content: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            enabled: !_saving,
            decoration: const InputDecoration(
              labelText: 'Nama pembayaran',
              hintText: 'Contoh: Sewa kos',
            ),
            textCapitalization: TextCapitalization.sentences,
            maxLength: 60,
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Masukkan nama pembayaran.'
                : null,
            onSaved: (value) => _name = value!.trim(),
          ),
          TextFormField(
            enabled: !_saving,
            initialValue: FormatterHelper.formatRupiah(
              widget.transaction.amount,
            ),
            decoration: const InputDecoration(labelText: 'Nominal perkiraan'),
            keyboardType: TextInputType.number,
            inputFormatters: [FormatterHelper.currencyInputFormatter],
            validator: (value) =>
                FormatterHelper.parseCurrency(value ?? '') <= 0
                ? 'Masukkan nominal lebih dari nol.'
                : null,
            onSaved: (value) =>
                _amount = FormatterHelper.parseCurrency(value ?? ''),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<bool>(
            initialValue: _monthly,
            decoration: const InputDecoration(labelText: 'Ulangi setiap'),
            items: const [
              DropdownMenuItem(value: true, child: Text('Bulan')),
              DropdownMenuItem(value: false, child: Text('Minggu')),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _monthly = value!),
          ),
          TextButton.icon(
            onPressed: _saving ? null : _pickDate,
            icon: const Icon(Icons.event_outlined),
            label: Text(
              'Jatuh tempo pertama · ${DateFormat('d MMM yyyy', 'id').format(_due)}',
            ),
          ),
          if (_error case final error?)
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Menyimpan…' : 'Simpan jadwal'),
      ),
    ],
  );
}
