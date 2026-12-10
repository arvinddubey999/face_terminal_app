import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_app/services/face_recognition_service.dart';

void main() {
  group('FaceRecognitionService Math & Model Asset Verification', () {
    test('mobilefacenet.tflite asset exists and has expected size', () {
      final file = File('assets/models/mobilefacenet.tflite');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), greaterThan(4000000));
    });

    test('l2Normalize produces unit vector and rejects invalid vectors', () {
      final raw = List<double>.filled(192, 0.0);
      raw[0] = 3.0;
      raw[1] = 4.0;
      final norm = FaceRecognitionService.l2Normalize(raw);
      expect(norm, isNotNull);
      expect(norm!.length, 192);
      expect(norm[0], closeTo(0.6, 1e-6));
      expect(norm[1], closeTo(0.8, 1e-6));

      final zero = List<double>.filled(192, 0.0);
      expect(FaceRecognitionService.l2Normalize(zero), isNull);
    });

    test('cosineSimilarity discriminates identical, orthogonal, and averaged embeddings', () {
      final a = List<double>.filled(192, 0.0)..[10] = 1.0;
      final b = List<double>.filled(192, 0.0)..[20] = 1.0;

      expect(FaceRecognitionService.cosineSimilarity(a, a), closeTo(1.0, 1e-6));
      expect(FaceRecognitionService.cosineSimilarity(a, b), closeTo(0.0, 1e-6));

      final c1 = List<double>.filled(192, 0.0)
        ..[10] = 0.98
        ..[11] = 0.2;
      final n1 = FaceRecognitionService.l2Normalize(c1)!;
      final avg = FaceRecognitionService.averageAndNormalize([a, n1]);
      expect(avg, isNotNull);
      expect(FaceRecognitionService.cosineSimilarity(avg!, a), greaterThan(0.95));
    });
  });
}
