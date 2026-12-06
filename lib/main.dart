import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'يد التحكم',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xFF00E5FF),
        scaffoldBackgroundColor: const Color(0xFF0D1117),
        fontFamily: 'Roboto',
        useMaterial3: true,
      ),
      locale: const Locale('ar'),
      home: const GamepadScreen(),
    );
  }
}

class GamepadScreen extends StatefulWidget {
  const GamepadScreen({super.key});

  @override
  State<GamepadScreen> createState() => _GamepadScreenState();
}

class _GamepadScreenState extends State<GamepadScreen> {
  static const MethodChannel _channel = MethodChannel('com.hisense.gamepad/hid');

  bool _isConnected = false;
  bool _isInitializing = false;
  String _status = 'غير متصل';
  String? _deviceName;

  // Input state
  int _buttons = 0; // bitfield
  int _hat = 8; // 8 = neutral
  int _lx = 0; // -127..127
  int _ly = 0;
  int _rx = 0;
  int _ry = 0;
  int _lt = 0; // 0..255
  int _rt = 0;

  // Button bits (standard order for many descriptors)
  static const int BTN_A = 1 << 0;
  static const int BTN_B = 1 << 1;
  static const int BTN_X = 1 << 2;
  static const int BTN_Y = 1 << 3;
  static const int BTN_L1 = 1 << 4;
  static const int BTN_R1 = 1 << 5;
  static const int BTN_L2 = 1 << 6;
  static const int BTN_R2 = 1 << 7;
  static const int BTN_SELECT = 1 << 8;
  static const int BTN_START = 1 << 9;
  static const int BTN_L3 = 1 << 10;
  static const int BTN_R3 = 1 << 11;
  static const int BTN_HOME = 1 << 12;

