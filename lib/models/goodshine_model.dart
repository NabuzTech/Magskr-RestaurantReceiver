import 'package:get/get.dart' show Trans;

// Goodshine (gift cards). Sale `amount` and order amounts are euros; `*_minor` are cents.

int _int(dynamic v) => (v as num?)?.toInt() ?? 0;

double? _double(dynamic v) => (v as num?)?.toDouble();

DateTime? _unix(dynamic v) =>
    v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000);

/// expires_at is always 31 Dec 23:59 Berlin (CET, UTC+1): shift so the date reads the same on any device.
DateTime? _unixBerlin(dynamic v) => v == null
    ? null
    : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000, isUtc: true)
        .add(const Duration(hours: 1));

DateTime? _iso(dynamic v) => v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

List<T> _list<T>(dynamic v, T Function(Map<String, dynamic>) fromJson) =>
    [for (final e in (v as List? ?? const [])) fromJson(Map<String, dynamic>.from(e))];

/// 1230 -> "€12.30", -500 -> "-€5.00"
String euro(int minor) => '${minor < 0 ? '-' : ''}€${(minor.abs() / 100).toStringAsFixed(2)}';

// ---------------- Goodshine on orders ----------------

/// `gift_card_payment` of an order: the part paid with a Goodshine.
class GiftCardPayment {
  final double amount;
  final String codeLast4;
  final String status; // held | redeemed | released | refunded | expired | no_refund

  GiftCardPayment({required this.amount, this.codeLast4 = '', this.status = 'held'});

  static GiftCardPayment? maybe(dynamic json) => json is! Map
      ? null
      : GiftCardPayment(
          amount: _double(json['amount']) ?? 0,
          codeLast4: json['code_last4']?.toString() ?? '',
          status: json['status']?.toString() ?? 'held',
        );

  Map<String, dynamic> toJson() => {'amount': amount, 'code_last4': codeLast4, 'status': status};
}

/// Order total. With a Goodshine, `payment.amount` is only the card/cash part.
double orderTotal(GiftCardPayment? gift, double? invoiceTotal, double? paymentAmount) =>
    gift == null
        ? paymentAmount ?? 0
        : invoiceTotal ?? (paymentAmount ?? 0) + gift.amount;

/// Extra rows under the total, for screens and receipts. Empty = nothing to show.
/// Plain ASCII dashes and dots, because receipt printers cannot print "−" or "…".
List<({String label, double? amount})> gutscheinRows(
    GiftCardPayment? gift, String? method, double? paymentAmount,
    [String Function(String key)? translate]) {
  final tr = translate ?? (String key) => key.tr;
  if (gift == null || gift.status == 'released') return const [];
  final name = 'Gutschein (..${gift.codeLast4})';
  if (gift.status == 'expired' || gift.status == 'no_refund') {
    return [(label: tr('gutschein_please_check'), amount: null)];
  }
  if (gift.status == 'refunded') {
    return [(label: '$name ${tr('returned')}', amount: gift.amount)];
  }
  final rest = paymentAmount ?? 0;
  final restLabel = switch (method?.toLowerCase()) {
    'cash' => tr('cash_to_collect'),
    'stripe' || 'card' => tr('card'),
    'paypal' => 'PayPal',
    _ => tr('rest'),
  };
  return [
    (label: name, amount: -gift.amount),
    if (rest > 0) (label: restLabel, amount: rest),
  ];
}

String signedEuro(double amount) => euro((amount * 100).round());

// ---------------- owner screens ----------------

class GiftCardTotals {
  final int soldCount;
  final int soldMinor;
  final int openBalanceMinor;
  final int redeemedMinor;
  final int paidMinor; // money actually taken (sold_minor - deal discounts)

  GiftCardTotals.fromJson(Map<String, dynamic> json)
      : soldCount = _int(json['sold_count']),
        soldMinor = _int(json['sold_minor']),
        paidMinor = json['paid_minor'] == null ? _int(json['sold_minor']) : _int(json['paid_minor']),
        openBalanceMinor = _int(json['open_balance_minor']),
        redeemedMinor = _int(json['redeemed_minor']);
}

class LedgerEntry {
  final String type; // issue | redeem | refund | adjust | void
  final int amountMinor;
  final int balanceAfterMinor;
  final String? orderRef; // "order-78360"
  final String? reason;
  final DateTime? createdAt; // unix seconds from the server, shown in local time

  LedgerEntry.fromJson(Map<String, dynamic> json)
      : type = json['type']?.toString() ?? '',
        amountMinor = _int(json['amount_minor']),
        balanceAfterMinor = _int(json['balance_after_minor']),
        orderRef = json['order_ref']?.toString(),
        reason = json['reason']?.toString(),
        createdAt = _unix(json['created_at']);
}

