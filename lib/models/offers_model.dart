import 'package:get/get.dart' show Trans;

// Models for the voucher server (/offers/store/...).
// Money is in cents, percentages in basis points (2000 = 20 %), response times in Unix seconds.

int? _int(dynamic v) => (v as num?)?.toInt();

DateTime? _time(dynamic v) =>
    v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000);

List<T> _list<T>(dynamic v, T Function(Map<String, dynamic>) fromJson) =>
    [for (final e in (v as List? ?? const [])) fromJson(Map<String, dynamic>.from(e))];

/// "5", "5,50", "5.5" -> 500, 550, 550. Euros -> cents and percent -> basis points.
/// More than 2 decimals is rejected, so nothing is silently rounded.
int? toMinor(String text) {
  final t = text.trim().replaceAll(',', '.');
  if (RegExp(r'\.\d{3,}').hasMatch(t)) return null;
  final v = double.tryParse(t);
  return v == null ? null : (v * 100).round();
}

/// 500 -> "5", 550 -> "5.50"
String fromMinor(int? v) => v == null ? '' : (v / 100).toStringAsFixed(v % 100 == 0 ? 0 : 2);

class OfferStoreStatus {
  final bool serviceConfigured;
  final bool vouchersEnabled;
  final bool synced;
  final String? lastError;

  OfferStoreStatus.fromJson(Map<String, dynamic> json)
      : serviceConfigured = json['service_configured'] == true,
        vouchersEnabled = json['vouchers_enabled'] == true,
        synced = json['synced'] == true,
        lastError = json['last_error']?.toString();
}

class OfferTarget {
  final String type; // category | product | variant
  final int id;
  final bool exclude;
  final String role; // buy | get

  OfferTarget({required this.type, required this.id, this.exclude = false, this.role = 'buy'});

  OfferTarget.fromJson(Map<String, dynamic> json)
      : type = json['type'],
        id = _int(json['id'])!,
        exclude = json['exclude'] == true,
        role = json['role'] ?? 'buy';

  Map<String, dynamic> toJson() => {'type': type, 'id': id, 'exclude': exclude, 'role': role};
}

class OfferSchedule {
  int day; // 0 = Monday
  String start; // HH:MM, restaurant time
  String end;

  OfferSchedule({this.day = 0, this.start = '11:00', this.end = '14:00'});

  OfferSchedule.fromJson(Map<String, dynamic> json)
      : day = _int(json['day'])!,
        start = json['start'],
        end = json['end'];

  Map<String, dynamic> toJson() => {'day': day, 'start': start, 'end': end};
}

class OfferDate {
  String date; // yyyy-MM-dd
  String mode; // include | exclude
  String? start;
  String? end;

  OfferDate({required this.date, this.mode = 'exclude', this.start, this.end});

  OfferDate.fromJson(Map<String, dynamic> json)
      : date = json['date'],
        mode = json['mode'],
        start = json['start'],
        end = json['end'];

  Map<String, dynamic> toJson() => {
        'date': date,
        'mode': mode,
        if (start != null) 'start': start,
        if (end != null) 'end': end,
      };
}

class OfferUsage {
  final int redeemed;
  final int held;
  final int codes;

  OfferUsage.fromJson(Map<String, dynamic> json)
      : redeemed = _int(json['redeemed']) ?? 0,
        held = _int(json['held']) ?? 0,
        codes = _int(json['codes']) ?? 0;
}

class Offer {
  String? id;
  String name;
  String? label;
  String? description;
  String trigger; // auto | code
  String benefit; // percent | fixed_off | fixed_price | free_delivery | buy_x_get_y
  int value;
  String appliesTo; // item | cart | delivery
  int minSpendMinor;
  int? maxDiscountMinor;
  int priority;
  bool combinable;
  List<String>? orderTypes; // null = all
  DateTime? startsAt;
  DateTime? endsAt;
  int? maxUsesTotal;
  int? maxUsesPerCustomer;
  int? buyQty;
  int? getQty;
  int? maxApplications;
  String status; // active | paused | archived
  List<OfferTarget> targets;
  List<OfferSchedule> schedules;
  List<OfferDate> dates;
  OfferUsage? usage; // only on GET of a single offer

  Offer({
    this.id,
    this.name = '',
    this.label,
    this.description,
    this.trigger = 'auto',
    this.benefit = 'percent',
    this.value = 0,
    this.appliesTo = 'item',
    this.minSpendMinor = 0,
    this.maxDiscountMinor,
    this.priority = 0,
    this.combinable = true,
    this.orderTypes,
    this.startsAt,
    this.endsAt,
    this.maxUsesTotal,
    this.maxUsesPerCustomer,
    this.buyQty,
    this.getQty,
    this.maxApplications,
    this.status = 'active',
    List<OfferTarget>? targets,
    List<OfferSchedule>? schedules,
    List<OfferDate>? dates,
    this.usage,
  })  : targets = targets ?? [],
        schedules = schedules ?? [],
        dates = dates ?? [];

