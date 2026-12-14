import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../brain/jarvis_protocol.dart';
import '../core/haptics.dart';
import '../services/jarvis_controller.dart';
import '../theme/jarvis_theme.dart';
import 'widgets/glass_panel.dart';
import 'widgets/hud_controls.dart';

class _ScanMode {
  const _ScanMode(this.label, this.prompt);

  final String label;
  final String prompt;
}

/// Tactical vision scanner: live camera feed with a HUD overlay. Capture a
/// frame and Claude analyses it, reading the answer aloud.
class ScannerScreen extends StatefulWidget {
  const ScannerScreen({
    super.key,
    required this.jarvis,
    this.initialPrompt = '',
    this.autoCapture = false,
  });

  final JarvisController jarvis;

  /// Custom instruction from a voice command. Empty uses the selected mode.
  final String initialPrompt;

  /// Capture automatically after a short countdown.
  final bool autoCapture;

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> with SingleTickerProviderStateMixin {
  static const int _maxImageBytes = 4500000;

  static const List<_ScanMode> _modes = <_ScanMode>[
    _ScanMode('ANALYZE', JarvisProtocol.defaultScanPrompt),
    _ScanMode(
      'READ TEXT',
      'Read out all legible text in the image, in reading order. If there is none, say so.',
    ),
    _ScanMode(
      'IDENTIFY',
      'Identify the main object or objects in the image and say what they are and what they are used for.',
    ),
  ];

  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  CameraController? _camera;
  String? _error;
  bool _busy = false;
  bool _frozen = false;
  bool _torch = false;
  int _modeIndex = 0;
  int? _countdown;
  String _result = '';
  Timer? _countdownTimer;

  late final String _customPrompt =
      widget.initialPrompt.trim() == JarvisProtocol.defaultScanPrompt
          ? ''
          : widget.initialPrompt.trim();

  String get _prompt => _customPrompt.isNotEmpty && _modeIndex == 0
      ? _customPrompt
      : _modes[_modeIndex].prompt;

  @override
  void initState() {
    super.initState();
    widget.jarvis.holdListening();
    unawaited(_initCamera());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _sweep.dispose();
    final CameraController? camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.dispose());
    unawaited(widget.jarvis.interrupt());
    widget.jarvis.releaseListening();
    super.dispose();
  }

  // ------------------------------------------------------------------ camera

