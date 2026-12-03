import 'package:food_receiver/utils/AppTranslations.dart';
// Goodshine calls, screens and the order total rule, against a local fake server.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_receiver/api/api.dart';
import 'package:food_receiver/api/repository/api_repository.dart';
import 'package:food_receiver/constants/constant.dart';
import 'package:food_receiver/models/all_admin_order_response_model.dart';
import 'package:food_receiver/models/get_customer_order_details_response_model.dart';
import 'package:food_receiver/models/goodshine_model.dart';
import 'package:food_receiver/models/order_history_response_model.dart';
import 'package:food_receiver/models/order_model.dart';
import 'package:food_receiver/ui/Goodshine/goodshine_deals.dart';
import 'package:food_receiver/ui/Goodshine/goodshine_detail.dart';
import 'package:food_receiver/ui/Goodshine/goodshine_sell.dart';
import 'package:food_receiver/ui/Offers/offers_widgets.dart';
import 'package:get/get.dart' hide FormData, MultipartFile;
import 'package:shared_preferences/shared_preferences.dart';

class Call {
  final String method, path;
  final String? auth, key;
  final dynamic body;
  Call(this.method, this.path, this.auth, this.key, this.body);
  @override
  String toString() => '$method $path';
}

final calls = <Call>[];
int status = 200;

final cardJson = <String, dynamic>{
  'id': 'g1', 'code': 'GS-Y7Z5-SPXC-3L82', 'status': 'active', 'source': 'in_store',
  'initial_minor': 3000, 'balance_minor': 1800, 'reserved_minor': 0, 'available_minor': 1800,
  'expires_at': 1893452399, 'recipient_name': 'Anna', 'message': 'Hi', 'created_at': 1796119551,
};

final saleJson = <String, dynamic>{
  'sale_id': 21, 'status': 'issued', 'amount': 30.0, 'code': 'GS-Y7Z5-SPXC-3L82',
  'source': 'in_store', 'payment_method': 'cash', 'created_at': '2026-12-01T12:00:00+01:00',
};

Object respond(String method, String path) {
  if (path.endsWith('/status')) {
    return {'store_id': 13, 'enabled': method == 'PUT', 'vouchers_on': true, 'selling': method == 'PUT'};
  }
  if (path.contains('/deals')) {
    final deal = {
      'deal_id': 7, 'label': 'Xmas', 'price': 40.0, 'value': 50.0, 'ends_at': '2026-12-24T23:59:59',
      'max_sold': 2, 'left': 1, 'sold': 1, 'pending': 0, 'status': 'active', 'is_active': true,
    };
    return method == 'GET' ? {'deals': [deal]} : deal;
  }
  if (path.endsWith('/sell')) return saleJson;
  if (path.endsWith('/sales')) {
    return {
      'sales': [saleJson]
    };
  }
  if (path.endsWith('/resend')) return {'sent': true};
  if (path == '/giftcards/store/13') {
    return {
      'totals': {
        'sold_count': 4,
        'sold_minor': 7000,
        'open_balance_minor': 1800,
        'redeemed_minor': 3000
      },
      'gift_cards': [cardJson],
    };
  }
  return {
    ...cardJson,
    'ledger': [
      {'type': 'issue', 'amount_minor': 3000, 'balance_after_minor': 3000, 'reason': 'in_store'},
      {
        'type': 'redeem',
        'amount_minor': -1200,
        'balance_after_minor': 1800,
        'order_ref': 'order-78360'
      },
    ],
  };
}

