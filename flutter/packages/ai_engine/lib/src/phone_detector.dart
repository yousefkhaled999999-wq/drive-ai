// The phone model (Step 7's default: efficientdet_lite0, COCO "cell phone").
//
// Phase 1: it only RUNS, so the speed test can time both models together.
// Phase 2: turn its outputs into (score, box) for PhoneLogic.update().
//
// NOTE for Phase 2: this efficientdet_lite0.tflite (the MediaPipe one from
// the Python folder) has NO post-processing inside: input 1x320x320x3 float,
// outputs 0 = 1x19206x90 class scores and 1 = 1x19206x4 raw boxes, so the
// anchors, box decoding and NMS must be done here (ON_DEVICE_ENGINE.md
// part 6 assumed a model with NMS inside). "cell phone" is label 76 of the
// 90 in the model's labels.txt. Check the input range (-1..1 is assumed)
// against MediaPipe's ObjectDetector before trusting the scores.
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'camera_frames.dart';
import 'face_landmarker.dart' show ModelRunner, modelOptions;

const String phoneDetectorAsset = 'packages/ai_engine/assets/models/efficientdet_lite0.tflite';
const int phoneInputSize = 320;

/// Index of "cell phone" in the model's labels.txt.
const int cellPhoneLabel = 76;

class PhoneDetector {
  PhoneDetector._(this._interpreter);

  static Future<PhoneDetector> create({ModelRunner runner = ModelRunner.cpu}) async {
    final it = await Interpreter.fromAsset(phoneDetectorAsset, options: modelOptions(runner));
    it.allocateTensors();
    return PhoneDetector._(it);
  }

  final Interpreter _interpreter;
  final Float32List _input = Float32List(phoneInputSize * phoneInputSize * 3);

  double lastPrepareMs = 0, lastModelMs = 0;

  /// Runs the model on the whole frame (letterboxed). Phase 1: timing only.
  void run(CameraFrame frame) {
    final sw = Stopwatch()..start();
    frame.fillTensor(_input, phoneInputSize,
        Affine.letterbox(frame.width, frame.height, phoneInputSize), lo: -1, hi: 1);
    lastPrepareMs = sw.elapsedMicroseconds / 1000;
    sw.reset();
    _interpreter.getInputTensor(0).data = _input.buffer.asUint8List();
    _interpreter.invoke();
    lastModelMs = sw.elapsedMicroseconds / 1000;
  }

  void close() => _interpreter.close();
}
