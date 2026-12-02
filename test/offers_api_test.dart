import 'package:food_receiver/utils/AppTranslations.dart';
// Runs the real CallService and Offers screens against a local fake server,
// so every method, path, header and body is checked without touching real data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_receiver/api/api.dart';
import 'package:food_receiver/api/repository/api_repository.dart';
import 'package:food_receiver/constants/constant.dart';
import 'package:food_receiver/models/offers_model.dart';
import 'package:food_receiver/ui/Offers/offer_codes.dart';
import 'package:food_receiver/ui/Offers/offer_form.dart';
import 'package:food_receiver/ui/Offers/offers_widgets.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Call {
  final String method, path;
  final String? auth, key;
  final dynamic body;
  Call(this.method, this.path, this.auth, this.key, this.body);
}

final calls = <Call>[];
int status = 200;
Object? failure; // response body when status is not 2xx

final offerJson = <String, dynamic>{
  'id': 'o1', 'store_id': 13, 'name': 'Everything', 'label': '1+1', 'description': 'Text',
  'trigger': 'code', 'benefit': 'buy_x_get_y', 'value': 5000, 'applies_to': 'item',
  'currency': 'EUR', 'min_spend_minor': 1050, 'max_discount_minor': null, 'priority': -5,
  'combinable': false, 'order_types': ['delivery', 'dine_in'], 'starts_at': 1795784400,
  'ends_at': 1798784400, 'max_uses_total': 100, 'max_uses_per_customer': 2, 'buy_qty': 2,
  'get_qty': 1, 'max_applications': 3, 'status': 'active',
  'targets': [
    {'type': 'category', 'id': 7, 'exclude': false, 'role': 'buy'},
    {'type': 'product', 'id': 593, 'exclude': true, 'role': 'buy'},
    {'type': 'variant', 'id': 4410, 'exclude': false, 'role': 'get'},
  ],
  'schedules': [
    {'day': 4, 'start': '22:00', 'end': '02:00'}
  ],
  'dates': [
    {'date': '2026-12-24', 'mode': 'exclude'},
    {'date': '2027-02-14', 'mode': 'include', 'start': '17:00', 'end': '24:00'},
  ],
};

final codeJson = <String, dynamic>{
  'id': 'c1', 'offer_id': 'o1', 'code': 'SUMMER5', 'kind': 'shared', 'customer_ref': null,
  'max_uses': 500, 'expires_at': null, 'is_active': true, 'created_at': 1795784417,
};

