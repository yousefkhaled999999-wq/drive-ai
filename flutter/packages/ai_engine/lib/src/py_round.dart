// Python number formatting, so reason texts, event times and profile values
// come out exactly like the Python code (the golden test compares them).
//
// toStringAsFixed already rounds the exact binary value correctly. The only
// difference is an exact tie (like 0.125 to 2 digits): Python rounds it to
// the even digit (0.12), Dart rounds it up (0.13).

/// Python's f'{x:.{digits}f}'.
String pyFixed(double x, int digits) {
  if (!x.isFinite) return x.toString();
  final exact = x.abs().toStringAsFixed(20);
  final dot = exact.indexOf('.');
  final rest = exact.substring(dot + 1 + digits);
  final isTie = rest[0] == '5' && rest.substring(1).replaceAll('0', '').isEmpty;
  if (!isTie) return x.toStringAsFixed(digits);

  // Exact tie: round down if the last kept digit is even, else up.
  final kept = digits == 0 ? exact.substring(0, dot) : exact.substring(0, dot + 1 + digits);
  final lastDigit = int.parse(kept[kept.length - 1]);
  String abs;
  if (lastDigit.isEven) {
    abs = kept;
  } else {
    // Adding a bit more than half a step makes toStringAsFixed round up.
    abs = (x.abs() + 0.6 * _step(digits)).toStringAsFixed(digits);
  }
  return x < 0 ? '-$abs' : abs; // Python keeps the sign: -0.05 -> '-0.0'
}

/// Python's round(x, digits).
double pyRound(double x, int digits) => double.parse(pyFixed(x, digits));

double _step(int digits) {
  var s = 1.0;
  for (var i = 0; i < digits; i++) {
    s /= 10;
  }
  return s;
}
