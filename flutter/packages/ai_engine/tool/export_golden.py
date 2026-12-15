"""
Golden values for the Dart tests: runs the REAL Python code (Step 6 + Step 7)
on input sequences and saves what it outputs, so test/golden_test.dart and
test/head_pose_test.dart can check that Dart gives the same answers.

Run (needs numpy + opencv-python, the same as the Python project):
    python tool/export_golden.py --python-dir <folder with step6_full_drowsiness.py>
or set DRIVE_GUARD_PY to that folder.

Writes:
    test/golden/drowsiness_golden.json   per-frame state, reason, timers + events
    test/golden/phone_golden.json        per-frame phone state + events
    test/golden/head_pose_golden.json    6 image points -> OpenCV pitch / yaw / roll

The inputs are random but seeded, so running it again gives the same files.
"""
import argparse
import contextlib
import io
import json
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "test", "golden")


def load_python(folder):
    sys.path.insert(0, os.path.abspath(folder))
    import step6_full_drowsiness as s6  # noqa: E402
    import step7_drive_guard as s7  # noqa: E402
    return s6, s7


# =============================================================================
# Drowsiness
# =============================================================================
def _r(x, digits):
    return None if x is None else round(x, digits)


# Inputs are rounded BEFORE Python sees them, so the JSON stays small and Dart
# reads back exactly the numbers Python used.
# A frame with a face: [t, ear, mar, pitch, roll, in_position (1/0)]
def frame(t, ear=0.30, mar=0.05, pitch=0.0, roll=0.0, in_position=True):
    return [round(t, 6), round(ear, 5), round(mar, 5), _r(pitch, 4), _r(roll, 4), int(in_position)]


# A frame without a face: [t]
def lost(t):
    return [round(t, 6)]


# The driver asks to calibrate again: ["recalibrate"]
RECALIBRATE = ["recalibrate"]


def fixed_fps(t, seconds, fps=30, **values):
    out = []
    for _ in range(int(round(seconds * fps))):
        out.append(frame(t, **values))
        t += 1.0 / fps
    return out, t


def lost_for(t, seconds, fps=30):
    out = []
    for _ in range(int(round(seconds * fps))):
        out.append(lost(t))
        t += 1.0 / fps
    return out, t


def scripted(steps, t=0.0, fps=30):
    """steps: list of (seconds, dict of values) or (seconds, "lost")."""
    frames = []
    for seconds, values in steps:
        if values == "lost":
            part, t = lost_for(t, seconds, fps)
        else:
            part, t = fixed_fps(t, seconds, fps, **values)
        frames += part
    return frames