  Timer? _sendTimer;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
    // Send reports at ~60Hz when active
    _sendTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (_isConnected) _sendReport();
    });
  }

  @override
  void dispose() {
    _sendTimer?.cancel();
    super.dispose();
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.bluetooth,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();
  }

  Future<void> _toggleConnection() async {
    if (_isConnected) {
      try {
        await _channel.invokeMethod('disconnect');
        setState(() {
          _isConnected = false;
          _status = 'غير متصل';
          _deviceName = null;
        });
      } catch (e) {
        setState(() => _status = 'خطأ في الفصل');
      }
      return;
    }

    setState(() {
      _isInitializing = true;
      _status = 'جاري التهيئة...';
    });

    try {
      final result = await _channel.invokeMethod('startHid');
      if (result == true) {
        setState(() {
          _isConnected = true;
          _status = 'جاهز - ابحث عن الجهاز من التلفاز';
          _isInitializing = false;
        });
        // Poll for connection
        _pollConnection();
      } else {
        setState(() {
          _status = 'فشل التهيئة - تأكد من دعم البلوتوث HID';
          _isInitializing = false;
        });
      }
    } on PlatformException catch (e) {
      setState(() {
        _status = 'خطأ: ${e.message}';
        _isInitializing = false;
      });
    }
  }

  Future<void> _pollConnection() async {
    for (int i = 0; i < 30; i++) {
      await Future.delayed(const Duration(seconds: 1));
      if (!_isConnected) return;
      try {
        final info = await _channel.invokeMethod('getConnectedDevice');
        if (info != null && info is Map) {
          setState(() {
            _deviceName = info['name'] as String? ?? info['address'] as String?;
            _status = 'متصل: $_deviceName';
          });
          return;
        }
      } catch (_) {}
    }
  }

  void _sendReport() {
    // Build report matching the native descriptor
    // Format: buttons(2 bytes) + hat(1) + lx ly rx ry lt rt (6) = ~9 bytes typical
    final data = <int>[
      _buttons & 0xFF,
      (_buttons >> 8) & 0xFF,
      _hat,
      _lx & 0xFF,
      _ly & 0xFF,
      _rx & 0xFF,
      _ry & 0xFF,
      _lt,
      _rt,
    ];
    _channel.invokeMethod('sendReport', {'data': data});
  }

  void _setButton(int mask, bool pressed) {
    setState(() {
      if (pressed) {
        _buttons |= mask;
      } else {
        _buttons &= ~mask;
      }
    });
  }

  void _setHat(int value) {
    setState(() => _hat = value);
  }

  void _setLeftStick(double x, double y) {
    setState(() {
      _lx = (x * 127).round().clamp(-127, 127);
      _ly = (y * 127).round().clamp(-127, 127);
    });
  }

  void _setRightStick(double x, double y) {
    setState(() {
      _rx = (x * 127).round().clamp(-127, 127);
      _ry = (y * 127).round().clamp(-127, 127);
    });
  }

  void _setTrigger(bool left, double value) {
    setState(() {
      if (left) {
        _lt = (value * 255).round().clamp(0, 255);
        if (value > 0.1) {
          _buttons |= BTN_L2;
        } else {
          _buttons &= ~BTN_L2;
        }
      } else {
        _rt = (value * 255).round().clamp(0, 255);
        if (value > 0.1) {
          _buttons |= BTN_R2;
        } else {
          _buttons &= ~BTN_R2;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: const Color(0xFF161B22),
              child: Row(
                children: [
                  Icon(
                    _isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
                    color: _isConnected ? Colors.greenAccent : Colors.redAccent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _status,
                      style: const TextStyle(fontSize: 14, color: Colors.white70),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ElevatedButton(
                    onPressed: _isInitializing ? null : _toggleConnection,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isConnected ? Colors.redAccent : const Color(0xFF00E5FF),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    ),
                    child: Text(_isConnected ? 'إيقاف' : 'تشغيل اليد'),
                  ),
                ],
              ),
            ),
            // Gamepad area
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: Row(
                  children: [
                    // Left side: Stick + D-pad + shoulders
                    Expanded(
                      flex: 3,
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildShoulder('L1', BTN_L1),
                              _buildTrigger('LT', true),
                            ],
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(child: _buildJoystick(true)),
                                Expanded(child: _buildDPad()),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Center: Select Start Home
                    Expanded(
                      flex: 1,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _buildSmallButton('SELECT', BTN_SELECT),
                          const SizedBox(height: 12),
                          _buildSmallButton('HOME', BTN_HOME),
                          const SizedBox(height: 12),
                          _buildSmallButton('START', BTN_START),
                        ],
                      ),
                    ),
                    // Right side: ABXY + Stick + shoulders
                    Expanded(
                      flex: 3,
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildTrigger('RT', false),
                              _buildShoulder('R1', BTN_R1),
                            ],
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(child: _buildFaceButtons()),
                                Expanded(child: _buildJoystick(false)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShoulder(String label, int mask) {
    return GestureDetector(
      onTapDown: (_) => _setButton(mask, true),
      onTapUp: (_) => _setButton(mask, false),
      onTapCancel: () => _setButton(mask, false),
      child: Container(
        width: 70,
        height: 36,
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: (_buttons & mask) != 0 ? const Color(0xFF00E5FF) : const Color(0xFF21262D),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        alignment: Alignment.center,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      ),
    );
  }

  Widget _buildTrigger(String label, bool left) {
    return GestureDetector(
      onTapDown: (_) => _setTrigger(left, 1.0),
      onTapUp: (_) => _setTrigger(left, 0.0),
      onTapCancel: () => _setTrigger(left, 0.0),
      child: Container(
        width: 70,
        height: 36,
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: (left ? _lt : _rt) > 0 ? const Color(0xFFFF6B00) : const Color(0xFF21262D),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        alignment: Alignment.center,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
      ),
    );
  }

  Widget _buildSmallButton(String label, int mask) {
    return GestureDetector(
      onTapDown: (_) => _setButton(mask, true),
      onTapUp: (_) => _setButton(mask, false),
      onTapCancel: () => _setButton(mask, false),
      child: Container(
        width: 64,
        height: 32,
        decoration: BoxDecoration(
          color: (_buttons & mask) != 0 ? Colors.white : const Color(0xFF30363D),
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.bold,
            color: (_buttons & mask) != 0 ? Colors.black : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _buildFaceButtons() {
    return Center(
      child: SizedBox(
        width: 140,
        height: 140,
        child: Stack(
          children: [
            Positioned(top: 0, left: 50, child: _faceBtn('Y', BTN_Y, Colors.yellow)),
            Positioned(bottom: 0, left: 50, child: _faceBtn('A', BTN_A, Colors.green)),
            Positioned(left: 0, top: 50, child: _faceBtn('X', BTN_X, Colors.blue)),
            Positioned(right: 0, top: 50, child: _faceBtn('B', BTN_B, Colors.red)),
          ],
        ),
      ),
    );
  }

  Widget _faceBtn(String label, int mask, Color color) {
    final pressed = (_buttons & mask) != 0;
    return GestureDetector(
      onTapDown: (_) => _setButton(mask, true),
      onTapUp: (_) => _setButton(mask, false),
      onTapCancel: () => _setButton(mask, false),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: pressed ? color : color.withOpacity(0.25),
          border: Border.all(color: color, width: 2),
          boxShadow: pressed
              ? [BoxShadow(color: color.withOpacity(0.6), blurRadius: 12)]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontWeight: FontWeight.bold, color: pressed ? Colors.black : color)),
      ),
    );
  }

  Widget _buildDPad() {
    return Center(
      child: SizedBox(
        width: 130,
        height: 130,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Up
            Positioned(
              top: 0,
              child: _dpadBtn(Icons.arrow_drop_up, 0),
            ),
            // Down
            Positioned(
              bottom: 0,
              child: _dpadBtn(Icons.arrow_drop_down, 4),
            ),
            // Left
            Positioned(
              left: 0,
              child: _dpadBtn(Icons.arrow_left, 6),
            ),
            // Right
            Positioned(
              right: 0,
              child: _dpadBtn(Icons.arrow_right, 2),
            ),
            // Center
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF30363D),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dpadBtn(IconData icon, int hatValue) {
    return GestureDetector(
      onTapDown: (_) => _setHat(hatValue),
      onTapUp: (_) => _setHat(8),
      onTapCancel: () => _setHat(8),
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: _hat == hatValue ? const Color(0xFF00E5FF) : const Color(0xFF21262D),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: Colors.white, size: 32),
      ),
    );
  }

  Widget _buildJoystick(bool left) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.maxWidth < constraints.maxHeight
            ? constraints.maxWidth * 0.85
            : constraints.maxHeight * 0.85;
        return Center(
          child: JoystickWidget(
            size: size,
            onChanged: (x, y) {
              if (left) {
                _setLeftStick(x, y);
              } else {
                _setRightStick(x, y);
              }
            },
            onL3: left
                ? (pressed) => _setButton(BTN_L3, pressed)
                : (pressed) => _setButton(BTN_R3, pressed),
          ),
        );
      },
    );
  }
}

class JoystickWidget extends StatefulWidget {
  final double size;
  final void Function(double x, double y) onChanged;
  final void Function(bool pressed) onL3;

  const JoystickWidget({
    super.key,
    required this.size,
    required this.onChanged,
    required this.onL3,
  });

  @override
  State<JoystickWidget> createState() => _JoystickWidgetState();
}

class _JoystickWidgetState extends State<JoystickWidget> {
  Offset _offset = Offset.zero;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final radius = widget.size / 2;
    final knobRadius = radius * 0.35;

    return GestureDetector(
      onPanStart: (d) {
        _update(d.localPosition, radius);
        setState(() => _pressed = true);
      },
      onPanUpdate: (d) => _update(d.localPosition, radius),
      onPanEnd: (_) {
        setState(() {
          _offset = Offset.zero;
          _pressed = false;
        });
        widget.onChanged(0, 0);
      },
      onPanCancel: () {
        setState(() {
          _offset = Offset.zero;
          _pressed = false;
        });
        widget.onChanged(0, 0);
      },
      onTapDown: (_) => widget.onL3(true),
      onTapUp: (_) => widget.onL3(false),
      onTapCancel: () => widget.onL3(false),
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF161B22),
          border: Border.all(color: Colors.white24, width: 2),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Base cross
            Container(
              width: 2,
              height: widget.size * 0.5,
              color: Colors.white12,
            ),
            Container(
              width: widget.size * 0.5,
              height: 2,
              color: Colors.white12,
            ),
            // Knob
            Transform.translate(
              offset: _offset,
              child: Container(
                width: knobRadius * 2,
                height: knobRadius * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _pressed ? const Color(0xFF00E5FF) : const Color(0xFF30363D),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black54,
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _update(Offset local, double radius) {
    final center = Offset(radius, radius);
    var delta = local - center;
    final maxDist = radius * 0.55;
    if (delta.distance > maxDist) {
      delta = Offset.fromDirection(delta.direction, maxDist);
    }
    setState(() => _offset = delta);
    final nx = (delta.dx / maxDist).clamp(-1.0, 1.0);
    final ny = (delta.dy / maxDist).clamp(-1.0, 1.0);
    widget.onChanged(nx, ny);
  }
}
