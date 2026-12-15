"""
Helper for tool/face_check_test.dart: checks the Dart face pipeline against
MediaPipe on a real photo, WITHOUT a phone (tflite_flutter cannot run in
`flutter test` on a PC, so Python runs the .tflite files for it).

    python tool/face_check.py prepare <out_dir>
        writes the photo as an upright RGBA frame (frame.rgba) and as a raw
        "front camera" YUV420 frame (sensor turned 270 deg + mirrored), plus
        MediaPipe's own 468 points for it (expected.json)

    python tool/face_check.py run <model.tflite> <input.f32> <output_prefix>
        runs a model on a float32 tensor and writes every output as .f32

Needs: numpy, opencv-python, mediapipe, ai-edge-litert (same as the Python
project) and matplotlib (only for its sample photo).
"""
import json
import os
import sys

import numpy as np


def prepare(out_dir):
    import cv2
    import matplotlib
    import mediapipe as mp

    os.makedirs(out_dir, exist_ok=True)
    photo = os.path.join(os.path.dirname(matplotlib.__file__), "mpl-data", "sample_data",
                         "grace_hopper.jpg")
    bgr = cv2.imread(photo)
    h, w = bgr.shape[:2]

    # 1. Upright frame, as RGBA bytes (Dart reads it as BGRA: we swap here).
    cv2.cvtColor(bgr, cv2.COLOR_BGR2BGRA).tofile(os.path.join(out_dir, "frame.bgra"))

    # 2. The same picture as the FRONT camera sends it: Dart turns it 270 deg
    #    clockwise and mirrors it, so here we do the opposite.
    raw = cv2.rotate(cv2.flip(bgr, 1), cv2.ROTATE_90_CLOCKWISE)
    rh, rw = raw.shape[:2]
    yuv = cv2.cvtColor(raw, cv2.COLOR_BGR2YUV_I420).ravel()
    yuv.tofile(os.path.join(out_dir, "frame.i420"))

    # 3. What MediaPipe finds (468 points, pixels), with and without
    #    refine_landmarks (Python step 6 uses refine_landmarks=True).
    expected = {"width": w, "height": h, "raw_width": rw, "raw_height": rh}
    for refine in (False, True):
        with mp.solutions.face_mesh.FaceMesh(static_image_mode=True, max_num_faces=1,
                                             refine_landmarks=refine) as fm:
            res = fm.process(cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB))
        lm = res.multi_face_landmarks[0].landmark
        expected["refined" if refine else "plain"] = [[p.x * w, p.y * h] for p in lm[:468]]
    with open(os.path.join(out_dir, "expected.json"), "w") as f:
        json.dump(expected, f)
    print(f"frame {w}x{h}, raw {rw}x{rh}")


def run(model, inp, prefix):
    from ai_edge_litert.interpreter import Interpreter

    it = Interpreter(model_path=model)
    it.allocate_tensors()
    d = it.get_input_details()[0]
    it.set_tensor(d["index"], np.fromfile(inp, np.float32).reshape(d["shape"]))
    it.invoke()
    for i, o in enumerate(it.get_output_details()):
        it.get_tensor(o["index"]).astype(np.float32).tofile(f"{prefix}{i}.f32")


if __name__ == "__main__":
    if sys.argv[1] == "prepare":
        prepare(sys.argv[2])
    else:
        run(*sys.argv[2:5])
