// Arabic: every text the app passes to tr() has a translation, and the
// translations keep their {placeholders}.

import 'dart:io';

import 'package:ai_engine/ai_engine.dart' show allPositionHints;
import 'package:drive_guard_ai/l10n/ar.dart';
import 'package:drive_guard_ai/l10n/tr.dart';
import 'package:flutter_test/flutter_test.dart';

/// The literal texts inside tr('...') / tr("...") across lib/.
Set<String> _textsInCode() {
  final call = RegExp(r'''\btr\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")''');
  final texts = <String>{};
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    for (final m in call.allMatches(file.readAsStringSync())) {
      texts.add((m.group(1) ?? m.group(2)!)
          .replaceAll(r"\'", "'")
          .replaceAll(r'\n', '\n'));
    }
  }
  return texts;
}

Set<String> _placeholders(String s) =>
    RegExp(r'\{(\w+)\}').allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  tearDown(() => AppLanguage.code.value = 'en');

  test('every text in tr() has an Arabic translation', () {
    final texts = _textsInCode();
    expect(texts.length, greaterThan(150));
    final missing = texts.where((t) => !arabic.containsKey(t)).toList();
    expect(missing, isEmpty);
  });

  test('every calibration hint of the AI engine has an Arabic translation', () {
    // The screen shows them with tr(hint), so they are not tr('...') literals.
    final missing = allPositionHints.where((h) => !arabic.containsKey(h)).toList();
    expect(missing, isEmpty);
  });

  test('translations keep the same placeholders', () {
    final broken = arabic.entries
        .where((e) => !setEquals(_placeholders(e.key), _placeholders(e.value)))
        .map((e) => e.key)
        .toList();
    expect(broken, isEmpty);
  });

  test('tr switches with the language and fills placeholders', () {
    expect(tr('Start trip'), 'Start trip');
    expect(tr('{n} km', {'n': 3.5}), '3.5 km');

    AppLanguage.code.value = 'ar';
    expect(tr('Start trip'), 'ابدأ الرحلة');
    expect(tr('{n} km', {'n': 3.5}), '3.5 كم');
    expect(tr('Not in the list'), 'Not in the list'); // falls back to English
  });
}

bool setEquals(Set<String> a, Set<String> b) => a.length == b.length && a.containsAll(b);
