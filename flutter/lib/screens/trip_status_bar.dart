import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../theme/app_colors.dart';

class TripCameraAndGpsRow extends StatelessWidget {
  const TripCameraAndGpsRow({
    super.key,
    this.cameraStatusText = '',
  });

  final String cameraStatusText;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Row(
          children: [
            SvgPicture.asset(
              'assets/icons/ic_map_pin.svg',
              width: 14,
              height: 14,
              colorFilter: const ColorFilter.mode(
                AppColorsDark.textOnSafe,
                BlendMode.srcIn,
              ),
            ),
            const SizedBox(width: 4),
            const Text(
              'GPS',
              style: TextStyle(
                color: AppColorsDark.textOnSafe,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ],
    );
  }
}