def random_drive(rng, seconds, calibrate):
    """A messy drive: uneven frame times, lag, blinks, closures, head tilts in every
    direction, yawns, talking, face drop-outs. All rules get exercised."""
    frames = []
    t = rng.uniform(0, 1000)
    end = t + seconds
    base_ear = rng.uniform(0.24, 0.34)
    base_pitch = rng.uniform(-6, 6)
    base_roll = rng.uniform(-4, 4)

    def dt():
        return 0.3 if rng.random() < 0.01 else rng.uniform(0.025, 0.075)

    if calibrate:
        calib_end = t + 7.0
        while t < calib_end:
            in_pos = rng.random() > 0.15
            pitch = None if rng.random() < 0.05 else base_pitch + rng.gauss(0, 1)
            frames.append(frame(t, base_ear + rng.gauss(0, 0.01), 0.05, pitch,
                                None if pitch is None else base_roll + rng.gauss(0, 1), in_pos))
            t += dt()

    kinds = ["normal", "normal", "normal", "blink", "eyes", "eyes", "head_down", "head_back",
             "head_side", "head_mix", "yawn", "talk", "lost", "lost_short", "perclos"]
    while t < end:
        kind = rng.choice(kinds)
        length = {"normal": rng.uniform(2, 12), "blink": rng.uniform(0.08, 0.35),
                  "eyes": rng.uniform(0.5, 5), "head_down": rng.uniform(0.5, 6),
                  "head_back": rng.uniform(0.5, 6), "head_side": rng.uniform(0.5, 6),
                  "head_mix": rng.uniform(2, 7), "yawn": rng.uniform(0.5, 3.5),
                  "talk": rng.uniform(0.2, 1.5), "lost": rng.uniform(0.5, 8),
                  "lost_short": rng.uniform(0.05, 0.6), "perclos": rng.uniform(20, 70)}[kind]
        seg_end = t + length
        while t < seg_end and t < end:
            ear = base_ear + rng.gauss(0, 0.015)
            mar = abs(rng.gauss(0.05, 0.03))
            pitch = base_pitch + rng.gauss(0, 2)
            roll = base_roll + rng.gauss(0, 2)
            if rng.random() < 0.01:
                pitch = None
            if kind == "blink" or kind == "eyes":
                ear = rng.uniform(0.05, 0.15)
            elif kind == "head_down":
                pitch = base_pitch + 30 + rng.gauss(0, 3)
            elif kind == "head_back":
                pitch = base_pitch - 30 + rng.gauss(0, 3)
            elif kind == "head_side":
                roll = base_roll + rng.choice([-1, 1]) * (35 + rng.gauss(0, 3))
            elif kind == "head_mix":
                phase = (seg_end - t) / length
                if phase > 0.5:
                    roll = base_roll + 35
                else:
                    pitch = base_pitch - 30
            elif kind == "yawn":
                mar = rng.uniform(0.6, 0.9)
            elif kind == "talk":
                mar = rng.uniform(0.2, 0.7)
            elif kind == "perclos":
                # 1.2 s closed / 1.8 s open, on and off
                ear = rng.uniform(0.05, 0.12) if (t % 3.0) < 1.2 else ear
            if kind in ("lost", "lost_short"):
                frames.append(lost(t))
            else:
                frames.append(frame(t, ear, mar, pitch, None if pitch is None else roll))
            t += dt()
    if rng.random() < 0.5:
        frames.append(RECALIBRATE)
    return frames


def run_drowsiness(s6, frames, profile=None):
    det = s6.DrowsinessDetector()
    if profile:
        det.load_profile(profile)
    expected = []
    t = 0.0
    for f in frames:
        if f == RECALIBRATE:
            det.recalibrate()
            expected.append(None)
            continue
        t = f[0]
        if len(f) == 1:
            state = det.face_lost(t)
        else:
            state = det.update(f[1], f[2], f[3], t, f[4], bool(f[5]))
        # One row per frame:
        # [state, reason, eye_sec, head_sec, perclos, yawns, progress, events, alarms]
        expected.append([
            state, det.reason,
            round(det.eye_timer.duration(t), 9),
            round(det.head_timer.duration(t), 9),
            round(det.perclos, 9),
            len(det.yawn_times),
            round(det.calibrator.progress(t), 9),
            len(det.events),
            len(det.alarm_latencies),
        ])
    return {
        "expected": expected,
        "events": det.events,
        "alarm_latencies": [round(x, 9) for x in det.alarm_latencies],
        "ear_threshold": det.ear_threshold,
        "profile_out": det.profile(),
    }


