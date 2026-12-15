// Head pose without OpenCV (ON_DEVICE_ENGINE.md part 4).
//
// Python: cv2.solvePnP(SOLVEPNP_ITERATIVE) + cv2.Rodrigues +
// cv2.decomposeProjectionMatrix, then normalize_angle. Here:
//   1. The same DLT first guess as OpenCV, then Levenberg-Marquardt on the
//      reprojection error of the 6 points, with the same camera (focal =
//      frame width, center in the middle, no distortion). That is what
//      SOLVEPNP_ITERATIVE does.
//   2. Rodrigues -> rotation matrix -> Euler angles with the same Givens
//      steps as OpenCV's RQDecomp3x3 (used by decomposeProjectionMatrix).
// test/head_pose_test.dart checks the angles against OpenCV (< 0.5 deg).
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'measurements.dart';

/// Generic 3D face (mm) in the SAME axes as the image: x right, y DOWN,
/// z away from the camera. Same order as [poseIds].
const List<List<double>> modelPoints3d = [
  [0.0, 0.0, 0.0], // nose tip
  [0.0, 63.6, 12.5], // chin
  [-43.3, -32.7, 26.0], // left eye corner
  [43.3, -32.7, 26.0], // right eye corner
  [-28.9, 28.9, 24.1], // left mouth corner
  [28.9, 28.9, 24.1], // right mouth corner
];

/// Degrees, each in [-90, 90]. With headDownSign = +1, a bigger pitch means
/// the head is lower.
class HeadPose {
  const HeadPose(this.pitch, this.yaw, this.roll);
  final double pitch, yaw, roll;

  @override
  String toString() => 'HeadPose(pitch: ${pitch.toStringAsFixed(2)}, '
      'yaw: ${yaw.toStringAsFixed(2)}, roll: ${roll.toStringAsFixed(2)})';
}

/// Head pose from all 468 face points (pixels).
HeadPose? headPoseOf(List<Offset> landmarks, int frameW, int frameH) =>
    estimateHeadPose(pickPoints(landmarks, poseIds), frameW, frameH);

/// [imagePoints] = 6 pixel points in [poseIds] order.
/// Returns null when no pose fits (Python: solvePnP failed).
HeadPose? estimateHeadPose(List<Offset> imagePoints, int frameW, int frameH) {
  final rvec = solvePnP(imagePoints, frameW.toDouble(), frameH.toDouble());
  if (rvec == null) return null;
  final e = rotationToEuler(rodrigues(rvec));
  return HeadPose(normalizeAngle(e[0]), normalizeAngle(e[1]), normalizeAngle(e[2]));
}

// ---------------------------------------------------------------------------
// solvePnP (Levenberg-Marquardt)
// ---------------------------------------------------------------------------

/// Rotation vector (Rodrigues) of the face, or null if no pose fits.
/// Also returns the translation through [translationOut] when given.
///
/// Same steps as OpenCV's SOLVEPNP_ITERATIVE for 6 non-planar points
/// (cvFindExtrinsicCameraParams2): a DLT first guess, then
/// Levenberg-Marquardt on the reprojection error.
///
/// Like OpenCV, the DLT guess may put the face BEHIND the camera (t.z < 0):
/// that "mirror" pose projects to almost the same points, and after
/// normalizeAngle its angles are close to the real ones. With noisy points
/// OpenCV lands there often, so we keep it too, to give the same angles.
List<double>? solvePnP(List<Offset> imagePoints, double frameW, double frameH,
    {List<double>? translationOut}) {
  assert(imagePoints.length == modelPoints3d.length);
  final f = frameW, cx = frameW / 2, cy = frameH / 2;

  final start = _dltGuess(imagePoints, f, cx, cy);
  if (start == null) return null;
  final best = _levenbergMarquardt(start, imagePoints, f, cx, cy);
  if (best == null || best.any((v) => !v.isFinite)) return null;
  if (translationOut != null) {
    translationOut
      ..clear()
      ..addAll(best.sublist(3));
  }
  return best.sublist(0, 3);
}

