import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

class FaceExtractionResult {
  final bool success;
  final List<double>? embedding;
  final double? qualityScore;
  final String? compactPhotoPath;
  final double? leftEyeOpenProbability;
  final double? rightEyeOpenProbability;
  final double? smilingProbability;
  final double? contrastStdDev;
  final String? error;

  const FaceExtractionResult({
    required this.success,
    this.embedding,
    this.qualityScore,
    this.compactPhotoPath,
    this.leftEyeOpenProbability,
    this.rightEyeOpenProbability,
    this.smilingProbability,
    this.contrastStdDev,
    this.error,
  });
}

class FaceRecognitionService {
  FaceRecognitionService._();
  static final FaceRecognitionService instance = FaceRecognitionService._();

  static const String modelAssetPath = 'assets/models/mobilefacenet.tflite';
  static const String modelVersion = 'mobilefacenet_192_v1';
  static const int inputSize = 112;
  static const int embeddingDim = 192;

  Interpreter? _interpreter;
  FaceDetector? _faceDetector;
  bool _isInitializing = false;

  Future<void> initialize() async {
    if (_interpreter != null && _faceDetector != null) return;
    if (_isInitializing) {
      while (_isInitializing) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      return;
    }

    _isInitializing = true;
    try {
      if (_interpreter == null) {
        final options = InterpreterOptions()..threads = 2;
        _interpreter = await Interpreter.fromAsset(modelAssetPath, options: options);
        final inShape = _interpreter!.getInputTensor(0).shape;
        final outShape = _interpreter!.getOutputTensor(0).shape;
        debugPrint('MobileFaceNet loaded: input=$inShape output=$outShape');
      }

      _faceDetector ??= FaceDetector(
        options: FaceDetectorOptions(
          performanceMode: FaceDetectorMode.accurate,
          enableLandmarks: true,
          enableClassification: true,
          minFaceSize: 0.16,
        ),
      );
    } finally {
      _isInitializing = false;
    }
  }

