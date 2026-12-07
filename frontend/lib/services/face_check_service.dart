import 'dart:io';
import 'dart:ui' as ui;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

class FaceCheckResult {
  final bool ok;
  final String message; // safe to show the teacher
  const FaceCheckResult(this.ok, this.message);
}

/// On-device check that a punch selfie really contains one clear, live-looking
/// face. This confirms "it is a face" - it does not match WHOSE face it is.
class FaceCheckService {
  FaceCheckService._();

  static Future<FaceCheckResult> verify(String imagePath) async {
    final detector = FaceDetector(
      options: FaceDetectorOptions(
        performanceMode: FaceDetectorMode.accurate,
        enableClassification: true, // eyes-open probability
      ),
    );
    try {
      final faces =
          await detector.processImage(InputImage.fromFilePath(imagePath));
      if (faces.isEmpty) {
        return const FaceCheckResult(
            false, 'No face detected. Look at the camera in good light and retake.');
      }
      if (faces.length > 1) {
        return const FaceCheckResult(
            false, 'More than one face found. Only you should be in the photo.');
      }
      final face = faces.first;

      // Face must fill a reasonable part of the frame.
      final bytes = await File(imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final img = (await codec.getNextFrame()).image;
      final shortSide = img.width < img.height ? img.width : img.height;
      if (face.boundingBox.width / shortSide < 0.25) {
        return const FaceCheckResult(
            false, 'Face is too far away. Move closer and retake.');
      }

      final yaw = face.headEulerAngleY ?? 0;
      if (yaw.abs() > 30) {
        return const FaceCheckResult(
            false, 'Please look straight at the camera and retake.');
      }

      final l = face.leftEyeOpenProbability;
      final r = face.rightEyeOpenProbability;
      if (l != null && r != null && l < 0.3 && r < 0.3) {
        return const FaceCheckResult(
            false, 'Eyes look closed. Open your eyes and retake.');
      }
      return const FaceCheckResult(true, 'Face verified');
    } catch (_) {
      return const FaceCheckResult(
          false, 'Could not verify the photo. Please retake.');
    } finally {
      await detector.close();
    }
  }
}