Object respond(String method, String path) {
  if (path.endsWith('/status')) {
    return {
      'store_id': 13, 'service_configured': true, 'vouchers_enabled': true, 'synced': true,
      'last_error': null,
    };
  }
  if (path.contains('/codes/')) {
    return {
      ...codeJson,
      'events': [
        {'action': 'issued', 'at': 1795784417, 'actor': 'integration'}
      ],
    };
  }
  if (path.endsWith('/codes')) {
    return {'total': 1, 'codes': [codeJson]};
  }
  if (path == '/offers/store/13' && method == 'GET') {
    return {'offers': [offerJson]};
  }
  return {
    ...offerJson,
    'usage': {'redeemed': 12, 'held': 1, 'codes': 0},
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
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(
          status < 300 ? respond(request.method, request.uri.path) : failure));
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

  group('CallService', () {
    test('every endpoint sends the documented method, path, headers and body', () async {
      final api = CallService();
      final body = {'name': 'x'};

      expect((await api.getOfferStatus('13')).vouchersEnabled, true);
      await api.setOfferStatus('13', false);
      expect((await api.getOffers('13')).single.name, 'Everything');
      await api.getOffers('13', status: 'archived', trigger: 'code');
      await api.getOffers('13', trigger: 'auto');
      expect((await api.getOffer('13', 'o1')).usage!.redeemed, 12);
      await api.createOffer('13', body, 'key-1');
      await api.updateOffer('13', 'o1', body);
      for (final action in ['pause', 'resume', 'archive']) {
        await api.changeOfferState('13', 'o1', action);
      }
      await api.createOfferCodes('13', 'o1', {'mode': 'shared'}, 'key-2');
      expect((await api.getOfferCodes('13', 'o1')).total, 1);
      await api.getOfferCodes('13', 'o1', limit: 50, offset: 100);
      expect((await api.getOfferCode('13', 'c1')).events.single.action, 'issued');
      await api.revokeOfferCode('13', 'c1');

      expect(calls.map((c) => '${c.method} ${c.path}'), [
        'GET /offers/store/13/status',
        'PUT /offers/store/13/status',
        'GET /offers/store/13',
        'GET /offers/store/13?status=archived&trigger=code',
        'GET /offers/store/13?trigger=auto',
        'GET /offers/store/13/o1',
        'POST /offers/store/13',
        'PUT /offers/store/13/o1',
        'POST /offers/store/13/o1/pause',
        'POST /offers/store/13/o1/resume',
        'POST /offers/store/13/o1/archive',
        'POST /offers/store/13/o1/codes',
        'GET /offers/store/13/o1/codes?limit=100&offset=0',
        'GET /offers/store/13/o1/codes?limit=50&offset=100',
        'GET /offers/store/13/codes/c1',
        'POST /offers/store/13/codes/c1/revoke',
      ]);
      expect(calls.every((c) => c.auth == 'Bearer test-token'), true);
      expect(calls[1].body, {'enabled': false});
      expect(calls[6].body, body);
      expect(calls[6].key, 'key-1');
      expect(calls[7].body, body);
      expect(calls[11].key, 'key-2');
      expect(calls.where((c) => c.key != null).length, 2);
    });

    test('server errors surface the detail text', () async {
      for (final (code, response, message) in [
        (404, {'detail': 'Offer not found'}, 'Offer not found'),
        (409, {'detail': 'Code already exists: SUMMER5'}, 'Code already exists: SUMMER5'),
        (
          422,
          {
            'detail': [
              {'msg': 'Value error, A cart percentage needs max_discount_minor'}
            ]
          },
          'Value error, A cart percentage needs max_discount_minor'
        ),
        (503, 'gateway down', 'Request failed (503). Please try again.'),
      ]) {
        status = code;
        failure = response;
        await expectLater(CallService().getOffer('13', 'o1'), throwsA(message));
      }
    });
  });

  // ---------------- screens ----------------

  Future<void> open(WidgetTester tester, Widget sheet) async {
    tester.view.physicalSize = const Size(400, 6000); // whole form on screen
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(GetMaterialApp(
        translations: AppTranslations(), locale: Get.locale, home: Scaffold(body: sheet)));
  }

  /// Lets real network answers arrive inside a widget test.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30)); // snackbar and request timers
  }

  Finder field(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(OfferTextField)).first,
      matching: find.byType(TextField));

  Future<void> choose(WidgetTester tester, String current, String next) async {
    await tester.tap(find.text(current).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(next).last);
    await tester.pumpAndSettle();
  }

  testWidgets('new offer: form values become cents / basis points', (tester) async {
    await open(tester, OfferForm(storeId: '13', menu: OfferMenu()));
    await tester.enterText(field('Name *'), ' Happy Hour ');
    await tester.enterText(field('Badge label'), '-20%');
    await tester.enterText(field('Percent off *'), '20');
    await tester.enterText(field('Minimum order value (€)'), '10,50');
    await tester.tap(find.text('Collection'));
    await tester.tap(find.text('Create offer'));
    await settle(tester);

    final call = calls.single;
    expect('${call.method} ${call.path}', 'POST /offers/store/13');
    expect(call.key, isNotNull);
    expect(call.body, {
      'name': 'Happy Hour', 'label': '-20%', 'description': null, 'trigger': 'auto',
      'benefit': 'percent', 'value': 2000, 'applies_to': 'item', 'min_spend_minor': 1050,
      'max_discount_minor': null, 'priority': 0, 'combinable': true,
      'order_types': ['collection'], 'starts_at': null, 'ends_at': null,
      'max_uses_total': null, 'max_uses_per_customer': null, 'buy_qty': null, 'get_qty': null,
      'max_applications': null, 'targets': [], 'schedules': [], 'dates': [],
    });
    await finish(tester);
  });

  testWidgets('edit offer: saving without changes sends everything back unchanged', (tester) async {
    final offer = Offer.fromJson(offerJson);
    await open(tester, OfferForm(storeId: '13', offer: offer, menu: OfferMenu()));
    await tester.tap(find.text('Save changes'));
    await settle(tester);

    final call = calls.single;
    expect('${call.method} ${call.path}', 'PUT /offers/store/13/o1');
    expect(call.body, offer.toJson());
    for (final key in call.body.keys.where((k) => !k.endsWith('_at'))) {
      expect(call.body[key], offerJson[key], reason: key);
    }
    await finish(tester);
  });

  testWidgets('every benefit and "applies to" can be selected without errors', (tester) async {
    await open(tester, OfferForm(storeId: '13', menu: OfferMenu()));
    var current = 'Percentage off';
    for (final next in ['Amount off', 'Fixed price', 'Free Delivery', 'Buy X get Y', 'Percentage off']) {
      await choose(tester, current, next);
      expect(tester.takeException(), isNull, reason: next);
      current = next;
    }
    await choose(tester, 'Menu items', 'Whole cart');
    await choose(tester, 'Automatically', 'Only with a code');
    expect(find.text('Total uses'), findsOneWidget);
    expect(find.text('Which items'), findsNothing);
    await finish(tester);
  });

  testWidgets('invalid input is stopped before any request', (tester) async {
    await open(tester, OfferForm(storeId: '13', menu: OfferMenu()));
    Future<void> rejected(String message) async {
      await tester.tap(find.text('Create offer'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(message), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    await rejected('Name is required');
    await tester.enterText(field('Name *'), 'x');
    await rejected('Enter the discount value');
    await tester.enterText(field('Percent off *'), '150');
    await rejected('Percent cannot be above 100');
    await tester.enterText(field('Percent off *'), '10');
    await tester.enterText(field('Minimum order value (€)'), '10 euro');
    await rejected('Minimum order value is not a valid number');
    await tester.enterText(field('Minimum order value (€)'), '');
    await choose(tester, 'Menu items', 'Whole cart');
    await rejected('A cart percentage needs a maximum discount');
    expect(calls, isEmpty);
    await finish(tester);
  });

  testWidgets('codes: wrong numbers are stopped before any request', (tester) async {
    await open(tester,
        OfferCodes(storeId: '13', offer: Offer.fromJson(offerJson), readOnly: false));
    await settle(tester);
    await tester.tap(find.text('New codes'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Max uses'), 'ten');
    calls.clear();
    await tester.tap(find.text('Create'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Max uses must be a whole number above 0'), findsOneWidget);
    expect(calls, isEmpty);
    await tester.pump(const Duration(seconds: 5)); // let the error popup close
    await tester.pumpAndSettle();
    await finish(tester);
  });

  testWidgets('codes screen shows usage, list, history and revokes', (tester) async {
    await open(tester,
        OfferCodes(storeId: '13', offer: Offer.fromJson(offerJson), readOnly: false));
    await settle(tester);
    expect(find.text('Redeemed 12'), findsOneWidget);
    expect(find.text('SUMMER5'), findsOneWidget);

    await tester.tap(find.text('SUMMER5'));
    await settle(tester);
    expect(find.text('Issued'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
    await settle(tester);
    expect(calls.map((c) => '${c.method} ${c.path}'),
        contains('POST /offers/store/13/codes/c1/revoke'));
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  for (final (mode, inputs, body) in [
    (
      'Shared — one public code',
      {'Code': 'summer5', 'Max uses': '500'},
      {'mode': 'shared', 'code': 'SUMMER5', 'max_uses': 500}
    ),
    (
      'Bulk — many random codes',
      {'Number of codes': '500'},
      {'mode': 'bulk', 'count': 500, 'max_uses_each': 1}
    ),
    (
      'Personal — one per customer',
      {'Customer ids': '881, user-882'},
      {
        'mode': 'personal',
        'customer_refs': ['user-881', 'user-882'],
        'max_uses_each': 1
      }
    ),
    (
      'Import — your own codes',
      {'Codes': 'pizza2026\nWELCOME-AB12'},
      {
        'mode': 'import',
        'codes': [
          {'code': 'PIZZA2026'},
          {'code': 'WELCOME-AB12'}
        ]
      }
    ),
  ]) {
    testWidgets('create codes: $mode', (tester) async {
      await open(tester,
          OfferCodes(storeId: '13', offer: Offer.fromJson(offerJson), readOnly: false));
      await settle(tester);
      await tester.tap(find.text('New codes'));
      await tester.pumpAndSettle();
      if (!mode.startsWith('Shared')) await choose(tester, 'Shared — one public code', mode);
      for (final input in inputs.entries) {
        await tester.enterText(field(input.key), input.value);
      }
      calls.clear();
      await tester.tap(find.text('Create'));
      await settle(tester);

      final post = calls.firstWhere((c) => c.method == 'POST');
      expect(post.path, '/offers/store/13/o1/codes');
      expect(post.key, isNotNull);
      expect(post.body, body);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });
  }
}