  /// Run ML Kit face detection, quality validation (single face, pose, lighting, blur),
  /// eye-level alignment, 112x112 RGB normalization, and MobileFaceNet 192-d L2 inference.
  Future<FaceExtractionResult> extractFaceEmbedding(
    String imagePath, {
    bool requireSharp = true,
    bool requireOpenEyes = false,
    bool createCompactUploadPhoto = false,
  }) async {
    try {
      await initialize();
      if (_interpreter == null || _faceDetector == null) {
        return const FaceExtractionResult(
          success: false,
          error: 'On-device AI face model failed to initialize.',
        );
      }

      final file = File(imagePath);
      if (!await file.exists()) {
        return const FaceExtractionResult(success: false, error: 'Image file not found.');
      }

      final bytes = await file.readAsBytes();
      final decodedRaw = img.decodeImage(bytes);
      if (decodedRaw == null) {
        return const FaceExtractionResult(
          success: false,
          error: 'Unable to decode photo. Please capture again.',
        );
      }

      // Apply EXIF orientation so pixel coordinates match ML Kit's upright coordinate frame
      final upright = img.bakeOrientation(decodedRaw);

      final inputImage = InputImage.fromFilePath(imagePath);
      final List<Face> faces = await _faceDetector!.processImage(inputImage);

      if (faces.isEmpty) {
        return const FaceExtractionResult(
          success: false,
          error: 'No face detected! Please center your face clearly inside the circle.',
        );
      }

      if (faces.length > 1) {
        return FaceExtractionResult(
          success: false,
          error: 'Multiple faces (${faces.length}) detected! Only 1 employee must be in the frame.',
        );
      }

      final Face face = faces.first;
      final box = face.boundingBox;

      // Reject too small / distant faces
      if (box.width < 70 || box.width < upright.width * 0.15) {
        return const FaceExtractionResult(
          success: false,
          error: 'Face is too far from camera. Please move closer inside the circle.',
        );
      }

      // Reject excessive head rotation / side profiles
      final rotY = (face.headEulerAngleY ?? 0.0).abs();
      final rotZ = (face.headEulerAngleZ ?? 0.0).abs();
      final rotX = (face.headEulerAngleX ?? 0.0).abs();
      if (rotY > 24.0 || rotZ > 22.0 || rotX > 22.0) {
        return const FaceExtractionResult(
          success: false,
          error: 'Please look straight at the camera without tilting or turning your head.',
        );
      }

      // Check core landmarks for occlusion
      final leftEye = face.landmarks[FaceLandmarkType.leftEye];
      final rightEye = face.landmarks[FaceLandmarkType.rightEye];
      if (leftEye == null || rightEye == null) {
        return const FaceExtractionResult(
          success: false,
          error: 'Eyes not clearly visible. Please remove obstructions and face the camera.',
        );
      }

      // Optional open-eyes check (lightweight anti-spoof / attentiveness gate)
      final lOpen = face.leftEyeOpenProbability;
      final rOpen = face.rightEyeOpenProbability;
      final smileProb = face.smilingProbability;
      if (requireOpenEyes) {
        if (lOpen != null && rOpen != null && lOpen < 0.25 && rOpen < 0.25) {
          return const FaceExtractionResult(
            success: false,
            error: 'Please keep your eyes open while scanning your face.',
          );
        }
      }

      // Eye-level roll alignment without creating black triangle artifacts in the tight crop:
      // Rotate a generous padded region (~28%) around the face center first, then extract the tight 8% padded crop.
      final dx = (rightEye.position.x - leftEye.position.x).toDouble();
      final dy = (rightEye.position.y - leftEye.position.y).toDouble();
      final eyeAngleDeg = math.atan2(dy, dx) * 180.0 / math.pi;

      final padX = box.width * 0.08;
      final padY = box.height * 0.08;
      final targetW = math.max(32, (box.width + padX * 2).round());
      final targetH = math.max(32, (box.height + padY * 2).round());

      img.Image croppedFace;
      if (eyeAngleDeg.abs() > 3.0 && eyeAngleDeg.abs() <= 22.0) {
        final bigPadX = box.width * 0.30;
        final bigPadY = box.height * 0.30;
        final bigLeft = math.max(0, (box.left - bigPadX).round());
        final bigTop = math.max(0, (box.top - bigPadY).round());
        final bigRight = math.min(upright.width, (box.right + bigPadX).round());
        final bigBottom = math.min(upright.height, (box.bottom + bigPadY).round());
        final bigCrop = img.copyCrop(
          upright,
          x: bigLeft,
          y: bigTop,
          width: math.max(32, bigRight - bigLeft),
          height: math.max(32, bigBottom - bigTop),
        );
        final rotated = img.copyRotate(bigCrop, angle: -eyeAngleDeg);
        final innerX = math.max(0, ((rotated.width - targetW) / 2).round());
        final innerY = math.max(0, ((rotated.height - targetH) / 2).round());
        final innerW = math.min(targetW, rotated.width - innerX);
        final innerH = math.min(targetH, rotated.height - innerY);
        croppedFace = img.copyCrop(
          rotated,
          x: innerX,
          y: innerY,
          width: math.max(32, innerW),
          height: math.max(32, innerH),
        );
      } else {
        final cropX = math.max(0, (box.left - padX).round());
        final cropY = math.max(0, (box.top - padY).round());
        final rightBound = math.min(upright.width, (box.right + padX).round());
        final bottomBound = math.min(upright.height, (box.bottom + padY).round());
        croppedFace = img.copyCrop(
          upright,
          x: cropX,
          y: cropY,
          width: math.max(32, rightBound - cropX),
          height: math.max(32, bottomBound - cropY),
        );
      }

      // Brightness, contrast (anti-flatness), & Laplacian sharpness check on 64x64 face crop
      final qualityImg = img.copyResize(croppedFace, width: 64, height: 64);
      final qualityStats = _evaluateCropQuality(qualityImg);
      final double meanLum = qualityStats['luminance']!;
      final double sharpness = qualityStats['sharpness']!;
      final double contrastStd = qualityStats['contrast']!;

      if (meanLum < 35.0) {
        return const FaceExtractionResult(
          success: false,
          error: 'Face photo is too dark. Please move to better lighting.',
        );
      }
      if (meanLum > 242.0) {
        return const FaceExtractionResult(
          success: false,
          error: 'Face photo is overexposed/too bright. Avoid direct glare.',
        );
      }
      if (requireSharp && contrastStd < 16.0) {
        return const FaceExtractionResult(
          success: false,
          error: 'Low face detail detected. Avoid backlighting or blurry screen photos.',
        );
      }
      if (requireSharp && sharpness < 20.0) {
        return const FaceExtractionResult(
          success: false,
          error: 'Face photo is blurry. Hold phone steady and try again.',
        );
      }

      // Resize cleanly to 112x112 for MobileFaceNet
      final resizedFace = img.copyResize(
        croppedFace,
        width: inputSize,
        height: inputSize,
        interpolation: img.Interpolation.linear,
      );

      final embedding = _runMobileFaceNet(resizedFace);
      if (embedding == null || embedding.length != embeddingDim) {
        return const FaceExtractionResult(
          success: false,
          error: 'Failed to generate face embedding vector.',
        );
      }

      String? compactPath;
      if (createCompactUploadPhoto) {
        compactPath = await _saveCompactPhoto(upright, imagePath);
      }

      final qualityScore = ((box.width / upright.width) * 100.0).clamp(0.0, 100.0);

      return FaceExtractionResult(
        success: true,
        embedding: embedding,
        qualityScore: double.parse(qualityScore.toStringAsFixed(2)),
        compactPhotoPath: compactPath ?? imagePath,
        leftEyeOpenProbability: lOpen,
        rightEyeOpenProbability: rOpen,
        smilingProbability: smileProb,
        contrastStdDev: double.parse(contrastStd.toStringAsFixed(2)),
      );
    } on PlatformException catch (e) {
      debugPrint('FaceRecognitionService PlatformException: $e');
      return FaceExtractionResult(
        success: false,
        error: 'Face scanner error: ${e.message ?? e.code}',
      );
    } catch (e) {
      debugPrint('FaceRecognitionService error: $e');
      return FaceExtractionResult(
        success: false,
        error: 'Face processing error: $e',
      );
    }
  }

