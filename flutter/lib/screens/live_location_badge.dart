import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../l10n/tr.dart';

class _GeoPoint {
  const _GeoPoint(this.lat, this.lng);

  final double lat;
  final double lng;
}

class LiveLocationBadge extends StatefulWidget {
  const LiveLocationBadge({
    super.key,
    this.size = 84,
  });

  final double size;

  @override
  State<LiveLocationBadge> createState() => _LiveLocationBadgeState();
}

class _LiveLocationBadgeState extends State<LiveLocationBadge> {
  StreamSubscription<Position>? _positionSub;
  final List<_GeoPoint> _routePoints = [];
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _startTracking();
  }

  void _addPoint(Position pos) {
    if (!mounted) return;
    final current = _GeoPoint(pos.latitude, pos.longitude);

    if (_routePoints.isNotEmpty) {
      final last = _routePoints.last;
      if (last.lat == current.lat && last.lng == current.lng) return;
    }

    setState(() {
      _hasError = false;
      _routePoints.add(current);
    });
  }

  Future<void> _startTracking() async {
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null && mounted && _routePoints.isEmpty) {
        _addPoint(lastKnown);
      }
    } catch (_) {}

    final stream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 2,
      ),
    );

    _positionSub = stream.listen(
      _addPoint,
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _hasError = true;
        });
      },
    );
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const radius = 12.0;
    final statusText = _hasError
        ? tr('NO GPS')
        : (_routePoints.isEmpty ? 'GPS...' : 'GPS');

    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            CustomPaint(
              size: Size(widget.size, widget.size),
              painter: _RouteTrailPainter(
                points: List<_GeoPoint>.unmodifiable(_routePoints),
                hasError: _hasError,
              ),
            ),
            Positioned(
              top: 6,
              left: 7,
              child: Text(
                statusText,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteTrailPainter extends CustomPainter {
  _RouteTrailPainter({
    required this.points,
    required this.hasError,
  });

  final List<_GeoPoint> points;
  final bool hasError;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 0.8;

    const step = 21.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (hasError || points.isEmpty) {
      _drawCenterDot(canvas, size, Colors.white70);
      return;
    }

    if (points.length == 1) {
      _drawCenterDot(canvas, size, Colors.white);
      return;
    }

    double minLat = points.first.lat;
    double maxLat = points.first.lat;
    double minLng = points.first.lng;
    double maxLng = points.first.lng;

    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }

    final meanLatRad = ((minLat + maxLat) * 0.5) * (math.pi / 180.0);
    final lngScale = math.cos(meanLatRad).abs().clamp(0.2, 1.0);

    final spanLat = (maxLat - minLat).abs();
    final spanLng = ((maxLng - minLng) * lngScale).abs();
    final maxSpan = math.max(spanLat, spanLng);

    const pad = 14.0;
    final drawW = math.max(1.0, size.width - pad * 2);
    final drawH = math.max(1.0, size.height - pad * 2);

    final path = Path();
    Offset? firstOffset;
    Offset? lastOffset;

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final normX = maxSpan < 1e-7
          ? 0.5
          : (((p.lng - minLng) * lngScale) / maxSpan).clamp(0.0, 1.0);
      final normY = maxSpan < 1e-7
          ? 0.5
          : ((maxLat - p.lat) / maxSpan).clamp(0.0, 1.0);

      final routeW = maxSpan < 1e-7 ? 0.0 : (spanLng / maxSpan) * drawW;
      final routeH = maxSpan < 1e-7 ? 0.0 : (spanLat / maxSpan) * drawH;

      final dx = pad + (drawW - routeW) * 0.5 + normX * routeW;
      final dy = pad + (drawH - routeH) * 0.5 + normY * routeH;
      final pt = Offset(dx, dy);

      if (i == 0) {
        firstOffset = pt;
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
      lastOffset = pt;
    }

    final routePaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawPath(path, routePaint);

    if (firstOffset != null) {
      canvas.drawCircle(
        firstOffset,
        3.0,
        Paint()..color = Colors.white70,
      );
    }

    if (lastOffset != null) {
      canvas.drawCircle(
        lastOffset,
        5.5,
        Paint()..color = Colors.white.withValues(alpha: 0.30),
      );
      canvas.drawCircle(
        lastOffset,
        3.5,
        Paint()..color = Colors.white,
      );
    }
  }

  void _drawCenterDot(Canvas canvas, Size size, Color color) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, 6.5, Paint()..color = color.withValues(alpha: 0.25));
    canvas.drawCircle(center, 3.8, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RouteTrailPainter oldDelegate) {
    return oldDelegate.points.length != points.length ||
        oldDelegate.hasError != hasError;
  }
}