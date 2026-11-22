import 'package:auto_finance/features/transaction/application/providers/transaction_search_provider.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/transaction_filter_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TransactionSearchBar extends ConsumerStatefulWidget {
  const TransactionSearchBar({super.key});

  @override
  ConsumerState<TransactionSearchBar> createState() =>
      _TransactionSearchBarState();
}

class _TransactionSearchBarState extends ConsumerState<TransactionSearchBar>
    with WidgetsBindingObserver {
  final _focus = FocusNode();
  late final TextEditingController _controller;
  bool _expanded = false;
  bool _keyboardVisible = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: ref.read(transactionSearchProvider),
    );
    _focus.addListener(_onFocusChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (_expanded && !_focus.hasFocus) {
      setState(() => _expanded = false);
    }
  }

  @override
  void didChangeMetrics() {
    final visible = View.of(context).viewInsets.bottom > 0;
    if (_keyboardVisible && !visible && _focus.hasFocus) {
      _focus.unfocus();
    }
    _keyboardVisible = visible;
  }

  void _setQuery(String value) {
    ref.read(transactionSearchProvider.notifier).state = value;
  }

  @override
  Widget build(BuildContext context) {
    final hasQuery = ref.watch(transactionSearchProvider).trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          const buttonWidth = kMinInteractiveDimension;
          const gap = 4.0;
          final fieldWidth = (constraints.maxWidth - buttonWidth - gap).clamp(
            buttonWidth,
            double.infinity,
          );
          final duration = MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220);
          return Row(
            children: [
              Expanded(
                child: _expanded
                    ? const Align(
                        alignment: Alignment.centerLeft,
                        child: TextFieldTapRegion(
                          child: TransactionFilterBar(compact: true),
                        ),
                      )
                    : const TransactionFilterBar(),
              ),
              const SizedBox(width: gap),
              AnimatedContainer(
                duration: duration,
                curve: Curves.easeInOutCubic,
                width: _expanded ? fieldWidth : buttonWidth,
                height: buttonWidth,
                child: ClipRect(
                  child: _expanded
                      ? OverflowBox(
                          alignment: Alignment.centerRight,
                          minWidth: fieldWidth,
                          maxWidth: fieldWidth,
                          child: TextField(
                            controller: _controller,
                            focusNode: _focus,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            onTapOutside: (_) => _focus.unfocus(),
                            onSubmitted: (_) => _focus.unfocus(),
                            decoration: InputDecoration(
                              hintText: 'Cari transaksi…',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: hasQuery
                                  ? IconButton(
                                      tooltip: 'Hapus pencarian',
                                      onPressed: () {
                                        _controller.clear();
                                        _setQuery('');
                                      },
                                      icon: const Icon(Icons.close),
                                    )
                                  : null,
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onChanged: _setQuery,
                          ),
                        )
                      : Align(
                          alignment: Alignment.centerRight,
                          child: IconButton(
                            tooltip: hasQuery
                                ? 'Cari transaksi, pencarian aktif'
                                : 'Cari transaksi',
                            onPressed: () => setState(() => _expanded = true),
                            icon: Badge(
                              isLabelVisible: hasQuery,
                              child: const Icon(Icons.search),
                            ),
                          ),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
