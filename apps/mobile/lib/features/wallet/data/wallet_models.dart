double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toLocal();
String? _text(Object? v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

enum WalletRequestType { deposit, withdrawal }

enum WalletRequestStatus { pending, approved, declined, cancelled }

/// A deposit or withdrawal request, as the user sees it.
class WalletRequest {
  WalletRequest({
    required this.id,
    required this.type,
    required this.status,
    required this.requestedAmount,
    required this.amount,
    required this.hasReceipt,
    required this.createdAt,
    this.reviewedAt,
    this.paymentNumber,
    this.payoutAccount,
    this.payoutName,
    this.userNote,
    this.adminNote,
  });

  final String id;
  final WalletRequestType type;
  final WalletRequestStatus status;

  /// What the user wrote.
  final double requestedAmount;

  /// What the admin settled on (credited or paid).
  final double amount;
  final bool hasReceipt;
  final DateTime createdAt;
  final DateTime? reviewedAt;

  /// Deposit: the payment number from the FIB transfer.
  final String? paymentNumber;
  final String? payoutAccount;
  final String? payoutName;
  final String? userNote;
  final String? adminNote;

  bool get isDeposit => type == WalletRequestType.deposit;
  bool get isPending => status == WalletRequestStatus.pending;
  bool get amountChanged => (amount - requestedAmount).abs() >= 0.005;

  factory WalletRequest.fromJson(Map<String, dynamic> j) => WalletRequest(
        id: '${j['id']}',
        type: j['type'] == 'WITHDRAWAL' ? WalletRequestType.withdrawal : WalletRequestType.deposit,
        status: switch (j['status']) {
          'APPROVED' => WalletRequestStatus.approved,
          'DECLINED' => WalletRequestStatus.declined,
          'CANCELLED' => WalletRequestStatus.cancelled,
          _ => WalletRequestStatus.pending,
        },
        requestedAmount: _num(j['requestedAmount']),
        amount: _num(j['amount']),
        hasReceipt: j['hasReceipt'] == true,
        createdAt: _date(j['createdAt']) ?? DateTime.now(),
        reviewedAt: _date(j['reviewedAt']),
        paymentNumber: _text(j['paymentNumber']),
        payoutAccount: _text(j['payoutAccount']),
        payoutName: _text(j['payoutName']),
        userNote: _text(j['userNote']),
        adminNote: _text(j['adminNote']),
      );
}

/// Where to send a deposit, and whether deposits and withdrawals are open.
class FibInfo {
  FibInfo({
    required this.account,
    required this.name,
    required this.note,
    required this.depositsOpen,
    required this.withdrawalsOpen,
  });

  final String account;
  final String name;
  final String note;
  final bool depositsOpen;
  final bool withdrawalsOpen;

  factory FibInfo.fromJson(Map<String, dynamic>? j) => FibInfo(
        account: '${j?['account'] ?? ''}'.trim(),
        name: '${j?['name'] ?? ''}'.trim(),
        note: '${j?['note'] ?? ''}'.trim(),
        depositsOpen: j?['depositsOpen'] == true,
        withdrawalsOpen: j?['withdrawalsOpen'] == true,
      );
}

class WalletOverview {
  WalletOverview({
    required this.balance,
    required this.effectiveBalance,
    required this.withdrawable,
    required this.onHold,
    required this.fib,
    required this.requests,
  });

  /// Real balance (no card bonus).
  final double balance;

  /// Balance plus the bonus of active cards; what trading can use.
  final double effectiveBalance;
  final double withdrawable;

  /// Taken by withdrawals that are still waiting.
  final double onHold;
  final FibInfo fib;
  final List<WalletRequest> requests;

  factory WalletOverview.fromJson(Map<String, dynamic> j) => WalletOverview(
        balance: _num(j['balance']),
        effectiveBalance: _num(j['effectiveBalance']),
        withdrawable: _num(j['withdrawable']),
        onHold: _num(j['onHold']),
        fib: FibInfo.fromJson((j['fib'] as Map?)?.cast<String, dynamic>()),
        requests: ((j['requests'] as List?) ?? const [])
            .map((e) => WalletRequest.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}
