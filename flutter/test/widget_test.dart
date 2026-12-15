// Basic smoke test for Drive Guard.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drive_guard_ai/main.dart';

void main() {
  testWidgets('Drive Guard app starts successfully', (WidgetTester tester) async {
    await tester.pumpWidget(const DriveGuardApp());
    await tester.pump(const Duration(milliseconds: 500));
    // Dispose the splash so its timers are cancelled before the test ends.
    await tester.pumpWidget(const SizedBox());
  });
}