def drowsiness_scenarios(s6, rng):
    open_ = {"ear": 0.30}
    closed = {"ear": 0.10}
    calib = (5.2, open_)
    scenarios = [
        ("eyes closed 4 s", None, scripted([calib, (1, open_), (4, closed), (2, open_)])),
        ("flicker inside a closure", None,
         scripted([calib, (1.5, closed), (0.1, open_), (0.6, closed), (2, open_),
                   (1.8, closed), (1, open_)])),
        ("perclos on and off", None,
         scripted([calib] + [(1.25, closed), (2.75, open_)] * 15 + [(1.1, closed), (2.9, open_)] * 15
                  + [(40, open_)])),
        ("yawns", None,
         scripted([calib, (0.6, {"mar": 0.8}), (2, open_), (1.1, {"mar": 0.8}), (3.5, open_)]
                  + [(2.5, {"mar": 0.8}), (20, open_)] * 3 + [(10, open_)])),
        ("head directions", None,
         scripted([calib, (3, {"pitch": 30.0}), (1, open_), (3, {"pitch": -30.0}), (1, open_),
                   (5, {"roll": 35.0}), (1, {"pitch": -30.0}), (1, open_), (3, {"roll": -35.0}),
                   (5, {"pitch": -10.0, "roll": 15.0})])),
        ("face lost while driving", None,
         scripted([calib, (1, open_), (6, "lost"), (0.5, open_), (1.5, closed), (0.1, "lost"),
                   (0.6, closed), (1, open_)])),
        ("head falls out of view", None,
         scripted([calib, (1, {"pitch": 30.0}), (3.5, "lost"), (1, open_), (2.0, {"roll": 35.0}),
                   (10, "lost"), (3, {"pitch": -30.0}), (1, open_), (2.5, closed), (1.5, "lost"),
                   (1, open_)])),
        ("calibration paused out of position", None,
         scripted([(3, {"in_position": True}), (10, {"in_position": False}), (0.5, "lost"),
                   (2.2, {"in_position": True}), (2.5, closed)])),
        ("loaded profile", {"ear_threshold": 0.2311, "baseline_ear": 0.3081,
                            "baseline_pitch": 3.9, "baseline_roll": 0.57},
         scripted([(2.5, closed), (1, open_), (3, {"pitch": 25.0})], t=100.0)),
        ("15 fps", None, scripted([calib, (2.1, closed), (1, open_)], fps=15)),
    ]
    # Calibration with half the head poses failed
    frames, t = [], 0.0
    for i in range(170):
        ok = i % 2 == 0
        frames.append(frame(t, 0.30, 0.05, 10.0 if ok else None, 5.0 if ok else None))
        t += 1 / 30
    frames += scripted([(3, {"pitch": 10.0, "roll": 5.0}), (3, {"pitch": 40.0, "roll": 5.0})], t=t)
    scenarios.append(("calibration skips failed poses", None, frames))
    # Calibration that fails (camera too slow: 27 frames)
    scenarios.append(("calibration fails", None,
                      [frame(i * 0.6) for i in range(27)] + scripted([(3, closed)], t=27 * 0.6)))
    for i in range(2):
        scenarios.append((f"random drive {i + 1}", None, random_drive(rng, 150, calibrate=True)))
    scenarios.append(("random drive with profile", {"ear_threshold": 0.21, "baseline_ear": 0.28,
                                                    "baseline_pitch": -2.0, "baseline_roll": 1.5},
                      random_drive(rng, 150, calibrate=False)))

    out = []
    for name, profile, frames in scenarios:
        with contextlib.redirect_stdout(io.StringIO()):
            result = run_drowsiness(s6, frames, profile)
        out.append({"name": name, "profile": profile, "frames": frames, **result})
    return out


# =============================================================================
# Phone
# =============================================================================
def phone_scenarios(s7, rng):
    def steady(pairs, t=0.0, fps=30):
        frames = []
        for sec, p in pairs:
            for _ in range(int(sec * fps)):
                frames.append([round(t, 6), p])
                t += 1 / fps
        return frames

    def noisy(seconds):
        frames, t = [], rng.uniform(0, 100)
        end = t + seconds
        level = 0.05
        while t < end:
            if rng.random() < 0.01:
                level = rng.choice([0.02, 0.1, 0.25, 0.35, 0.6, 0.9])
            p = min(1.0, max(0.0, level + rng.gauss(0, 0.12)))
            if rng.random() < 0.03:
                p = rng.choice([0.0, 0.99])          # model flicker
            frames.append([round(t, 6), round(p, 4)])
            # the phone model runs every 2nd frame: 15 Hz with jitter, sometimes lag
            t += 0.3 if rng.random() < 0.01 else rng.uniform(0.05, 0.09)
        return frames

    scenarios = [
        ("no phone", steady([(5, 0.1)])),
        ("phone 1.6 s", steady([(1.6, 0.9)])),
        ("phone 4 s then down", steady([(4, 0.9), (2, 0.05)])),
        ("short glance", steady([(2, 0.9), (2, 0.05)])),
        ("single noisy frame", steady([(1, 0.1), (1 / 30, 0.99), (1, 0.1)])),
        ("short dropout", steady([(2, 0.9), (2 / 30, 0.0), (1.5, 0.9), (1, 0.0)])),
        ("near the threshold", steady([(3, 0.31), (0.4, 0.29), (4, 0.30), (2, 0.0)])),
        ("random 1", noisy(180)),
        ("random 2", noisy(180)),
    ]
    s7.PHONE_THRESHOLD = s7.DETECTOR_THRESHOLD     # the default model (efficientdet) in step7 main()
    out = []
    for name, frames in scenarios:
        det = s7.PhoneDetector()
        expected = []
        with contextlib.redirect_stdout(io.StringIO()):
            for t, prob in frames:
                state = det.update(prob, t)
                # [state, smoothed score, seconds, events]
                expected.append([state, round(det.avg_prob, 9), round(det.seconds(t), 9),
                                 len(det.events)])
        out.append({"name": name, "frames": frames, "expected": expected, "events": det.events,
                    "alarm_latencies": [round(x, 9) for x in det.alarm_latencies]})
    return {"threshold": s7.PHONE_THRESHOLD, "scenarios": out}