  Future<void> _initCamera() async {
    try {
      final PermissionStatus status = await Permission.camera.request();
      if (!status.isGranted) {
        _fail('CAMERA ACCESS DENIED // ENABLE IT IN APP SETTINGS');
        return;
      }

      final List<CameraDescription> cameras = await availableCameras();
      if (cameras.isEmpty) {
        _fail('NO CAMERA DETECTED');
        return;
      }

      final CameraDescription back = cameras.firstWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );

      final CameraController controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() => _camera = controller);
      if (widget.autoCapture) _startCountdown();
    } catch (e) {
      _fail('CAMERA FAULT: $e');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = 3);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      final int? current = _countdown;
      if (!mounted || current == null) {
        timer.cancel();
        return;
      }
      Haptics.tap();
      if (current <= 1) {
        timer.cancel();
        setState(() => _countdown = null);
        unawaited(_capture());
      } else {
        setState(() => _countdown = current - 1);
      }
    });
  }

  Future<void> _toggleTorch() async {
    final CameraController? camera = _camera;
    if (camera == null || !camera.value.isInitialized) return;
    try {
      await camera.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } catch (_) {
      // Camera without a flash unit: ignore.
    }
  }

  Future<void> _capture() async {
    final CameraController? camera = _camera;
    if (camera == null || !camera.value.isInitialized || _busy) return;

    _countdownTimer?.cancel();
    setState(() {
      _busy = true;
      _countdown = null;
      _result = '';
    });
    Haptics.confirm();

    try {
      final XFile shot = await camera.takePicture();
      final Uint8List bytes = await shot.readAsBytes();
      try {
        await File(shot.path).delete();
      } catch (_) {
        // The cache file is cleaned up by the OS later.
      }

      try {
        await camera.pausePreview();
      } catch (_) {
        // Preview keeps running; harmless.
      }
      if (mounted) setState(() => _frozen = true);

      if (bytes.length > _maxImageBytes) {
        if (mounted) setState(() => _result = 'IMAGE TOO LARGE FOR ANALYSIS. TRY AGAIN.');
        return;
      }

      final String answer = await widget.jarvis.analyzeImage(
        bytes,
        _prompt,
        onText: (String text) {
          if (mounted) setState(() => _result = text);
        },
      );
      if (mounted && answer.isEmpty && _result.isEmpty) {
        setState(() => _result = 'NO ANALYSIS RETURNED. CHECK THE CONSOLE.');
      }
    } catch (e) {
      if (mounted) setState(() => _result = 'SCAN FAULT: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rescan() async {
    final CameraController? camera = _camera;
    if (camera == null || _busy) return;
    await widget.jarvis.interrupt();
    try {
      await camera.resumePreview();
    } catch (_) {
      // Preview was never paused.
    }
    if (!mounted) return;
    setState(() {
      _frozen = false;
      _result = '';
    });
  }

  // ------------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final CameraController? camera = _camera;
    final bool ready = camera != null && camera.value.isInitialized;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (ready) _preview(camera) else _placeholder(),
          IgnorePointer(
            child: CustomPaint(painter: _OverlayPainter(_sweep, _busy || _frozen)),
          ),
          SafeArea(
            child: Column(
              children: <Widget>[
                _topBar(),
                const Spacer(),
                if (_countdown != null) _countdownBadge(),
                _resultPanel(),
                _modeRow(),
                const SizedBox(height: 12),
                _controls(ready),
                const SizedBox(height: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _preview(CameraController camera) {
    final Size? size = camera.value.previewSize;
    if (size == null) return CameraPreview(camera);

    // The sensor reports landscape dimensions; the app is locked to portrait.
    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: size.height,
          height: size.width,
          child: CameraPreview(camera),
        ),
      ),
    );
  }

  Widget _placeholder() {
    final String? error = _error;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Text(
          error ?? 'INITIALISING OPTICS...',
          textAlign: TextAlign.center,
          style: JarvisText.caption.copyWith(
            color: error == null ? JarvisColors.cyan : JarvisColors.alert,
          ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Row(
        children: <Widget>[
          _RoundIcon(icon: Icons.arrow_back, onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('TACTICAL SCANNER', style: JarvisText.title),
                Text(
                  _busy
                      ? 'ANALYSING TARGET'
                      : (_frozen ? 'FRAME LOCKED' : 'TARGETING ACTIVE'),
                  style: JarvisText.sub,
                ),
              ],
            ),
          ),
          _RoundIcon(
            icon: _torch ? Icons.flashlight_on : Icons.flashlight_off,
            active: _torch,
            onTap: _toggleTorch,
          ),
        ],
      ),
    );
  }

  Widget _countdownBadge() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Text(
        'CAPTURE IN $_countdown',
        style: JarvisText.title.copyWith(fontSize: 22, color: JarvisColors.cyanBright),
      ),
    );
  }

  Widget _resultPanel() {
    final bool show = _busy || _result.isNotEmpty;
    if (!show) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: GlassPanel(
        title: _busy && _result.isEmpty ? 'ANALYSING...' : 'ANALYSIS',
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: math.min(190, MediaQuery.sizeOf(context).height * 0.28)),
          child: SingleChildScrollView(
            child: Text(
              _result.isEmpty ? 'STAND BY' : _result,
              style: JarvisText.reading.copyWith(height: 1.35),
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _modes.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: GestureDetector(
                onTap: _busy
                    ? null
                    : () {
                        Haptics.tap();
                        setState(() => _modeIndex = i);
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == _modeIndex ? JarvisColors.cyan.fade(0.22) : Colors.black.fade(0.45),
                    border: Border.all(
                      color: i == _modeIndex ? JarvisColors.cyan : JarvisColors.cyan.fade(0.35),
                    ),
                  ),
                  child: Text(
                    i == 0 && _customPrompt.isNotEmpty ? 'REQUEST' : _modes[i].label,
                    style: JarvisText.label.copyWith(
                      color: i == _modeIndex ? JarvisColors.cyan : JarvisColors.cyan.fade(0.7),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _controls(bool ready) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: _frozen
          ? Row(
              children: <Widget>[
                Expanded(
                  child: HudButton(
                    label: 'RESCAN',
                    icon: Icons.refresh,
                    filled: true,
                    onTap: _busy ? null : _rescan,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: HudButton(
                    label: 'CLOSE',
                    icon: Icons.close,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ),
              ],
            )
          : Center(
              child: GestureDetector(
                onTap: ready && !_busy ? _capture : null,
                child: Container(
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ready ? JarvisColors.cyan : JarvisColors.cyan.fade(0.3),
                      width: 2.5,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ready ? JarvisColors.cyan.fade(0.85) : JarvisColors.cyan.fade(0.2),
                        boxShadow: ready
                            ? <BoxShadow>[
                                BoxShadow(color: JarvisColors.cyan.fade(0.5), blurRadius: 14),
                              ]
                            : const <BoxShadow>[],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({required this.icon, required this.onTap, this.active = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Haptics.tap();
        onTap();
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: active ? JarvisColors.cyan.fade(0.25) : Colors.black.fade(0.5),
          border: Border.all(
            color: active ? JarvisColors.cyan : JarvisColors.cyan.fade(0.45),
          ),
        ),
        child: Icon(icon, size: 20, color: JarvisColors.cyan),
      ),
    );
  }
}

/// Corner brackets, crosshair and a sweeping scan line.
class _OverlayPainter extends CustomPainter {
  _OverlayPainter(this.sweep, this.locked) : super(repaint: sweep);

  final Animation<double> sweep;
  final bool locked;

  @override
  void paint(Canvas canvas, Size size) {
    final Color tone = locked ? JarvisColors.amber : JarvisColors.cyan;
    final Rect frame = Rect.fromLTWH(
      size.width * 0.08,
      size.height * 0.16,
      size.width * 0.84,
      size.height * 0.46,
    );

    final Paint bracket = Paint()
      ..color = tone
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.square;

    const double arm = 26;
    final Path corners = Path()
      ..moveTo(frame.left, frame.top + arm)
      ..lineTo(frame.left, frame.top)
      ..lineTo(frame.left + arm, frame.top)
      ..moveTo(frame.right - arm, frame.top)
      ..lineTo(frame.right, frame.top)
      ..lineTo(frame.right, frame.top + arm)
      ..moveTo(frame.right, frame.bottom - arm)
      ..lineTo(frame.right, frame.bottom)
      ..lineTo(frame.right - arm, frame.bottom)
      ..moveTo(frame.left + arm, frame.bottom)
      ..lineTo(frame.left, frame.bottom)
      ..lineTo(frame.left, frame.bottom - arm);
    canvas.drawPath(corners, bracket);

    final Offset center = frame.center;
    final Paint cross = Paint()
      ..color = tone.fade(0.7)
      ..strokeWidth = 1.2;
    canvas.drawLine(center.translate(-14, 0), center.translate(-4, 0), cross);
    canvas.drawLine(center.translate(4, 0), center.translate(14, 0), cross);
    canvas.drawLine(center.translate(0, -14), center.translate(0, -4), cross);
    canvas.drawLine(center.translate(0, 4), center.translate(0, 14), cross);

    final double t = sweep.value;
    final double y = frame.top + frame.height * (0.5 - 0.5 * math.cos(t * 2 * math.pi));
    final Rect band = Rect.fromLTWH(frame.left, y - 22, frame.width, 44);
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[tone.fade(0.0), tone.fade(0.28), tone.fade(0.0)],
        ).createShader(band),
    );
    canvas.drawLine(
      Offset(frame.left, y),
      Offset(frame.right, y),
      Paint()
        ..color = tone.fade(0.9)
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter oldDelegate) => oldDelegate.locked != locked;
}