/// OpenCV's DLT first guess for non-planar points: [rx, ry, rz, tx, ty, tz].
List<double>? _dltGuess(List<Offset> img, double f, double cx, double cy) {
  final n = img.length;
  // L: 2n x 12. Rows: [M 1 0 0 0 0 x*M x] and [0 0 0 0 M 1 y*M y], x = -u_norm.
  final ll = List.generate(12, (_) => List<double>.filled(12, 0));
  for (var i = 0; i < n; i++) {
    final m = modelPoints3d[i];
    final x = -(img[i].dx - cx) / f, y = -(img[i].dy - cy) / f;
    final r1 = [m[0], m[1], m[2], 1.0, 0.0, 0.0, 0.0, 0.0, x * m[0], x * m[1], x * m[2], x];
    final r2 = [0.0, 0.0, 0.0, 0.0, m[0], m[1], m[2], 1.0, y * m[0], y * m[1], y * m[2], y];
    for (final r in [r1, r2]) {
      for (var a = 0; a < 12; a++) {
        if (r[a] == 0) continue;
        for (var b = 0; b < 12; b++) {
          ll[a][b] += r[a] * r[b];
        }
      }
    }
  }
  // The eigenvector of the smallest eigenvalue = last row of V^T in OpenCV.
  final (values, vectors) = _jacobiEigen(ll);
  var k = 0;
  for (var i = 1; i < 12; i++) {
    if (values[i] < values[k]) k = i;
  }
  final v = [for (var i = 0; i < 12; i++) vectors[i][k]];
  var rr = [
    [v[0], v[1], v[2]],
    [v[4], v[5], v[6]],
    [v[8], v[9], v[10]],
  ];
  var tt = [v[3], v[7], v[11]];
  if (_det3(rr) < 0) {
    rr = [for (final row in rr) [for (final e in row) -e]];
    tt = [for (final e in tt) -e];
  }
  var sc = 0.0;
  for (final row in rr) {
    for (final e in row) {
      sc += e * e;
    }
  }
  sc = math.sqrt(sc);
  if (sc <= 2.220446049250313e-16) return null;
  final rot = _nearestRotation(rr);
  if (rot == null) return null;
  final scale = math.sqrt(3.0) / sc; // |R| (Frobenius) / |RR|
  final r = rodriguesInverse(rot);
  return [r[0], r[1], r[2], tt[0] * scale, tt[1] * scale, tt[2] * scale];
}

double _det3(List<List<double>> m) =>
    m[0][0] * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) -
    m[0][1] * (m[1][0] * m[2][2] - m[1][2] * m[2][0]) +
    m[0][2] * (m[1][0] * m[2][1] - m[1][1] * m[2][0]);

/// U * V^T of the SVD of [a] (the closest orthogonal matrix), row-major 9.
List<double>? _nearestRotation(List<List<double>> a) {
  // a^T a = V S^2 V^T  ->  U V^T = a V S^-1 V^T
  final ata = [
    for (var i = 0; i < 3; i++)
      [for (var j = 0; j < 3; j++) a[0][i] * a[0][j] + a[1][i] * a[1][j] + a[2][i] * a[2][j]]
  ];
  final (s2, vm) = _jacobiEigen(ata);
  final inv = List.generate(3, (_) => List<double>.filled(3, 0));
  for (var k = 0; k < 3; k++) {
    if (s2[k] <= 1e-300) return null;
    final w = 1 / math.sqrt(s2[k]);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 3; j++) {
        inv[i][j] += vm[i][k] * w * vm[j][k];
      }
    }
  }
  return [
    for (var i = 0; i < 3; i++)
      for (var j = 0; j < 3; j++)
        a[i][0] * inv[0][j] + a[i][1] * inv[1][j] + a[i][2] * inv[2][j]
  ];
}

