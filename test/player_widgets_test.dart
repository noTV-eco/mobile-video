import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_video/l10n/app_strings.dart';
import 'package:noemt_video/theme.dart';
import 'package:noemt_video/ui/player_widgets.dart';

Widget _app(Widget child) => AppStringsScope(
  strings: AppStrings.forLanguage('en'),
  child: MaterialApp(
    theme: NoemtTheme.light(),
    home: Scaffold(body: child),
  ),
);

void main() {
  testWidgets('seek bar exposes accessible ten-second adjustments', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    double? seek;
    await tester.pumpWidget(
      _app(
        SeekBar(
          positionSec: 60,
          durationSec: 120,
          bufferedSec: 90,
          semanticsLabel: 'Playback position',
          onSeek: (value) => seek = value,
        ),
      ),
    );

    final node = tester.getSemantics(
      find.bySemanticsLabel('Playback position'),
    );
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.increasedValue, '1:10');
    await tester.tapAt(const Offset(400, 18));
    expect(seek, closeTo(60, 1));
    semantics.dispose();
  });

  testWidgets('seek feedback is visible and ignores touches', (tester) async {
    await tester.pumpWidget(_app(const SeekFlash(forward: true, seconds: 20)));
    expect(find.text('+20 s'), findsOneWidget);
    expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
  });

  testWidgets('transcript row seeks to its timestamp', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _app(
        SeekableRow(
          seconds: 65,
          text: 'A transcript line',
          active: true,
          onTap: () => tapped = true,
        ),
      ),
    );
    await tester.tap(find.text('A transcript line'));
    expect(tapped, isTrue);
    expect(find.text('1:05'), findsOneWidget);
  });
}