  List<double>? _runMobileFaceNet(img.Image face112) {
    final inputFlat = Float32List(1 * inputSize * inputSize * 3);
    int idx = 0;
    for (int y = 0; y < inputSize; y++) {
      for (int x = 0; x < inputSize; x++) {
        final pixel = face112.getPixel(x, y);
        inputFlat[idx++] = (pixel.r.toDouble() - 128.0) / 128.0;
        inputFlat[idx++] = (pixel.g.toDouble() - 128.0) / 128.0;
        inputFlat[idx++] = (pixel.b.toDouble() - 128.0) / 128.0;
      }
    }

    final input = inputFlat.reshape([1, inputSize, inputSize, 3]);
    final output = List.generate(1, (_) => List.filled(embeddingDim, 0.0));
    _interpreter!.run(input, output);

    final rawVec = (output[0] as List).map((v) => (v as num).toDouble()).toList();
    return l2Normalize(rawVec);
  }

  Map<String, double> _evaluateCropQuality(img.Image patch64) {
    final w = patch64.width;
    final h = patch64.height;
    final lums = List<double>.filled(w * h, 0.0);
    double sumL = 0.0;
    double sumLSq = 0.0;

    for (int y = 0; y < h; y++) {
      for (int x = 0; x < w; x++) {
        final p = patch64.getPixel(x, y);
        final lum = 0.299 * p.r + 0.587 * p.g + 0.114 * p.b;
        lums[y * w + x] = lum;
        sumL += lum;
        sumLSq += lum * lum;
      }
    }
    final totalPx = w * h;
    final meanLum = sumL / totalPx;
    final varianceLum = math.max(0.0, (sumLSq / totalPx) - (meanLum * meanLum));
    final contrastStd = math.sqrt(varianceLum);

    // Laplacian variance for sharpness
    double sumLap = 0.0;
    double sumLapSq = 0.0;
    int lapCount = 0;
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final c = lums[y * w + x];
        final lap = (4.0 * c) -
            lums[(y - 1) * w + x] -
            lums[(y + 1) * w + x] -
            lums[y * w + (x - 1)] -
            lums[y * w + (x + 1)];
        sumLap += lap;
        sumLapSq += lap * lap;
        lapCount++;
      }
    }
    final meanLap = lapCount > 0 ? sumLap / lapCount : 0.0;
    final lapVar = lapCount > 0 ? (sumLapSq / lapCount) - (meanLap * meanLap) : 0.0;

    return {
      'luminance': meanLum,
      'sharpness': lapVar.abs(),
      'contrast': contrastStd,
    };
  }

  Future<String?> _saveCompactPhoto(img.Image upright, String origPath) async {
    try {
      final compact = upright.width > 480
          ? img.copyResize(upright, width: 480)
          : upright;
      final jpgBytes = img.encodeJpg(compact, quality: 72);
      final outPath = '${origPath}_compact.jpg';
      await File(outPath).writeAsBytes(jpgBytes, flush: true);
      return outPath;
    } catch (_) {
      return null;
    }
  }

  static List<double>? l2Normalize(List<double> vec) {
    double sumSq = 0.0;
    for (final v in vec) {
      if (v.isNaN || v.isInfinite) return null;
      sumSq += v * v;
    }
    final norm = math.sqrt(sumSq);
    if (norm < 1e-6) return null;
    return vec.map((v) => v / norm).toList();
  }

  static double cosineSimilarity(List<double> a, List<double> b) {
    if (a.isEmpty || a.length != b.length) return 0.0;
    double dot = 0.0;
    double na = 0.0;
    double nb = 0.0;
    for (int i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      na += a[i] * a[i];
      nb += b[i] * b[i];
    }
    final denom = math.sqrt(na) * math.sqrt(nb);
    if (denom < 1e-8) return 0.0;
    return (dot / denom).clamp(-1.0, 1.0);
  }

  static List<double>? averageAndNormalize(List<List<double>> vectors) {
    if (vectors.isEmpty) return null;
    final dim = vectors.first.length;
    final acc = List<double>.filled(dim, 0.0);
    for (final v in vectors) {
      if (v.length != dim) return null;
      for (int i = 0; i < dim; i++) {
        acc[i] += v[i];
      }
    }
    for (int i = 0; i < dim; i++) {
      acc[i] /= vectors.length;
    }
    return l2Normalize(acc);
  }

  Future<void> dispose() async {
    await _faceDetector?.close();
    _faceDetector = null;
    _interpreter?.close();
    _interpreter = null;
  }
}