/// Eigenvalues and eigenvectors (as COLUMNS) of a symmetric matrix.
(List<double>, List<List<double>>) _jacobiEigen(List<List<double>> input) {
  final n = input.length;
  final a = [for (final row in input) List<double>.of(row)];
  final v = List.generate(n, (i) => List<double>.generate(n, (j) => i == j ? 1.0 : 0.0));
  for (var sweep = 0; sweep < 100; sweep++) {
    var off = 0.0;
    for (var p = 0; p < n; p++) {
      for (var q = p + 1; q < n; q++) {
        off += a[p][q] * a[p][q];
      }
    }
    if (off < 1e-300) break;
    for (var p = 0; p < n; p++) {
      for (var q = p + 1; q < n; q++) {
        if (a[p][q].abs() < 1e-300) continue;
        final theta = (a[q][q] - a[p][p]) / (2 * a[p][q]);
        final t = (theta >= 0 ? 1.0 : -1.0) / (theta.abs() + math.sqrt(theta * theta + 1));
        final c = 1 / math.sqrt(t * t + 1), s = t * c;
        for (var k = 0; k < n; k++) {
          final akp = a[k][p], akq = a[k][q];
          a[k][p] = c * akp - s * akq;
          a[k][q] = s * akp + c * akq;
        }
        for (var k = 0; k < n; k++) {
          final apk = a[p][k], aqk = a[q][k];
          a[p][k] = c * apk - s * aqk;
          a[q][k] = s * apk + c * aqk;
        }
        for (var k = 0; k < n; k++) {
          final vkp = v[k][p], vkq = v[k][q];
          v[k][p] = c * vkp - s * vkq;
          v[k][q] = s * vkp + c * vkq;
        }
      }
    }
  }
  return ([for (var i = 0; i < n; i++) a[i][i]], v);
}

List<double>? _levenbergMarquardt(
    List<double> p, List<Offset> img, double f, double cx, double cy) {
  var params = List<double>.of(p);
  var res = _residuals(params, img, f, cx, cy);
  if (res == null) return null;
  var err = _sumSquares(res);
  var lambda = 1e-3;

  for (var iter = 0; iter < 200; iter++) {
    final jac = _jacobian(params, img, f, cx, cy);
    if (jac == null) return null;
    // Normal equations: (J^T J + lambda * diag(J^T J)) dp = -J^T r
    final jtj = List.generate(6, (_) => List<double>.filled(6, 0));
    final jtr = List<double>.filled(6, 0);
    final r = res!;
    for (var k = 0; k < r.length; k++) {
      for (var a = 0; a < 6; a++) {
        jtr[a] += jac[k][a] * r[k];
        for (var b = a; b < 6; b++) {
          jtj[a][b] += jac[k][a] * jac[k][b];
        }
      }
    }
    for (var a = 0; a < 6; a++) {
      for (var b = 0; b < a; b++) {
        jtj[a][b] = jtj[b][a];
      }
    }

    var improved = false;
    for (var tries = 0; tries < 20; tries++) {
      final m = [for (final row in jtj) List<double>.of(row)];
      for (var a = 0; a < 6; a++) {
        m[a][a] += lambda * (jtj[a][a] > 1e-12 ? jtj[a][a] : 1e-12);
      }
      final dp = _solve(m, [for (final v in jtr) -v]);
      if (dp == null) {
        lambda *= 10;
        continue;
      }
      final next = [for (var a = 0; a < 6; a++) params[a] + dp[a]];
      final nextRes = _residuals(next, img, f, cx, cy);
      final nextErr = nextRes == null ? double.infinity : _sumSquares(nextRes);
      if (nextErr < err) {
        final step = dp.fold<double>(0, (s, v) => s + v * v);
        params = next;
        res = nextRes;
        final gain = err - nextErr;
        err = nextErr;
        lambda = math.max(lambda / 10, 1e-12);
        improved = true;
        if (step < 1e-20 || gain < 1e-14 * (1 + err)) return params;
        break;
      }
      lambda *= 10;
    }
    if (!improved) break; // no step makes it better: we are at the minimum
  }
  return params;
}

