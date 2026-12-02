import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_receiver/utils/AppTranslations.dart';

void main() {
  test('every Offers and Goodshine key exists in all languages', () {
    final used = <String>{};
    final files = [
      ...Directory('lib/ui/Offers').listSync().whereType<File>(),
      ...Directory('lib/ui/Goodshine').listSync().whereType<File>(),
      File('lib/models/offers_model.dart'),
      File('lib/models/goodshine_model.dart'),
    ];
    for (final file in files) {
      final text = file.readAsStringSync();
      for (final m in RegExp(r"'([a-z0-9_]+)'(?:\.tr\b|\))").allMatches(text)) {
        if (m[0]!.endsWith('.tr') || m[0]!.endsWith('.trParams')) used.add(m[1]!);
      }
      for (final m in RegExp(r"(?:'([a-z0-9_]+)'\.trParams|tr\('([a-z0-9_]+)'\))").allMatches(text)) {
        used.add(m[1] ?? m[2]!);
      }
    }
    // Labels built from server values, e.g. 'vstatus_${offer.status}'.tr
    for (final entry in const {
      'vstatus': 'active paused archived empty expired voided pending paid issued failed abandoned',
      'vkind': 'shared single personal',
      'vaction': 'issued reserved redeemed released revoked',
      'vmethod': 'cash stripe paypal',
    }.entries) {
      used.addAll(entry.value.split(' ').map((v) => '${entry.key}_$v'));
    }
    // The same prefixes must be the ones used in the screens.
    for (final file in files) {
      expect(RegExp(r"'(status|kind|action|method)_\$").hasMatch(file.readAsStringSync()), false,
          reason: file.path);
    }
    expect(used.length, greaterThan(150));
    for (final language in AppTranslations().keys.entries) {
      expect(used.where((k) => !language.value.containsKey(k)), isEmpty, reason: language.key);
    }
  });
}
