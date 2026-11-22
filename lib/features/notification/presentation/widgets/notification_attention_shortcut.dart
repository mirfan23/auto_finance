import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class NotificationAttentionShortcut extends StatelessWidget {
  const NotificationAttentionShortcut({
    super.key,
    required this.accessDisabled,
    required this.pending,
  });

  final bool accessDisabled;
  final int pending;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = accessDisabled
        ? 'Akses notifikasi nonaktif'
        : '$pending notifikasi menunggu pemrosesan';

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Material(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/notifications/action-required'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(
                  accessDisabled
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_outlined,
                  size: 20,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      Text(
                        accessDisabled && pending > 0
                            ? '$pending notifikasi menunggu'
                            : 'Tinjau notifikasi',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