void main() {
  Get.addTranslations(AppTranslations().keys);
  Get.locale = const Locale('en');

  late HttpServer server;

  setUpAll(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      calls.add(Call(
        request.method,
        request.uri.toString(),
        request.headers.value('authorization'),
        request.headers.value('idempotency-key'),
        text.isEmpty ? null : jsonDecode(text),
      ));
      request.response.statusCode = status;
      if (request.uri.path.endsWith('/pdf') && status == 200) {
        request.response.headers.contentType = ContentType('application', 'pdf');
        request.response.add(utf8.encode('%PDF'));
      } else {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(status < 300
            ? respond(request.method, request.uri.path)
            : {'detail': 'Gutschein not found'}));
      }
      await request.response.close();
    });
  });

  tearDownAll(() => server.close(force: true));

  setUp(() async {
    HttpOverrides.global = null; // flutter_test blocks HTTP by default
    calls.clear();
    status = 200;
    SharedPreferences.setMockInitialValues({
      valueShared_BASEURL: 'http://127.0.0.1:${server.port}/',
      valueShared_BEARER_KEY: 'test-token',
    });
    await Api.init();
  });

  group('orders', () {
    // €70.50 order: €50 Goodshine, €20.50 by card.
    final json = <String, dynamic>{
      'payment': {'payment_method': 'stripe', 'amount': 20.5, 'status': 'paid'},
      'gift_card_payment': {'amount': 50.0, 'code_last4': '2RTA', 'status': 'redeemed'},
    };

    test('every order model shows the full total, not only the card part', () {
      expect(Order.fromJson(json).total, 70.5);
      expect(orderHistoryResponseModel.fromJson(json).total, 70.5);
      expect(GetCustomerOrderDetails.fromJson(json).total, 70.5);
      expect(AllOrderAdminResponseModel.fromJson(json).total, 70.5);
      expect(Order.fromJson(Order.fromJson(json).toJson()).total, 70.5);
    });

    test('orders without a Goodshine are unchanged', () {
      final order = Order.fromJson({'payment': json['payment']});
      expect(order.total, 20.5);
      expect(gutscheinRows(order.giftCardPayment, 'stripe', 20.5), isEmpty);
    });

    test('rows under the total', () {
      GiftCardPayment gift(String s) =>
          GiftCardPayment(amount: 15, codeLast4: '2RTA', status: s);
      expect(gutscheinRows(gift('held'), 'cash', 25), [
        (label: 'Gutschein (..2RTA)', amount: -15.0),
        (label: 'Cash to collect', amount: 25.0),
      ]);
      expect(gutscheinRows(gift('redeemed'), 'gutschein', 0), hasLength(1));
      expect(gutscheinRows(gift('released'), 'cash', 25), isEmpty);
      expect(gutscheinRows(gift('no_refund'), 'cash', 25).single.label, 'Gift Card: please check');
      expect(signedEuro(-15), '-€15.00');
    });
  });

  test('sell switch: status, then PUT enabled', () async {
    final api = CallService();
    var status = await api.getGiftCardStatus('13');
    expect((status.enabled, status.vouchersOn, status.selling), (false, true, false));
    status = await api.setGiftCardStatus('13', true);
    expect(status.selling, isTrue);
    expect(calls.map((c) => '$c'),
        ['GET /giftcards/store/13/status', 'PUT /giftcards/store/13/status']);
    expect(calls.last.body, {'enabled': true});
  });

  test('deals: list, create, stop, sell with deal_id, price on sales and totals', () async {
    final api = CallService();
    final deal = (await api.getGiftDeals('13')).single;
    expect((deal.price, deal.value, deal.locked, deal.status), (40.0, 50.0, true, 'active'));
    expect(deal.endsAt, DateTime(2026, 12, 24, 23, 59, 59));
    await api.createGiftDeal('13', {'price': 40, 'value': 50});
    await api.updateGiftDeal('13', 7, dealBody(deal, isActive: false));
    await api.sellGiftCard('13', {'deal_id': 7});
    expect(calls.map((c) => '$c'), [
      'GET /giftcards/store/13/deals',
      'POST /giftcards/store/13/deals',
      'PUT /giftcards/store/13/deals/7',
      'POST /giftcards/store/13/sell',
    ]);
    expect(calls[2].body, {
      'price': 40, 'value': 50, 'label': 'Xmas', 'starts_at': null,
      'ends_at': '2026-12-24T23:59:59', 'max_sold': 2, 'is_active': false,
    });
    expect(calls[3].body, {'deal_id': 7});

    final sale = GiftCardSale.fromJson({...saleJson, 'amount': 50.0, 'price': 40.0, 'deal_id': 7});
    expect((sale.price, sale.dealId), (40.0, 7));
    expect(GiftCardSale.fromJson(saleJson).price, 30.0); // no deal: price = amount
    expect(GiftCardTotals.fromJson({'sold_minor': 7000, 'paid_minor': 6000}).paidMinor, 6000);
  });

  test('every endpoint sends the documented method, path, headers and body', () async {
    final api = CallService();
    final page = await api.getGiftCards('13');
    expect(page.totals.openBalanceMinor, 1800);
    expect(page.cards.single.availableMinor, 1800);
    await api.getGiftCards('13', status: 'active', offset: 100);
    await api.lookupGiftCard('13', 'gs 7k4m');
    expect((await api.getGiftCard('13', 'g1')).ledger.last.orderRef, 'order-78360');
    expect((await api.sellGiftCard('13', {'amount': 30})).saleId, 21);
    expect((await api.getGiftCardSales('13', status: 'issued')).single.amount, 30);
    expect(utf8.decode(await api.getGiftCardPdf('13', 21)), '%PDF');
    await api.resendGiftCard('13', 21);
    await api.resendGiftCard('13', 21, email: 'a@b.de');
    await api.adjustGiftCard('13', 'g1', -500, 'typo', 'key-1');
    await api.voidGiftCard('13', 'g1', 'refunded', 'key-2');

    expect(calls.map((c) => '$c'), [
      'GET /giftcards/store/13?limit=100&offset=0',
      'GET /giftcards/store/13?status=active&limit=100&offset=100',
      'POST /giftcards/store/13/lookup',
      'GET /giftcards/store/13/g1',
      'POST /giftcards/store/13/sell',
      'GET /giftcards/store/13/sales?status=issued&limit=100&offset=0',
      'GET /giftcards/store/13/sales/21/pdf',
      'POST /giftcards/store/13/sales/21/resend',
      'POST /giftcards/store/13/sales/21/resend',
      'POST /giftcards/store/13/g1/adjust',
      'POST /giftcards/store/13/g1/void',
    ]);
    expect(calls.every((c) => c.auth == 'Bearer test-token'), true);
    expect(calls[2].body, {'code': 'gs 7k4m'});
    expect(calls[4].body, {'amount': 30});
    expect(calls[7].body, isEmpty);
    expect(calls[8].body, {'email': 'a@b.de'});
    expect(calls[9].body, {'amount_minor': -500, 'reason': 'typo'});
    expect(calls[9].key, 'key-1');
    expect(calls[10].body, {'reason': 'refunded'});
    expect(calls[10].key, 'key-2');
  });

  test('server errors surface the detail text, also for the PDF', () async {
    status = 404;
    await expectLater(CallService().getGiftCard('13', 'x'), throwsA('Gutschein not found'));
    await expectLater(CallService().getGiftCardPdf('13', 1), throwsA('Gutschein not found'));
  });

  // ---------------- screens ----------------

  Future<void> open(WidgetTester tester, Widget sheet) async {
    tester.view.physicalSize = const Size(400, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(), locale: Get.locale, home: Scaffold(body: sheet)));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> closePopup(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  }

  Finder field(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(OfferTextField)).first,
      matching: find.byType(TextField));

  testWidgets('German: sell and detail screens show German text', (tester) async {
    Get.locale = const Locale('de');
    addTearDown(() => Get.locale = const Locale('en'));
    await open(tester, const GoodshineSell(storeId: '13'));
    expect(find.text('Verkaufen (bar)'), findsOneWidget);
    expect(find.text('Betrag (€) *'), findsOneWidget);
    await finish(tester);
    await open(tester, const GoodshineDetail(storeId: '13', cardId: 'g1', readOnly: false));
    await settle(tester);
    expect(find.text('Bearbeiten'), findsOneWidget);
    expect(find.text('Verlauf'), findsOneWidget);
    expect(find.text('Eingelöst · Bestellung 78360 ›'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('sell: bad amounts send nothing, a good one is sent as typed', (tester) async {
    await open(tester, const GoodshineSell(storeId: '13'));
    for (final bad in ['', '4.99', '501', '10.999', 'ten']) {
      await tester.enterText(field('Amount (€) *'), bad);
      await tester.tap(find.text('Sell (cash)'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('Amount must be'), findsOneWidget, reason: bad);
      await closePopup(tester);
    }
    expect(calls, isEmpty);

    await tester.enterText(field('Amount (€) *'), '30');
    await tester.enterText(field('Recipient name'), ' Anna ');
    await tester.tap(find.text('Sell (cash)'));
    await settle(tester);
    expect('${calls.single}', 'POST /giftcards/store/13/sell');
    expect(calls.single.body, {'amount': 30, 'recipient_name': 'Anna'});
    expect(find.text('GS-Y7Z5-SPXC-3L82'), findsOneWidget);
    expect(find.text('Print PDF'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('detail: history, minus and plus popups in cents, void is off', (tester) async {
    await open(tester, const GoodshineDetail(storeId: '13', cardId: 'g1', readOnly: false));
    await settle(tester);
    expect(find.text('Bought'), findsOneWidget);
    expect(find.text('Spent · Order 78360 ›'), findsOneWidget);
    calls.clear();

    // Edit is minus only: the field starts at -5, a typed 7 books -7.00, chips are -10, -15 ...
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Balance'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('balance-field'))).controller!.text, '-5');
    await tester.tap(find.text('-€15'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('balance-field'))).controller!.text, '-15');
    await tester.enterText(find.byKey(const Key('balance-field')), '7');
    await tester.enterText(field('Reason'), 'typo');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect('${calls.first}', 'POST /giftcards/store/13/g1/adjust');
    expect(calls.first.body, {'amount_minor': -700, 'reason': 'typo'});
    expect(calls.first.key, isNotNull);

    // Refund is plus only: the field starts at +5, the +EUR 10 chip books +10.00.
    calls.clear();
    await tester.tap(find.text('Refund'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('balance-field'))).controller!.text, '+5');
    await tester.tap(find.text('+€10'));
    await tester.pump();
    await tester.enterText(field('Reason'), 'refund');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(calls.first.body, {'amount_minor': 1000, 'reason': 'refund'});

    // Void works, shown as "Deactivate".
    calls.clear();
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Reason'), 'sold by mistake');
    await tester.tap(find.widgetWithText(TextButton, 'Deactivate'));
    await settle(tester);
    expect('${calls.first}', 'POST /giftcards/store/13/g1/void');
    expect(calls.first.body, {'reason': 'sold by mistake'});
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('detail is read only for multi-store owners', (tester) async {
    await open(tester, const GoodshineDetail(storeId: '13', cardId: 'g1', readOnly: true));
    await settle(tester);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Deactivate'), findsNothing);
    await finish(tester);
  });
}