# =============================================================================
# Head pose
# =============================================================================
def head_pose_cases(s6, rng):
    import cv2
    import numpy as np

    cases = []
    for i in range(300):
        w, h = rng.choice([(640, 480), (480, 640), (720, 1280)])
        pitch = rng.uniform(-35, 35)
        yaw = rng.uniform(-35, 35)
        roll = rng.uniform(-30, 30)
        rvec = cv2.Rodrigues(_euler_to_matrix(pitch, yaw, roll))[0]
        tz = rng.uniform(350, 900)
        tvec = np.array([rng.uniform(-60, 60), rng.uniform(-60, 60), tz])
        model = s6.MODEL_POINTS_3D.copy()
        if i % 3 != 0:                               # a real face is not the generic model
            model += np.array([[rng.gauss(0, 3) for _ in range(3)] for _ in range(6)])
        cam = np.array([[w, 0, w / 2], [0, w, h / 2], [0, 0, 1]], dtype=np.float64)
        img, _ = cv2.projectPoints(model, rvec, tvec, cam, np.zeros(4))
        img = img.reshape(-1, 2)
        if i % 2 == 1:                               # landmark noise
            img = img + np.array([[rng.gauss(0, 1.5), rng.gauss(0, 1.5)] for _ in range(6)])
        pose = s6.estimate_head_pose(img, w, h)
        if pose is None:
            continue
        cases.append({"w": w, "h": h, "points": img.tolist(),
                      "pitch": pose[0], "yaw": pose[1], "roll": pose[2]})
    return cases


def _euler_to_matrix(pitch, yaw, roll):
    import numpy as np
    a, b, c = (math.radians(v) for v in (pitch, yaw, roll))
    rx = np.array([[1, 0, 0], [0, math.cos(a), -math.sin(a)], [0, math.sin(a), math.cos(a)]])
    ry = np.array([[math.cos(b), 0, math.sin(b)], [0, 1, 0], [-math.sin(b), 0, math.cos(b)]])
    rz = np.array([[math.cos(c), -math.sin(c), 0], [math.sin(c), math.cos(c), 0], [0, 0, 1]])
    return rx @ ry @ rz


def write(name, data):
    path = os.path.join(OUT_DIR, name)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, separators=(",", ":"))
    print(f"{os.path.relpath(path)}: {os.path.getsize(path) // 1024} KB")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--python-dir", default=os.environ.get("DRIVE_GUARD_PY"),
                        help="folder with step6_full_drowsiness.py and step7_drive_guard.py")
    args = parser.parse_args()
    if not args.python_dir:
        parser.error("give --python-dir or set DRIVE_GUARD_PY")
    s6, s7 = load_python(args.python_dir)
    os.makedirs(OUT_DIR, exist_ok=True)

    write("drowsiness_golden.json", drowsiness_scenarios(s6, random.Random(6)))
    write("phone_golden.json", phone_scenarios(s7, random.Random(7)))
    write("head_pose_golden.json", head_pose_cases(s6, random.Random(4)))


if __name__ == "__main__":
    main()
