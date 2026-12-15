/// Drive Guard AI engine: on-device drowsiness and phone-use detection.
///
/// The app imports only this file:
///   import 'package:ai_engine/ai_engine.dart';
///
/// Plan: docs/ON_DEVICE_ENGINE.md. Who does what: docs/TEAM_SPLIT.md.
library;

export 'src/frame_result.dart';
export 'src/frame_source.dart';
export 'src/guard_state.dart';

// "The eyes" (person 1): camera + models.
export 'src/camera_frames.dart' show CameraFrame, Affine;
export 'src/face_debug_screen.dart' show FaceDebugScreen;
export 'src/face_landmarker.dart' show FaceLandmarker, FaceLandmarkResult, FaceRoi, ModelRunner;
export 'src/phone_detector.dart' show PhoneDetector;

// "The brain" (person 2): the Step 6 / Step 7 logic.
export 'src/calibrator.dart' show Calibrator, CalibrationResult;
export 'src/driver_profile.dart';
export 'src/drowsiness.dart';
export 'src/fake_frame_source.dart' show FakeFrameSource, FakeScenario, FakeSegment, fakeLandmarks;
export 'src/guard_brain.dart';
export 'src/guard_config.dart';
export 'src/head_pose.dart' show HeadPose, estimateHeadPose, headPoseOf, modelPoints3d;
export 'src/measurements.dart';
export 'src/phone_logic.dart';
export 'src/sustained_timer.dart';
