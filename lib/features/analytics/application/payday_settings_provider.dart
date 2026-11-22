import 'dart:convert';

import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final paydaySettingsProvider =
    AsyncNotifierProvider<PaydaySettingsController, PaydaySettings>(
      PaydaySettingsController.new,
    );

class PaydaySettingsController extends AsyncNotifier<PaydaySettings> {
  static const _key = 'payday_cycle_settings_v1';

  @override
  Future<PaydaySettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return const PaydaySettings();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final overrides = json['starts'] as Map<String, dynamic>? ?? {};
    final flows = json['flows'] as Map<String, dynamic>? ?? {};
    return PaydaySettings(
      payday: (json['payday'] as int? ?? 25).clamp(1, 31),
      limit: json['limit'] as int? ?? 0,
      transferPairs: Map<String, String>.from(
        json['transferPairs'] as Map? ?? {},
      ),
      dismissedTransferCandidates: (json['dismissedTransfers'] as List? ?? [])
          .whereType<String>()
          .toSet(),
      startOverrides: {
        for (final entry in overrides.entries)
          if (DateTime.tryParse(entry.value.toString()) case final date?)
            entry.key: date,
      },
      cashFlowOverrides: {
        for (final entry in flows.entries)
          if (CycleCashFlow.values
                  .where((flow) => flow.name == entry.value)
                  .firstOrNull
              case final flow?)
            entry.key: flow,
      },
    );
  }

  Future<void> save(PaydaySettings Function(PaydaySettings) change) async {
    if (state.isLoading) throw StateError('Pengaturan masih disimpan.');
    final current = state.requireValue;
    final next = change(current);
    state = const AsyncLoading<PaydaySettings>().copyWithPrevious(
      AsyncData(current),
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setString(
        _key,
        jsonEncode({
          'payday': next.payday,
          'limit': next.limit,
          'transferPairs': next.transferPairs,
          'dismissedTransfers': next.dismissedTransferCandidates.toList(),
          'starts': next.startOverrides.map(
            (key, value) => MapEntry(key, value.toIso8601String()),
          ),
          'flows': next.cashFlowOverrides.map(
            (key, value) => MapEntry(key, value.name),
          ),
        }),
      );
      if (!saved) throw StateError('Pengaturan belum tersimpan.');
      state = AsyncData(next);
    } catch (_) {
      state = AsyncData(current);
      rethrow;
    }
  }
}
