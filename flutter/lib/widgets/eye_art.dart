import 'package:flutter/material.dart';

/// The Drive Guard eye (eye outline + driver with blue glasses), cut out of
/// the onboarding art so it can be used on its own (Splash, Onboarding 1).
///
/// [layer] picks what to draw:
/// - [EyeLayer.full]: the art as designed (white eye, blue glasses).
/// - [EyeLayer.asleep]: the whole eye dimmed to grey #3D3D3D, glasses off.
/// - [EyeLayer.lens]: only the blue glasses (for the glow / flicker).
enum EyeLayer { full, asleep, lens }

class EyeArt extends StatelessWidget {
  const EyeArt({super.key, required this.width, this.layer = EyeLayer.full});

  final double width;
  final EyeLayer layer;

  // The eye's box inside the 1080 x 1080 onboarding art.
  static const _l = 240.0, _t = 350.0, _w = 600.0, _h = 380.0;
  static const aspect = _h / _w;

  static const _asleep = ColorFilter.matrix(<double>[
    0.24, 0, 0, 0, 0, //
    0, 0.24, 0, 0, 0, //
    0, 0, 0.24, 0, 0, //
    0, 0, 0, 1, 0, //
  ]);

  // Keeps only blue pixels: alpha = 2 * (B - R), colour = #00BFFF.
  static const _lensOnly = ColorFilter.matrix(<double>[
    0, 0, 0, 0, 0, //
    0, 0, 0, 0, 191, //
    0, 0, 0, 0, 255, //
    -2, 0, 2, 0, 0, //
  ]);

  @override
  Widget build(BuildContext context) {
    final k = width / _w;
    Widget art = Image.asset(
      'assets/images/onboarding_watch@3x.png',
      width: 1080 * k,
      height: 1080 * k,
      filterQuality: FilterQuality.medium,
    );
    if (layer == EyeLayer.asleep) art = ColorFiltered(colorFilter: _asleep, child: art);
    if (layer == EyeLayer.lens) art = ColorFiltered(colorFilter: _lensOnly, child: art);
    return SizedBox(
      width: width,
      height: _h * k,
      child: ClipPath(
        clipper: EyeClipper(),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: -_l * k,
              top: -_t * k,
              width: 1080 * k,
              height: 1080 * k,
              child: art,
            ),
          ],
        ),
      ),
    );
  }
}

/// Almond (eye) shape: two curves meeting at the left and right corners.
class EyeClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    return Path()
      ..moveTo(0, h / 2)
      ..quadraticBezierTo(w / 2, -h * 0.52, w, h / 2)
      ..quadraticBezierTo(w / 2, h * 1.52, 0, h / 2)
      ..close();
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}
