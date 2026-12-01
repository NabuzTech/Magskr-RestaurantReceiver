import 'package:flutter_test/flutter_test.dart';
import 'package:food_receiver/models/offers_model.dart';

void main() {
  test('euros/percent convert to cents/basis points and back', () {
    expect(toMinor('5'), 500);
    expect(toMinor('8,90'), 890);
    expect(toMinor('19.99'), 1999);
    expect(toMinor(''), null);
    expect(toMinor('19.999'), null);
    expect(fromMinor(500), '5');
    expect(fromMinor(890), '8.90');
  });

  test('offer response parses and goes back out as a request body', () {
    final offer = Offer.fromJson({
      'id': 'a', 'name': 'Summer', 'trigger': 'code', 'benefit': 'fixed_off', 'value': 500,
      'applies_to': 'cart', 'min_spend_minor': 1000, 'ends_at': 1795784417,
      'targets': [{'type': 'category', 'id': 99}],
      'schedules': [{'day': 1, 'start': '17:00', 'end': '19:00'}],
      'dates': [{'date': '2026-12-24', 'mode': 'exclude'}],
    });
    expect(offer.summary, '€5.00 off whole cart');
    final body = offer.toJson();
    expect(body['min_spend_minor'], 1000);
    expect(DateTime.parse(body['ends_at']).millisecondsSinceEpoch, 1795784417000);
    expect(body['targets'], [{'type': 'category', 'id': 99, 'exclude': false, 'role': 'buy'}]);
    expect(body['dates'], [{'date': '2026-12-24', 'mode': 'exclude'}]);
    expect(body.containsKey('id'), false);
  });
}
