import 'package:auto_finance/app/theme.dart';
import 'package:auto_finance/core/helpers/bank_helper.dart';
import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class TransactionItem extends StatelessWidget {
  final Transaction trx;
  final bool showBank;
  final bool showTime;
  final bool showAmount;

  final String? walletId;
  final VoidCallback? onTap;

  const TransactionItem({
    super.key,
    required this.trx,
    this.showBank = true,
    this.showTime = true,
    this.showAmount = true,
    this.walletId,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTransfer = trx.type == TransactionType.transfer;
    final transferIn =
        isTransfer && walletId != null && trx.toWallet == walletId;
    final transferOut =
        isTransfer && walletId != null && trx.fromWallet == walletId;
    final (sign, amountColor) = switch (trx.type) {
      TransactionType.income => ('+', AppColors.income),
      TransactionType.expense => ('−', AppColors.expense),
      TransactionType.transfer when transferIn => ('+', AppColors.income),
      TransactionType.transfer when transferOut => ('−', AppColors.muted),
      TransactionType.transfer => ('', AppColors.transfer),
    };
    final automatic =
        trx.id.startsWith('notification_') ||
        trx.id.startsWith('transfer_notification_');
    final source = [
      if (showBank) BankHelper.title(trx.bank),
      if (walletId != null && transferIn) 'Masuk',
      if (walletId != null && transferOut && !transferIn) 'Keluar',
      if (showTime)
        DateFormat(
          walletId == null ? 'HH:mm' : 'd MMM, HH:mm',
          'id',
        ).format(trx.time),
    ].join(' · ');
    final iconColor = CategoryHelper.color(trx.category);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap ?? () => context.push('/transaction/${trx.id}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: iconColor.withValues(alpha: 0.12),
                child: Icon(
                  CategoryHelper.icon(trx.category),
                  color: iconColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      CategoryHelper.title(trx.category),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                    if (source.isNotEmpty || automatic)
                      Row(
                        children: [
                          if (automatic) ...[
                            Tooltip(
                              message: 'Tercatat otomatis',
                              child: Icon(
                                Icons.bolt_outlined,
                                size: 15,
                                color: theme.colorScheme.primary,
                              ),
                            ),
                            const SizedBox(width: 3),
                          ],
                          Expanded(
                            child: Text(
                              source,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              if (showAmount) ...[
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: Text(
                    '$sign${FormatterHelper.formatRupiah(trx.amount)}',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: amountColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