  factory Offer.fromJson(Map<String, dynamic> json) => Offer(
        id: json['id']?.toString(),
        name: json['name'] ?? '',
        label: json['label'],
        description: json['description'],
        trigger: json['trigger'] ?? 'auto',
        benefit: json['benefit'] ?? 'percent',
        value: _int(json['value']) ?? 0,
        appliesTo: json['applies_to'] ?? 'item',
        minSpendMinor: _int(json['min_spend_minor']) ?? 0,
        maxDiscountMinor: _int(json['max_discount_minor']),
        priority: _int(json['priority']) ?? 0,
        combinable: json['combinable'] != false,
        orderTypes: (json['order_types'] as List?)?.cast<String>(),
        startsAt: _time(json['starts_at']),
        endsAt: _time(json['ends_at']),
        maxUsesTotal: _int(json['max_uses_total']),
        maxUsesPerCustomer: _int(json['max_uses_per_customer']),
        buyQty: _int(json['buy_qty']),
        getQty: _int(json['get_qty']),
        maxApplications: _int(json['max_applications']),
        status: json['status'] ?? 'active',
        targets: _list(json['targets'], OfferTarget.fromJson),
        schedules: _list(json['schedules'], OfferSchedule.fromJson),
        dates: _list(json['dates'], OfferDate.fromJson),
        usage: json['usage'] == null
            ? null
            : OfferUsage.fromJson(Map<String, dynamic>.from(json['usage'])),
      );

  /// Body for create and edit. Edit replaces the whole offer, so everything is sent.
  // ponytail: assumes the device clock is in restaurant time (Europe/Berlin).
  Map<String, dynamic> toJson() => {
        'name': name,
        'label': label,
        'description': description,
        'trigger': trigger,
        'benefit': benefit,
        'value': value,
        'applies_to': appliesTo,
        'min_spend_minor': minSpendMinor,
        'max_discount_minor': maxDiscountMinor,
        'priority': priority,
        'combinable': combinable,
        'order_types': orderTypes,
        'starts_at': startsAt?.toUtc().toIso8601String(),
        'ends_at': endsAt?.toUtc().toIso8601String(),
        'max_uses_total': maxUsesTotal,
        'max_uses_per_customer': maxUsesPerCustomer,
        'buy_qty': buyQty,
        'get_qty': getQty,
        'max_applications': maxApplications,
        'targets': [for (final t in targets) t.toJson()],
        'schedules': [for (final s in schedules) s.toJson()],
        'dates': [for (final d in dates) d.toJson()],
      };

  /// "€5.00 off whole cart", "10% off whole cart", "Buy 1 get 1 free"
  String get summary {
    final on = switch (appliesTo) {
      'cart' => 'whole_cart'.tr,
      'delivery' => 'vc_delivery'.tr,
      _ => 'items'.tr,
    };
    final euros = '€${(value / 100).toStringAsFixed(2)}';
    String off(String amount) => 'value_off_on'.trParams({'value': amount, 'on': on});
    return switch (benefit) {
      'percent' => off('${fromMinor(value)}%'),
      'fixed_off' => off(euros),
      'fixed_price' => 'fixed_price_price'.trParams({'price': euros}),
      'free_delivery' => 'free_delivery'.tr,
      'buy_x_get_y' => value == 10000
          ? 'buy_buy_get_get_free'.trParams({'buy': '$buyQty', 'get': '$getQty'})
          : 'buy_buy_get_get_at_percent'.trParams({'buy': '$buyQty', 'get': '$getQty', 'percent': fromMinor(value)}),
      _ => benefit,
    };
  }
}

class OfferCodeEvent {
  final String action;
  final DateTime? at;
  final String? actor;

  OfferCodeEvent.fromJson(Map<String, dynamic> json)
      : action = json['action'] ?? '',
        at = _time(json['at']),
        actor = json['actor']?.toString();
}

class OfferCode {
  final String id;
  final String code;
  final String kind; // shared | single | personal
  final String? customerRef;
  final int? maxUses;
  final DateTime? expiresAt;
  final bool isActive;
  final List<OfferCodeEvent> events; // only on GET of a single code

  OfferCode.fromJson(Map<String, dynamic> json)
      : id = json['id'].toString(),
        code = json['code'] ?? '',
        kind = json['kind'] ?? '',
        customerRef = json['customer_ref'],
        maxUses = _int(json['max_uses']),
        expiresAt = _time(json['expires_at']),
        isActive = json['is_active'] == true,
        events = _list(json['events'], OfferCodeEvent.fromJson);
}

class OfferCodePage {
  final int total;
  final List<OfferCode> codes;

  OfferCodePage.fromJson(Map<String, dynamic> json)
      : codes = _list(json['codes'], OfferCode.fromJson),
        total = _int(json['total']) ?? (json['codes'] as List? ?? const []).length;
}
