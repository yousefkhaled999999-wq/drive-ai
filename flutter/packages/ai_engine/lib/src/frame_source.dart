// Agreed in Phase 0 (docs/TEAM_SPLIT.md). Do not change without both people.
//
// Implemented by:
//   CameraFrameSource  (person 1) - the real camera + models
//   FakeFrameSource    (person 2) - scripted scenarios for tests and screens
// GuardBrain only knows this interface, so switching from the fake to the
// real one is a one-line change.
import 'package:camera/camera.dart';

import 'frame_result.dart';

abstract class FrameSource {
  /// The one camera controller of the whole app, for CameraPreview.
  /// null for FakeFrameSource (screens show a placeholder instead).
  CameraController? get controller;

  /// One result per processed frame. Frames that arrive while the models are
  /// still busy are dropped, so this never falls behind the camera.
  Stream<FrameResult> get frames;

  /// Opens the camera (or starts the scenario) and starts emitting [frames].
  Future<void> start();

  /// Stops emitting and releases the camera. Safe to call twice.
  Future<void> stop();
}