/// Reprojection errors (u, v for each point), or null if a point is on the
/// camera plane (z = 0).
List<double>? _residuals(
    List<double> p, List<Offset> img, double f, double cx, double cy) {
  final r = rodrigues([p[0], p[1], p[2]]);
  final out = <double>[];
  for (var i = 0; i < modelPoints3d.length; i++) {
    final m = modelPoints3d[i];
    final x = r[0] * m[0] + r[1] * m[1] + r[2] * m[2] + p[3];
    final y = r[3] * m[0] + r[4] * m[1] + r[5] * m[2] + p[4];
    final z = r[6] * m[0] + r[7] * m[1] + r[8] * m[2] + p[5];
    if (z.abs() <= 1e-9) return null;
    out
      ..add(f * x / z + cx - img[i].dx)
      ..add(f * y / z + cy - img[i].dy);
  }
  return out;
}

List<List<double>>? _jacobian(
    List<double> p, List<Offset> img, double f, double cx, double cy) {
  final cols = <List<double>>[];
  for (var a = 0; a < 6; a++) {
    final h = a < 3 ? 1e-7 : 1e-5 * math.max(1.0, p[a].abs());
    final plus = List<double>.of(p)..[a] += h;
    final minus = List<double>.of(p)..[a] -= h;
    final rp = _residuals(plus, img, f, cx, cy);
    final rm = _residuals(minus, img, f, cx, cy);
    if (rp == null || rm == null) return null;
    cols.add([for (var k = 0; k < rp.length; k++) (rp[k] - rm[k]) / (2 * h)]);
  }
  final rows = cols[0].length;
  return [
    for (var k = 0; k < rows; k++) [for (var a = 0; a < 6; a++) cols[a][k]]
  ];
}

double _sumSquares(List<double>? v) =>
    v == null ? double.infinity : v.fold(0.0, (s, x) => s + x * x);

/// Gaussian elimination with partial pivoting. null if singular.
List<double>? _solve(List<List<double>> a, List<double> b) {
  final n = b.length;
  for (var col = 0; col < n; col++) {
    var pivot = col;
    for (var r = col + 1; r < n; r++) {
      if (a[r][col].abs() > a[pivot][col].abs()) pivot = r;
    }
    if (a[pivot][col].abs() < 1e-300) return null;
    if (pivot != col) {
      final tmp = a[pivot];
      a[pivot] = a[col];
      a[col] = tmp;
      final tb = b[pivot];
      b[pivot] = b[col];
      b[col] = tb;
    }
    for (var r = col + 1; r < n; r++) {
      final factor = a[r][col] / a[col][col];
      if (factor == 0) continue;
      for (var c = col; c < n; c++) {
        a[r][c] -= factor * a[col][c];
      }
      b[r] -= factor * b[col];
    }
  }
  final x = List<double>.filled(n, 0);
  for (var r = n - 1; r >= 0; r--) {
    var s = b[r];
    for (var c = r + 1; c < n; c++) {
      s -= a[r][c] * x[c];
    }
    x[r] = s / a[r][r];
  }
  return x;
}

// ---------------------------------------------------------------------------
// Rotations
// ---------------------------------------------------------------------------

/// Rotation vector -> 3x3 rotation matrix (row-major, 9 values). cv2.Rodrigues.
List<double> rodrigues(List<double> rvec) {
  final theta =
      math.sqrt(rvec[0] * rvec[0] + rvec[1] * rvec[1] + rvec[2] * rvec[2]);
  if (theta < 1e-12) {
    return [1, -rvec[2], rvec[1], rvec[2], 1, -rvec[0], -rvec[1], rvec[0], 1];
  }
  final kx = rvec[0] / theta, ky = rvec[1] / theta, kz = rvec[2] / theta;
  final c = math.cos(theta), s = math.sin(theta), v = 1 - c;
  return [
    c + kx * kx * v, kx * ky * v - kz * s, kx * kz * v + ky * s, //
    ky * kx * v + kz * s, c + ky * ky * v, ky * kz * v - kx * s, //
    kz * kx * v - ky * s, kz * ky * v + kx * s, c + kz * kz * v,
  ];
}

