import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:noemt_video/l10n/app_strings.dart';

void main() {
  test('EN, DE and RU strings define the same keys and placeholders', () {
    expect(AppStrings.deStrings.keys.toSet(), AppStrings.enStrings.keys.toSet());
    expect(AppStrings.ruStrings.keys.toSet(), AppStrings.enStrings.keys.toSet());
    final placeholder = RegExp(r'\{(\w+)\}');
    for (final key in AppStrings.enStrings.keys) {
      Set<String?> names(String s) => placeholder.allMatches(s).map((m) => m[1]).toSet();
      expect(
        names(AppStrings.ruStrings[key]!),
        names(AppStrings.enStrings[key]!),
        reason: 'Russian placeholders of "$key"',
      );
      expect(
        names(AppStrings.deStrings[key]!),
        names(AppStrings.enStrings[key]!),
        reason: 'placeholders of "$key"',
      );
    }
  });

  test('language follows the account and falls back to English', () {
    expect(AppStrings.normalizeLang('ru-RU'), 'ru');
    expect(AppStrings.forLanguage('ru').tr('quality_auto'), 'Автоматически');
    expect(AppStrings.normalizeLang('de-DE'), 'de');
    expect(AppStrings.normalizeLang('EN'), 'en');
    expect(AppStrings.forLanguage('de').tr('retry'), isNot('retry'));
  });

  test('every literal tr() key used in lib/ exists in all languages', () {
    final used = <String>{};
    final call = RegExp(r"\btr\(\s*'([a-z0-9_]+)'");
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      used.addAll(call.allMatches(f.readAsStringSync()).map((m) => m[1]!));
    }
    expect(used, isNotEmpty);
    final missing = used.where((k) => !AppStrings.enStrings.containsKey(k)).toList()..sort();
    expect(missing, isEmpty, reason: 'keys used in code but missing in app_strings.dart');
  });
}
