import 'package:flutter/widgets.dart';

/// Mirrors [child] in right-to-left languages, for drawings that point a
/// way (back / forward chevrons). Material icons do this themselves; SVGs
/// don't.
class FlipInRtl extends StatelessWidget {
  const FlipInRtl({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Transform.flip(
      flipX: Directionality.of(context) == TextDirection.rtl,
      child: child,
    );
  }
}