/// 3x3 rotation matrix (row-major) -> rotation vector. cv2.Rodrigues.
List<double> rodriguesInverse(List<double> r) {
  final rx = r[7] - r[5], ry = r[2] - r[6], rz = r[3] - r[1];
  final s = math.sqrt((rx * rx + ry * ry + rz * rz) * 0.25);
  final c = ((r[0] + r[4] + r[8] - 1) * 0.5).clamp(-1.0, 1.0);
  final theta = math.acos(c);
  if (s < 1e-5) {
    if (c > 0) return [0, 0, 0];
    // theta = pi: the axis comes from the diagonal.
    var x = math.sqrt(math.max((r[0] + 1) * 0.5, 0.0));
    var y = math.sqrt(math.max((r[4] + 1) * 0.5, 0.0)) * (r[1] < 0 ? -1 : 1);
    var z = math.sqrt(math.max((r[8] + 1) * 0.5, 0.0)) * (r[2] < 0 ? -1 : 1);
    if (x.abs() < y.abs() && x.abs() < z.abs() && (r[5] > 0) != (y * z > 0)) {
      z = -z;
    }
    final len = math.sqrt(x * x + y * y + z * z);
    x *= theta / len;
    y *= theta / len;
    z *= theta / len;
    return [x, y, z];
  }
  final k = theta / (2 * s);
  return [rx * k, ry * k, rz * k];
}

/// Euler angles in degrees [x, y, z] of a rotation matrix (row-major),
/// exactly like cv2.decomposeProjectionMatrix(hconcat(R, 0))[6], which runs
/// OpenCV's RQDecomp3x3. Python reads them as pitch, yaw, roll.
List<double> rotationToEuler(List<double> rot) {
  const eps = 2.220446049250313e-16; // DBL_EPSILON
  final m = [
    [rot[0], rot[1], rot[2]],
    [rot[3], rot[4], rot[5]],
    [rot[6], rot[7], rot[8]],
  ];

  // Givens rotation for the x axis.
  var s = m[2][1], c = m[2][2];
  var z = 1 / math.sqrt(c * c + s * s + eps);
  c *= z;
  s *= z;
  final qx = [
    [1.0, 0.0, 0.0],
    [0.0, c, s],
    [0.0, -s, c],
  ];
  final r1 = _matMul(m, qx);

  // Givens rotation for the y axis.
  s = -r1[2][0];
  c = r1[2][2];
  z = 1 / math.sqrt(c * c + s * s + eps);
  c *= z;
  s *= z;
  final qy = [
    [c, 0.0, -s],
    [0.0, 1.0, 0.0],
    [s, 0.0, c],
  ];
  final m2 = _matMul(r1, qy);

  // Givens rotation for the z axis.
  s = m2[1][0];
  c = m2[1][1];
  z = 1 / math.sqrt(c * c + s * s + eps);
  c *= z;
  s *= z;
  final qz = [
    [c, s, 0.0],
    [-s, c, 0.0],
    [0.0, 0.0, 1.0],
  ];
  final r3 = _matMul(m2, qz);

  // Same ambiguity fix as OpenCV: the first two diagonal entries positive.
  if (r3[0][0] < 0) {
    if (r3[1][1] < 0) {
      qz[0][0] *= -1;
      qz[0][1] *= -1;
      qz[1][0] *= -1;
      qz[1][1] *= -1;
    } else {
      qz[0][0] *= -1;
      qz[0][1] *= -1;
      qz[2][0] *= -1;
      qz[2][1] *= -1;
    }
  } else if (r3[1][1] < 0) {
    qz[1][0] *= -1;
    qz[1][1] *= -1;
    qz[2][0] *= -1;
    qz[2][1] *= -1;
  }

  const toDeg = 180.0 / math.pi;
  double acosClamped(double v) => math.acos(v.clamp(-1.0, 1.0));
  return [
    acosClamped(qx[1][1]) * (qx[1][2] >= 0 ? 1 : -1) * toDeg,
    acosClamped(qy[0][0]) * (qy[2][0] >= 0 ? 1 : -1) * toDeg,
    acosClamped(qz[0][0]) * (qz[0][1] >= 0 ? 1 : -1) * toDeg,
  ];
}

List<List<double>> _matMul(List<List<double>> a, List<List<double>> b) => [
      for (var i = 0; i < 3; i++)
        [
          for (var j = 0; j < 3; j++)
            a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j]
        ]
    ];
