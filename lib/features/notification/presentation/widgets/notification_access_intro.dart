import 'package:auto_finance/core/helpers/notification_access_helper.dart';
import 'package:auto_finance/core/services/notification_permission_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NotificationAccessIntro extends StatefulWidget {
  const NotificationAccessIntro({
    super.key,
    required this.child,
    this.openSettings = NotificationAccessHelper.openNotifAccess,
  });

  final Widget child;
  final Future<void> Function() openSettings;

  @override
  State<NotificationAccessIntro> createState() =>
      _NotificationAccessIntroState();
}

class _NotificationAccessIntroState extends State<NotificationAccessIntro> {
  static const _seenKey = 'notification_access_intro_seen_v1';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showIfNeeded());
  }

  Future<void> _showIfNeeded() async {
    try {
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || prefs.getBool(_seenKey) == true) return;

      // A null response or an unavailable platform channel leaves Home usable.
      final enabled = await NotificationPermissionService.readAccess();
      if (!mounted || enabled == null) return;
      if (enabled) {
        await prefs.setBool(_seenKey, true);
        return;
      }

      final allow = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final colors = theme.colorScheme;
          final bodyStyle = theme.textTheme.bodyLarge?.copyWith(
            color: colors.onSurface,
            fontSize: 16,
            height: 1.45,
          );

          return AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 24,
              vertical: 24,
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    Icons.notifications_active_outlined,
                    color: colors.onPrimaryContainer,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                const Text('Catat transaksi otomatis?'),
              ],
            ),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Auto Finance membaca notifikasi bank dan e-wallet '
                  'untuk mencatat transaksi di HP ini.',
                  style: bodyStyle,
                ),
                const SizedBox(height: 16),
                Text(
                  'Akses ini opsional',
                  style: bodyStyle?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Kamu tetap bisa mencatat sendiri dan memberi akses kapan saja dari Setelan.',
                  style: bodyStyle,
                ),
              ],
            ),
            actions: [
              SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                      child: const Text('Izinkan'),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                      child: const Text('Tidak sekarang'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
      await prefs.setBool(_seenKey, true);
      if (allow == true && mounted) {
        try {
          await widget.openSettings();
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pengaturan Android belum bisa dibuka. Coba lagi dari Setelan.',
                ),
              ),
            );
          }
        }
      }
    } catch (error) {
      debugPrint('Penjelasan akses notifikasi belum bisa ditampilkan: $error');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