class GiftCard {
  final String id;
  final String code;
  final String status; // active | empty | expired | voided
  final String source; // online | in_store
  final int initialMinor;
  final int balanceMinor;
  final int reservedMinor;
  final int availableMinor;
  final DateTime? expiresAt;
  final DateTime? createdAt;
  final String? recipientName;
  final String? message;
  final int paidMinor; // what the buyer paid
  final List<LedgerEntry> ledger; // only on the card detail

  GiftCard.fromJson(Map<String, dynamic> json)
      : id = json['id']?.toString() ?? '',
        code = json['code']?.toString() ?? '',
        status = json['status']?.toString() ?? '',
        source = json['source']?.toString() ?? '',
        initialMinor = _int(json['initial_minor']),
        balanceMinor = _int(json['balance_minor']),
        reservedMinor = _int(json['reserved_minor']),
        availableMinor = _int(json['available_minor']),
        expiresAt = _unixBerlin(json['expires_at']),
        createdAt = _unix(json['created_at']),
        recipientName = json['recipient_name'],
        message = json['message'],
        paidMinor = json['paid_minor'] == null ? _int(json['initial_minor']) : _int(json['paid_minor']),
        ledger = _list(json['ledger'], LedgerEntry.fromJson);
}

class GiftCardPage {
  final GiftCardTotals totals;
  final List<GiftCard> cards;

  GiftCardPage.fromJson(Map<String, dynamic> json)
      : totals = GiftCardTotals.fromJson(Map<String, dynamic>.from(json['totals'] ?? {})),
        cards = _list(json['gift_cards'], GiftCard.fromJson);
}

class GiftCardSale {
  final int saleId;
  final String status; // pending | paid | issued | failed | abandoned
  final double amount; // euros, the Goodshine value
  final double price; // euros charged; below amount for a deal
  final int? dealId; // null = normal sale
  final String? code;
  final String source;
  final String paymentMethod;
  final String? buyerName;
  final String? buyerEmail;
  final String? recipientName;
  final String? lastError;
  final DateTime? createdAt;

  GiftCardSale.fromJson(Map<String, dynamic> json)
      : saleId = _int(json['sale_id']),
        status = json['status']?.toString() ?? '',
        amount = _double(json['amount']) ?? 0,
        price = _double(json['price']) ?? _double(json['amount']) ?? 0,
        dealId = (json['deal_id'] as num?)?.toInt(),
        code = json['code'],
        source = json['source']?.toString() ?? '',
        paymentMethod = json['payment_method']?.toString() ?? '',
        buyerName = json['buyer_name'],
        buyerEmail = json['buyer_email'],
        recipientName = json['recipient_name'],
        lastError = json['last_error']?.toString(),
        createdAt = _iso(json['created_at']);

  static List<GiftCardSale> listFromJson(Map<String, dynamic> json) =>
      _list(json['sales'], GiftCardSale.fromJson);
}

/// A discounted Goodshine, e.g. pay EUR 40, get EUR 50.
class GiftDeal {
  final int dealId;
  final String label;
  final double price; // euros the customer pays
  final double value; // euros the Goodshine is worth
  final DateTime? startsAt; // Berlin wall time
  final DateTime? endsAt;
  final int? maxSold; // null = unlimited
  final int? left;
  final int sold;
  final int pending;
  final String status; // active | scheduled | ended | sold_out | off
  final bool isActive;

  GiftDeal.fromJson(Map<String, dynamic> json)
      : dealId = _int(json['deal_id']),
        label = json['label']?.toString() ?? '',
        price = _double(json['price']) ?? 0,
        value = _double(json['value']) ?? 0,
        startsAt = _wall(json['starts_at']),
        endsAt = _wall(json['ends_at']),
        maxSold = (json['max_sold'] as num?)?.toInt(),
        left = (json['left'] as num?)?.toInt(),
        sold = _int(json['sold']),
        pending = _int(json['pending']),
        status = json['status']?.toString() ?? '',
        isActive = json['is_active'] != false;

  /// Price and value can't change once anyone bought or started buying.
  bool get locked => sold + pending > 0;

  static List<GiftDeal> listFromJson(Map<String, dynamic> json) =>
      _list(json['deals'], GiftDeal.fromJson);
}

/// Deal times are Berlin wall time without zone: keep them as typed, no device conversion.
DateTime? _wall(dynamic v) => v == null ? null : DateTime.tryParse(v.toString().split('+').first);

/// 40 -> "40", 12.5 -> "12.5" (euros as typed, for request bodies and text fields).
num euroNum(int minor) => minor % 100 == 0 ? minor ~/ 100 : minor / 100;

/// Sell switch of a store: `selling` = the Gutschein switch AND the voucher switch are on.
class GiftCardSellStatus {
  final bool enabled; // the Gutschein switch
  final bool vouchersOn; // the voucher (offers) switch
  final bool selling;

  GiftCardSellStatus.fromJson(Map<String, dynamic> json)
      : enabled = json['enabled'] == true,
        vouchersOn = json['vouchers_on'] == true,
        selling = json['selling'] == true;
}
