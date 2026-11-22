import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/transaction/presentation/pages/manual_transaction_page.dart';
import 'package:flutter/material.dart';

class CopilotAiPage extends StatelessWidget {
  const CopilotAiPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AI'), actions: const [InboxButton()]),
    body: ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: const [HomeTransactionChat()],
    ),
  );
}
