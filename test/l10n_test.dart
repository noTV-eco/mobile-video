import 'package:flutter_test/flutter_test.dart';

import 'package:noemt_video/l10n/app_strings.dart';

void main() {
  test('EN and DE strings define the same keys and placeholders', () {
    expect(AppStrings.deStrings.keys.toSet(), AppStrings.enStrings.keys.toSet());
    final placeholder = RegExp(r'\{(\w+)\}');
    for (final key in AppStrings.enStrings.keys) {
      Set<String?> names(String s) => placeholder.allMatches(s).map((m) => m[1]).toSet();
      expect(
        names(AppStrings.deStrings[key]!),
        names(AppStrings.enStrings[key]!),
        reason: 'placeholders of "$key"',
      );
    }
  });

  test('language follows the account and falls back to English', () {
    expect(AppStrings.normalizeLang('de-DE'), 'de');
    expect(AppStrings.normalizeLang('EN'), 'en');
    expect(AppStrings.forLanguage('de').tr('retry'), isNot('retry'));
  });
}
