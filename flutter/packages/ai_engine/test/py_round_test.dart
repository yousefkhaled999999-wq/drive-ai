// Python number formatting (the reason texts and event values must match).
import 'package:ai_engine/src/calibrator.dart' show median;
import 'package:ai_engine/src/py_round.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("exact ties go to the even digit, like Python's round()", () {
    expect(pyRound(0.125, 2), 0.12);
    expect(pyRound(0.375, 2), 0.38);
    expect(pyRound(2.5, 0), 2.0);
    expect(pyRound(3.5, 0), 4.0);
    expect(pyRound(-0.125, 2), -0.12);
  });

  test("not a tie in binary: same as Python (round(2.675, 2) == 2.67)", () {
    expect(pyRound(2.675, 2), 2.67);
    expect(pyRound(1.005, 2), 1.0);
    expect(pyRound(3.14159, 4), 3.1416);
  });

  test("f'{x:.1f}' and f'{x:.0%}' texts", () {
    expect(pyFixed(2.25, 1), '2.2');
    expect(pyFixed(2.35, 1), '2.4'); // 2.35 is a bit above 2.35 in binary
    expect(pyFixed(30.5, 0), '30');
    expect(pyFixed(31.5, 0), '32');
    expect(pyFixed(0.0, 1), '0.0');
  });

  test("median like Python's statistics.median", () {
    expect(median([3, 1, 2]), 2);
    expect(median([4, 1, 3, 2]), 2.5);
  });
}
