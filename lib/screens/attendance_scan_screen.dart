import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import '../models/user_model.dart';
import '../services/api_service.dart';
import '../services/face_recognition_service.dart';
import '../services/tts_service.dart';

class AttendanceScanScreen extends StatefulWidget {
  final UserModel user;
  final String initialType; // in or out
  final int? targetEmployeeId; // Set when manager punches for staff
  final bool autoDetect; // True when AI Auto-Detect Staff mode is explicitly launched

  const AttendanceScanScreen({
    super.key,
    required this.user,
    required this.initialType,
    this.targetEmployeeId,
    this.autoDetect = false,
  });

  @override
  State<AttendanceScanScreen> createState() => _AttendanceScanScreenState();
}

class _AttendanceScanScreenState extends State<AttendanceScanScreen>
    with SingleTickerProviderStateMixin {
  late String _type;
  int? _selectedEmployeeId;
  bool _autoDetectStaff = true;
  List<dynamic> _teamList = [];
  bool _isScanning = false;
  bool _faceVerified = false;
  String? _greetingMessage;
  String? _errorMessage;
  String _faceStatusText = 'Align your face inside the circle...';
  bool _isFrontCamera = true;
  File? _capturedImage;
  Map<String, dynamic>? _detectedEmployee;
  final ImagePicker _picker = ImagePicker();

  List<CameraDescription> _availableCameras = [];
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _isTakingPhoto = false;
  Timer? _autoCaptureTimer;

  late AnimationController _animCtrl;
  late Animation<double> _scanAnimation;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _selectedEmployeeId = widget.targetEmployeeId;

    final bool isManagerOrCanMark = widget.user.isManager || widget.user.canMarkOthers;
    if (isManagerOrCanMark) {
      if (widget.autoDetect) {
        // Manager / Authorized Staff AI Auto-Detect Staff Mode
        _selectedEmployeeId = null;
        _isFrontCamera = false;
        _autoDetectStaff = true;
        _faceStatusText = 'Align staff face inside circle to auto-detect...';
      } else if (widget.targetEmployeeId != null && widget.targetEmployeeId != widget.user.id) {
        // Manager punching for a specific selected staff member
        _selectedEmployeeId = widget.targetEmployeeId;
        _isFrontCamera = false;
        _autoDetectStaff = false;
      } else {
        // Punching for self: ALWAYS self by default, front camera!
        _selectedEmployeeId = null;
        _isFrontCamera = true;
        _autoDetectStaff = false;
      }
      _loadTeam();
    } else {
      _selectedEmployeeId = null;
      _isFrontCamera = true;
      _autoDetectStaff = false;
    }

    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);

    _scanAnimation = Tween<double>(begin: -1.0, end: 1.0).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut),
    );

    // Initialize on-device ML Kit + MobileFaceNet + live camera inside circle
    FaceRecognitionService.instance.initialize();
    _initCamera();
  }

  @override
  void dispose() {
    _autoCaptureTimer?.cancel();
    _cameraController?.dispose();
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _initCamera() async {
    try {
      _availableCameras = await availableCameras();
      if (_availableCameras.isEmpty) {
        setState(() {
          _faceStatusText = 'No camera found on device';
        });
        return;
      }

      final targetDirection = _isFrontCamera ? CameraLensDirection.front : CameraLensDirection.back;
      final cam = _availableCameras.firstWhere(
        (c) => c.lensDirection == targetDirection,
        orElse: () => _availableCameras.first,
      );

      _cameraController = CameraController(
        cam,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await _cameraController!.initialize();
      try {
        await _cameraController!.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (_) {}
      if (mounted) {
        setState(() {
          _isCameraInitialized = true;
          _faceStatusText = 'Align your face inside the circle...';
        });

        // Trigger auto-capture after 1.8s of camera live streaming
        _startAutoCaptureTimer();
      }
    } catch (e) {
      debugPrint("Camera init error: $e");
      if (mounted) {
        setState(() {
          _isCameraInitialized = false;
          _faceStatusText = 'Camera live feed unavailable. Tap to scan.';
        });
      }
    }
  }

  void _startAutoCaptureTimer() {
    _autoCaptureTimer?.cancel();
    _autoCaptureTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted && !_isScanning && !_faceVerified && _capturedImage == null && _isCameraInitialized) {
        _capturePhotoAndVerify();
      }
    });
  }

  Future<void> _toggleCamera() async {
    _autoCaptureTimer?.cancel();
    setState(() {
      _isFrontCamera = !_isFrontCamera;
      _capturedImage = null;
      _isCameraInitialized = false;
      _faceVerified = false;
      _errorMessage = null;
    });
    await _cameraController?.dispose();
    _cameraController = null;
    await _initCamera();
  }

  void _loadTeam() async {
    try {
      final res = await ApiService.getDepartmentEmployees();
      if (mounted) {
        setState(() {
          _teamList = res;
        });
      }
    } catch (e) {
      debugPrint("Error loading team: $e");
    }
  }

  void _showSelectStaffSearchDialog() {
    final searchCtrl = TextEditingController();
    List<dynamic> filtered = List.from(_teamList);

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Select Staff for Attendance',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: searchCtrl,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: 'Search staff by name or code...',
                    hintStyle: const TextStyle(color: Colors.white54, fontSize: 12),
                    prefixIcon: const Icon(Icons.search, color: Colors.white70, size: 18),
                    filled: true,
                    fillColor: const Color(0xFF0F172A),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                  ),
                  onChanged: (q) {
                    setDialogState(() {
                      filtered = _teamList.where((e) {
                        final name = (e['name'] ?? '').toString().toLowerCase();
                        final dept = (e['department'] ?? '').toString().toLowerCase();
                        final code = (e['employee_code'] ?? '').toString().toLowerCase();
                        final query = q.toLowerCase();
                        return name.contains(query) || dept.contains(query) || code.contains(query);
                      }).toList();
                    });
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 260,
                  child: ListView(
                    children: [
                      ListTile(
                        dense: true,
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFF0284C7),
                          radius: 16,
                          child: Icon(Icons.auto_awesome, color: Colors.white, size: 16),
                        ),
                        title: const Text('AI Auto-Detect Face (Any Staff)',
                            style: TextStyle(color: Color(0xFF38BDF8), fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: const Text('Scans face and recognizes staff automatically',
                            style: TextStyle(color: Colors.white54, fontSize: 11)),
                        onTap: () {
                          setState(() {
                            _autoDetectStaff = true;
                            _selectedEmployeeId = null;
                            _capturedImage = null;
                            _detectedEmployee = null;
                            _faceVerified = false;
                            _faceStatusText = 'Align face inside circle to auto-detect staff...';
                          });
                          Navigator.pop(ctx);
                          _startAutoCaptureTimer();
                        },
                      ),
                      const Divider(color: Colors.white12),
                      ListTile(
                        dense: true,
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFF2563EB),
                          radius: 16,
                          child: Icon(Icons.person, color: Colors.white, size: 16),
                        ),
                        title: Text('Self (${widget.user.name})',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                        onTap: () async {
                          final needSwitch = !_isFrontCamera;
                          setState(() {
                            _autoDetectStaff = false;
                            _selectedEmployeeId = null;
                            _capturedImage = null;
                            _detectedEmployee = null;
                            _faceVerified = false;
                            _faceStatusText = 'Align your face inside the circle...';
                          });
                          Navigator.pop(ctx);
                          if (needSwitch) {
                            await _toggleCamera();
                          } else {
                            _startAutoCaptureTimer();
                          }
                        },
                      ),
                      const Divider(color: Colors.white12),
                      ...filtered.map((e) => ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFF0F172A),
                              radius: 16,
                              backgroundImage: e['photo'] != null && e['photo'].toString().isNotEmpty
                                  ? NetworkImage(e['photo'])
                                  : null,
                              child: e['photo'] == null
                                  ? Text((e['name'] ?? 'S')[0].toUpperCase(),
                                      style: const TextStyle(color: Colors.white, fontSize: 12))
                                  : null,
                            ),
                            title: Text(e['name'] ?? 'Staff',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                            subtitle: Text(
                              '${e['employee_code'] ?? ''} • ${e['department'] ?? 'General Staff'}',
                              style: const TextStyle(color: Colors.white54, fontSize: 11),
                            ),
                            onTap: () {
                              setState(() {
                                _autoDetectStaff = false;
                                _selectedEmployeeId = e['id'];
                                _capturedImage = null;
                                _detectedEmployee = null;
                                _faceVerified = false;
                                _faceStatusText = 'Align ${e['name']}\'s face inside circle...';
                              });
                              Navigator.pop(ctx);
                              _startAutoCaptureTimer();
                            },
                          )),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _capturePhotoAndVerify() async {
    if (_isTakingPhoto || _isScanning || _faceVerified) return;
    _autoCaptureTimer?.cancel();

    setState(() {
      _errorMessage = null;
      _greetingMessage = null;
      _isScanning = true;
      _isTakingPhoto = true;
      _faceStatusText = 'Detecting & verifying face with on-device AI...';
    });

    String? photoPath;
    String? compactUploadPath;
    List<double>? verifiedEmbedding;
    int verifiedFrameCount = 0;
    bool livenessPassed = false;
    String livenessType = 'none';

    try {
      if (_cameraController != null && _cameraController!.value.isInitialized) {
        // Step 1: Capture initial open-eye anchor frame
        final xfile1 = await _cameraController!.takePicture();
        photoPath = xfile1.path;

        setState(() {
          _capturedImage = File(photoPath!);
          _faceStatusText = 'Checking face clarity & initial biometrics...';
        });

        final res1 = await FaceRecognitionService.instance.extractFaceEmbedding(
          photoPath,
          requireSharp: true,
          requireOpenEyes: true,
          createCompactUploadPhoto: true,
        );

        if (!res1.success || res1.embedding == null) {
          setState(() {
            _isScanning = false;
            _isTakingPhoto = false;
            _faceVerified = false;
            _capturedImage = null;
            _errorMessage = res1.error ?? 'No clear face detected. Align face inside the circle.';
            _faceStatusText = 'Tap "Scan Face Now" to retry';
          });
          return;
        }

        // Step 2: Active Anti-Spoof Liveness Challenge (blocks printed banners, paper photos, & phone screen photos)
        final List<List<double>> openEmbeddings = [res1.embedding!];
        verifiedFrameCount = 1;
        compactUploadPath = res1.compactPhotoPath ?? photoPath;

        final double baseSmile = res1.smilingProbability ?? 0.0;
        final double baseEyeOpen = ((res1.leftEyeOpenProbability ?? 0.85) + (res1.rightEyeOpenProbability ?? 0.85)) / 2.0;
        bool sawEyeDip = baseEyeOpen < 0.45;
        int mismatchCount = 0;

        if (mounted) {
          setState(() {
            _capturedImage = null; // Keep live preview visible so person can blink/smile naturally!
            _faceStatusText = 'Please BLINK your eyes or SMILE naturally...';
          });
        }

        for (int probe = 0; probe < 9; probe++) {
          if (!mounted || _cameraController == null || !_cameraController!.value.isInitialized) {
            break;
          }
          await Future.delayed(const Duration(milliseconds: 200));
          final xf = await _cameraController!.takePicture();
          final resK = await FaceRecognitionService.instance.extractFaceEmbedding(
            xf.path,
            requireSharp: false,
            requireOpenEyes: false,
          );
          try {
            await File(xf.path).delete();
          } catch (_) {}

          if (!resK.success || resK.embedding == null) {
            // Eye closure, slight tilt, or blink transition may skip landmarks; continue polling
            continue;
          }

          final sim = FaceRecognitionService.cosineSimilarity(res1.embedding!, resK.embedding!);
          if (sim < 0.48) {
            mismatchCount++;
            if (mismatchCount >= 2) {
              // Real face swap appeared mid-scan -> abort
              setState(() {
                _isScanning = false;
                _isTakingPhoto = false;
                _faceVerified = false;
                _capturedImage = null;
                _errorMessage = 'Another person detected in frame. Keep only one face inside the circle.';
                _faceStatusText = 'Tap "Scan Face Now" to retry';
              });
              await TtsService.speak('Please keep only one face inside the circle.');
              return;
            }
            continue;
          }

          // Ignore transitional motion-blur frames between 0.48 and 0.62 without aborting scan
          if (sim < 0.62) {
            continue;
          }

          mismatchCount = 0;
          verifiedFrameCount++;

          final lEye = resK.leftEyeOpenProbability ?? 0.8;
          final rEye = resK.rightEyeOpenProbability ?? 0.8;
          final eyeAvg = (lEye + rEye) / 2.0;
          final smile = resK.smilingProbability;

          if (lEye < 0.45 || rEye < 0.45 || (baseEyeOpen - eyeAvg) >= 0.22) {
            sawEyeDip = true;
          }

          if (sawEyeDip && lEye > 0.50 && rEye > 0.50) {
            livenessPassed = true;
            livenessType = 'blink';
            openEmbeddings.add(resK.embedding!);
            if (openEmbeddings.length >= 2 && verifiedFrameCount >= 3) break;
          } else if (smile != null && (smile - baseSmile).abs() >= 0.22 && lEye > 0.40 && rEye > 0.40) {
            livenessPassed = true;
            livenessType = 'smile';
            openEmbeddings.add(resK.embedding!);
            if (openEmbeddings.length >= 2 && verifiedFrameCount >= 3) break;
          } else if (lEye > 0.50 && rEye > 0.50 && openEmbeddings.length < 3) {
            openEmbeddings.add(resK.embedding!);
          }
        }

        if (!livenessPassed || verifiedFrameCount < 3) {
          const spoofMsg = 'Liveness check failed! Please blink your eyes or smile naturally (photos or screens are not allowed).';
          setState(() {
            _isScanning = false;
            _isTakingPhoto = false;
            _faceVerified = false;
            _capturedImage = null;
            _errorMessage = spoofMsg;
            _faceStatusText = 'Tap "Scan Face Now" and blink your eyes';
          });
          await TtsService.speak('Please blink your eyes inside the circle');
          return;
        }

        verifiedEmbedding = FaceRecognitionService.averageAndNormalize(openEmbeddings);
      } else {
        // Fallback to ImagePicker if camera controller is unavailable
        final cameraDevice = _isFrontCamera ? CameraDevice.front : CameraDevice.rear;
        final XFile? image = await _picker.pickImage(
          source: ImageSource.camera,
          preferredCameraDevice: cameraDevice,
          imageQuality: 80,
          maxWidth: 900,
        );
        if (image != null) {
          photoPath = image.path;
          final res1 = await FaceRecognitionService.instance.extractFaceEmbedding(
            photoPath,
            requireSharp: true,
            requireOpenEyes: true,
            createCompactUploadPhoto: true,
          );
          if (!res1.success || res1.embedding == null) {
            setState(() {
              _isScanning = false;
              _isTakingPhoto = false;
              _faceVerified = false;
              _capturedImage = null;
              _errorMessage = res1.error ?? 'No clear face detected in photo.';
            });
            return;
          }
          verifiedEmbedding = res1.embedding;
          compactUploadPath = res1.compactPhotoPath ?? photoPath;
          verifiedFrameCount = 1;
          livenessPassed = false;
        }
      }

      if (photoPath == null || verifiedEmbedding == null) {
        setState(() {
          _isScanning = false;
          _isTakingPhoto = false;
          _faceStatusText = 'Align your face inside the circle to mark attendance';
        });
        return;
      }

      setState(() {
        _faceStatusText = 'Matching AI embedding & fetching exact GPS location...';
      });

      // Strictly require live device GPS coordinates (do NOT substitute cached office coords!)
      double? punchLat;
      double? punchLng;
      try {
        final pos = await ApiService.getDeviceCurrentPosition();
        if (pos != null) {
          punchLat = pos.latitude;
          punchLng = pos.longitude;
        }
      } catch (e) {
        debugPrint("Error reading device GPS: $e");
      }

      if (punchLat == null || punchLng == null || (punchLat == 0.0 && punchLng == 0.0)) {
        const gpsErr = 'Unable to detect exact GPS location. Please turn ON Location (GPS) and try again.';
        setState(() {
          _isScanning = false;
          _isTakingPhoto = false;
          _faceVerified = false;
          _capturedImage = null;
          _errorMessage = gpsErr;
          _faceStatusText = 'Enable GPS and tap "Scan Face Now"';
        });
        await TtsService.speak(gpsErr);
        return;
      }

      Map<String, dynamic> res;

      if (_autoDetectStaff) {
        // Manager Mode: AI auto-detects staff from verified MobileFaceNet embedding
        res = await ApiService.recognizeAndPunch(
          photoPath: compactUploadPath,
          lat: punchLat,
          lng: punchLng,
          faceEmbedding: verifiedEmbedding,
          faceModelVersion: FaceRecognitionService.modelVersion,
          livenessFrames: verifiedFrameCount,
          livenessVerified: livenessPassed,
          livenessType: livenessType,
        );
      } else {
        // Specific staff or Self attendance: verify embedding against registered employee profile
        res = await ApiService.punchAttendance(
          type: _type,
          lat: punchLat,
          lng: punchLng,
          faceDetected: true,
          employeeId: _selectedEmployeeId,
          photoPath: compactUploadPath,
          faceEmbedding: verifiedEmbedding,
          faceModelVersion: FaceRecognitionService.modelVersion,
          livenessFrames: verifiedFrameCount,
          livenessVerified: livenessPassed,
          livenessType: livenessType,
        );
      }

      setState(() {
        _isScanning = false;
        _isTakingPhoto = false;
      });

      if (res['punch'] != null) {
        final speakMsg = res['speak'] ?? res['greeting'] ?? 'Attendance marked successfully!';
        final nextAction = res['next_action'] ?? (_type == 'in' ? 'out' : 'in');

        setState(() {
          _faceVerified = true;
          _greetingMessage = speakMsg;
          _type = nextAction;
          if (res['employee'] != null) {
            _detectedEmployee = res['employee'];
          }
        });

        // Voice Greeting
        await TtsService.speak(speakMsg);

        // Auto close after 2.5 seconds on success
        await Future.delayed(const Duration(milliseconds: 2500));
        if (mounted) {
          Navigator.pop(context, true);
        }
      } else {
        final err = res['message'] ?? 'Unknown or unmatched face! Attendance was not marked.';
        setState(() {
          _faceVerified = false;
          _errorMessage = err;
          _capturedImage = null; // Resume live camera feed for retry
        });
        // Speak the actual validation error (location, geofence, duplicate, or face mismatch)
        final spokenErr = err
            .toString()
            .replaceAll(RegExp(r'\s*\(Score:[^)]*\)'), '')
            .replaceAll(RegExp(r'\s*\(Best similarity:[^)]*\)'), '')
            .trim();
        await TtsService.speak(spokenErr.isNotEmpty ? spokenErr : 'Attendance verification failed');
      }
    } catch (e) {
      setState(() {
        _isScanning = false;
        _isTakingPhoto = false;
        _faceVerified = false;
        _errorMessage = 'Error during face verification: $e';
        _capturedImage = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final companyTitle = widget.user.companyName ?? 'TULSI FABRICS INDIA PVT LTD';

    String modeDescription = '';
    if (_autoDetectStaff) {
      modeDescription = 'Manager Mode: Auto-Detect Staff Face';
    } else if (_selectedEmployeeId != null && _selectedEmployeeId != widget.user.id) {
      final staffObj = _teamList.firstWhere(
        (e) => e['id'] == _selectedEmployeeId,
        orElse: () => {'name': 'Staff'},
      );
      modeDescription = 'Manager Mode: Marking for ${staffObj['name']}';
    } else {
      modeDescription = 'Self Attendance: ${widget.user.name}';
    }

    final Color ringColor = _errorMessage != null
        ? const Color(0xFFEF4444)
        : (_faceVerified ? const Color(0xFF10B981) : const Color(0xFF0284C7));

    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          companyTitle,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Flip Camera',
            icon: Icon(
              _isFrontCamera ? Icons.camera_front : Icons.camera_rear,
              color: const Color(0xFF38BDF8),
            ),
            onPressed: _isScanning ? null : _toggleCamera,
          ),
          IconButton(
            tooltip: 'Retry Scan',
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: () {
              setState(() {
                _capturedImage = null;
                _detectedEmployee = null;
                _errorMessage = null;
              });
              _startAutoCaptureTimer();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Subtitle banner with shift and mode
            Container(
              width: double.infinity,
              color: const Color(0xFF1E293B),
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
              child: Row(
                children: [
                  Icon(
                    _autoDetectStaff ? Icons.auto_awesome : Icons.person_pin,
                    color: const Color(0xFF38BDF8),
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      modeDescription,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (widget.user.isManager || widget.user.canMarkOthers)
                    InkWell(
                      onTap: _showSelectStaffSearchDialog,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0284C7).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF0284C7)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tune, color: Color(0xFF38BDF8), size: 12),
                            SizedBox(width: 4),
                            Text('Change Mode', style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),

            // Viewfinder Area
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 16),

                      // Holographic Circular Scanner Frame
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          // Outer Pulsing Glow Circle
                          Container(
                            width: 270,
                            height: 270,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: ringColor.withOpacity(0.35),
                                  blurRadius: 24,
                                  spreadRadius: 4,
                                ),
                              ],
                            ),
                          ),

                          // Outer Ring with Target Dashes
                          Container(
                            width: 260,
                            height: 260,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: ringColor, width: 3),
                            ),
                          ),

                          // Inner Clipped Face View
                          ClipOval(
                            child: Container(
                              width: 246,
                              height: 246,
                              color: const Color(0xFF0F172A),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (_capturedImage != null)
                                    Image.file(
                                      _capturedImage!,
                                      width: 246,
                                      height: 246,
                                      fit: BoxFit.cover,
                                    )
                                  else if (_isCameraInitialized && _cameraController != null && _cameraController!.value.isInitialized)
                                    SizedBox(
                                      width: 246,
                                      height: 246,
                                      child: ClipRect(
                                        child: OverflowBox(
                                          alignment: Alignment.center,
                                          child: FittedBox(
                                            fit: BoxFit.cover,
                                            child: SizedBox(
                                              width: _cameraController!.value.previewSize?.height ?? 246,
                                              height: _cameraController!.value.previewSize?.width ?? 246,
                                              child: CameraPreview(_cameraController!),
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  else
                                    Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        const SizedBox(
                                          width: 32,
                                          height: 32,
                                          child: CircularProgressIndicator(color: Color(0xFF38BDF8), strokeWidth: 3),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          'Starting camera...',
                                          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12),
                                        ),
                                      ],
                                    ),

                                  // Animated Laser Scan Line
                                  if (_isScanning)
                                    AnimatedBuilder(
                                      animation: _scanAnimation,
                                      builder: (context, child) {
                                        return Align(
                                          alignment: Alignment(0.0, _scanAnimation.value),
                                          child: Container(
                                            height: 3,
                                            width: 246,
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [
                                                  Colors.transparent,
                                                  ringColor,
                                                  Colors.white,
                                                  ringColor,
                                                  Colors.transparent,
                                                ],
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: ringColor.withOpacity(0.8),
                                                  blurRadius: 10,
                                                  spreadRadius: 2,
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),

                                  // Corner target guides
                                  Positioned(
                                    top: 18,
                                    left: 45,
                                    child: Container(width: 14, height: 2, color: ringColor),
                                  ),
                                  Positioned(
                                    top: 18,
                                    left: 45,
                                    child: Container(width: 2, height: 14, color: ringColor),
                                  ),
                                  Positioned(
                                    top: 18,
                                    right: 45,
                                    child: Container(width: 14, height: 2, color: ringColor),
                                  ),
                                  Positioned(
                                    top: 18,
                                    right: 45,
                                    child: Container(width: 2, height: 14, color: ringColor),
                                  ),
                                  Positioned(
                                    bottom: 18,
                                    left: 45,
                                    child: Container(width: 14, height: 2, color: ringColor),
                                  ),
                                  Positioned(
                                    bottom: 18,
                                    left: 45,
                                    child: Container(width: 2, height: 14, color: ringColor),
                                  ),
                                  Positioned(
                                    bottom: 18,
                                    right: 45,
                                    child: Container(width: 14, height: 2, color: ringColor),
                                  ),
                                  Positioned(
                                    bottom: 18,
                                    right: 45,
                                    child: Container(width: 2, height: 14, color: ringColor),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Verification Success Icon Overlay
                          if (_faceVerified)
                            Container(
                              width: 60,
                              height: 60,
                              decoration: const BoxDecoration(
                                color: Color(0xFF10B981),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.check, color: Colors.white, size: 38),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Detected Employee Card (Manager Mode Auto-Detect)
                      if (_detectedEmployee != null)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFF10B981), width: 1.5),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 22,
                                backgroundColor: const Color(0xFF0F172A),
                                backgroundImage: _detectedEmployee!['avatar'] != null
                                    ? NetworkImage(_detectedEmployee!['avatar'])
                                    : null,
                                child: _detectedEmployee!['avatar'] == null
                                    ? const Icon(Icons.person, color: Colors.white)
                                    : null,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _detectedEmployee!['name'] ?? 'Staff',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                                    ),
                                    Text(
                                      '${_detectedEmployee!['employee_code'] ?? ''} • ${_detectedEmployee!['department'] ?? ''}',
                                      style: const TextStyle(color: Color(0xFF38BDF8), fontSize: 11),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.verified, color: Color(0xFF10B981), size: 22),
                            ],
                          ),
                        ),

                      // Status & Error Messages Banner
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          _errorMessage ?? _greetingMessage ?? _faceStatusText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _errorMessage != null
                                ? const Color(0xFFEF4444)
                                : (_faceVerified ? const Color(0xFF10B981) : Colors.white),
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      Text(
                        _isFrontCamera
                            ? 'Front Camera (Selfie Mode)'
                            : 'Back Camera (${_autoDetectStaff ? "AI Auto-Detect" : "Target Staff"})',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Bottom Action Bar
            Container(
              padding: const EdgeInsets.all(16),
              color: const Color(0xFF0F172A),
              child: Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _faceVerified ? const Color(0xFF10B981) : const Color(0xFF0284C7),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: Icon(
                          _faceVerified ? Icons.check_circle : Icons.camera_alt,
                          color: Colors.white,
                        ),
                        label: Text(
                          _faceVerified
                              ? 'Verified & Marked!'
                              : (_isScanning ? 'Verifying Face...' : 'Scan Face Now'),
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        onPressed: _isScanning ? null : _capturePhotoAndVerify,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
