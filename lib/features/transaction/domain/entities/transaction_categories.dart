import 'transaction_type.dart';

enum TransactionCategory {
  food,
  laundry,
  electricity,
  shopping,
  transport,
  bills,
  housing,
  entertainment,
  health,
  education,
  salary,
  investment,
  topup,
  transfer,
  cashback,
  gift,
  other,
}

List<TransactionCategory> transactionCategoriesFor(TransactionType type) =>
    switch (type) {
      TransactionType.expense => const [
        TransactionCategory.food,
        TransactionCategory.laundry,
        TransactionCategory.electricity,
        TransactionCategory.shopping,
        TransactionCategory.transport,
        TransactionCategory.bills,
        TransactionCategory.housing,
        TransactionCategory.entertainment,
        TransactionCategory.health,
        TransactionCategory.education,
        TransactionCategory.topup,
        TransactionCategory.other,
      ],
      TransactionType.income => const [
        TransactionCategory.salary,
        TransactionCategory.investment,
        TransactionCategory.cashback,
        TransactionCategory.gift,
        TransactionCategory.other,
      ],
      TransactionType.transfer => const [],
    };
