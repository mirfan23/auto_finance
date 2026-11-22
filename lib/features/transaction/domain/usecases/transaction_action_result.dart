enum TransactionActionResult {
  processed,
  duplicate,
  waitingPair,
  waitingWallet,
  waitingReview,
  notTransaction,
  failed,
}
