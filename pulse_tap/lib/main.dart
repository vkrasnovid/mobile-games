import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const PulseTapApp());
}

class PulseTapApp extends StatelessWidget {
  const PulseTapApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PULSE TAP',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: Colors.black,
      ),
      home: const GameScreen(),
    );
  }
}

// BPM progression: increases every 10 perfects
const List<double> bpmLevels = [60, 72, 86, 103, 124, 148, 180];

class Particle {
  double x, y, vx, vy;
  double life;
  double maxLife;
  Color color;
  double size;

  Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.life,
    required this.color,
    required this.size,
  }) : maxLife = life;

  void update(double dt) {
    x += vx * dt;
    y += vy * dt;
    life -= dt;
    vx *= 0.98;
    vy *= 0.98;
  }

  bool get isDead => life <= 0;
  double get opacity => (life / maxLife).clamp(0.0, 1.0);
}

class ExpandingRing {
  double radius;
  double maxRadius;
  double life;
  double maxLife;
  Color color;

  ExpandingRing({
    required this.radius,
    required this.maxRadius,
    required this.life,
    required this.color,
  }) : maxLife = life;

  void update(double dt) {
    life -= dt;
    radius += (maxRadius - radius) * dt * 3;
  }

  bool get isDead => life <= 0;
  double get opacity => (life / maxLife).clamp(0.0, 1.0);
}

enum TapResult { perfect, good, miss, none }

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  // Game state
  bool _isPlaying = false;
  bool _isGameOver = false;
  int _score = 0;
  int _highScore = 0;
  int _combo = 0;
  double _comboMultiplier = 1.0;
  int _perfectCount = 0;
  double _ringSize = 0.5; // 0.0 to 1.0, starts at 50%
  int _bpmIndex = 0;

  // Animation
  late AnimationController _pulseController;
  late AnimationController _shakeController;

  // Particles
  final List<Particle> _particles = [];
  final List<ExpandingRing> _expandingRings = [];
  final Random _random = Random();

  // Feedback text
  TapResult _lastResult = TapResult.none;
  double _resultOpacity = 0.0;
  double _resultScale = 1.0;

  // Background color shift
  double _bgHue = 0.75; // purple range

  // Miss flash
  double _missFlashOpacity = 0.0;

  // Frame ticker
  late AnimationController _tickController;
  double _lastTime = 0;

  @override
  void initState() {
    super.initState();
    _loadHighScore();

    // Pulse animation
    _pulseController = AnimationController(
      vsync: this,
      duration: _pulseDuration,
    );

    // Shake animation
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // Frame ticker for particles
    _tickController = AnimationController(
      vsync: this,
      duration: const Duration(days: 365),
    );
    _tickController.addListener(_onTick);
    _tickController.forward();
  }

  Duration get _pulseDuration {
    final bpm = bpmLevels[_bpmIndex.clamp(0, bpmLevels.length - 1)];
    return Duration(milliseconds: (60000 / bpm).round());
  }

  void _onTick() {
    final now = _tickController.lastElapsedDuration?.inMicroseconds ?? 0;
    final dt = (now - _lastTime) / 1000000.0;
    _lastTime = now.toDouble();

    if (dt <= 0 || dt > 0.1) return;

    // Update particles
    for (final p in _particles) {
      p.update(dt);
    }
    _particles.removeWhere((p) => p.isDead);

    // Update expanding rings
    for (final r in _expandingRings) {
      r.update(dt);
    }
    _expandingRings.removeWhere((r) => r.isDead);

    // Fade result text
    if (_resultOpacity > 0) {
      _resultOpacity = (_resultOpacity - dt * 2).clamp(0.0, 1.0);
      _resultScale += dt * 0.5;
    }

    // Fade miss flash
    if (_missFlashOpacity > 0) {
      _missFlashOpacity = (_missFlashOpacity - dt * 4).clamp(0.0, 1.0);
    }

    setState(() {});
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _highScore = prefs.getInt('highScore') ?? 0;
    });
  }

  Future<void> _saveHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('highScore', _highScore);
  }

  void _startGame() {
    setState(() {
      _isPlaying = true;
      _isGameOver = false;
      _score = 0;
      _combo = 0;
      _comboMultiplier = 1.0;
      _perfectCount = 0;
      _ringSize = 0.5;
      _bpmIndex = 0;
      _lastResult = TapResult.none;
      _resultOpacity = 0.0;
      _missFlashOpacity = 0.0;
      _particles.clear();
      _expandingRings.clear();
      _bgHue = 0.75;
    });

    _pulseController.duration = _pulseDuration;
    _pulseController.repeat(reverse: true);
  }

  void _gameOver() {
    _pulseController.stop();
    setState(() {
      _isPlaying = false;
      _isGameOver = true;
      if (_score > _highScore) {
        _highScore = _score;
        _saveHighScore();
      }
    });
  }

  void _onTap() {
    if (_isGameOver) {
      _startGame();
      return;
    }

    if (!_isPlaying) {
      _startGame();
      return;
    }

    HapticFeedback.lightImpact();

    // Pulse value: 0.0 = contracted, 1.0 = expanded
    final pulseValue = _pulseController.value;

    TapResult result;
    if (pulseValue >= 0.90) {
      result = TapResult.perfect;
    } else if (pulseValue >= 0.75) {
      result = TapResult.good;
    } else {
      result = TapResult.miss;
    }

    setState(() {
      _lastResult = result;
      _resultOpacity = 1.0;
      _resultScale = 1.0;
    });

    switch (result) {
      case TapResult.perfect:
        _onPerfect();
      case TapResult.good:
        _onGood();
      case TapResult.miss:
        _onMiss();
      case TapResult.none:
        break;
    }
  }

  void _onPerfect() {
    _combo++;
    _comboMultiplier = 1.0 + (_combo - 1) * 0.5;
    final points = (3 * _comboMultiplier).round();
    _score += points;
    _perfectCount++;
    _ringSize = (_ringSize + 0.03).clamp(0.0, 1.0);

    // BPM increase every 10 perfects
    final newBpmIndex = (_perfectCount ~/ 10).clamp(0, bpmLevels.length - 1);
    if (newBpmIndex != _bpmIndex) {
      _bpmIndex = newBpmIndex;
      _pulseController.duration = _pulseDuration;
    }

    // Background shift
    _bgHue = (0.75 + _combo * 0.01).clamp(0.75, 0.92);

    // Spawn particles
    _spawnPerfectParticles();
  }

  void _onGood() {
    _combo++;
    _score += 1;
    _ringSize = (_ringSize + 0.01).clamp(0.0, 1.0);
  }

  void _onMiss() {
    _combo = 0;
    _comboMultiplier = 1.0;
    _ringSize -= 0.15;
    _missFlashOpacity = 0.6;
    _bgHue = 0.75;

    // Screen shake
    _shakeController.reset();
    _shakeController.forward();

    if (_ringSize <= 0) {
      _ringSize = 0;
      _gameOver();
    }
  }

  void _spawnPerfectParticles() {
    final size = MediaQuery.of(context).size;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxRingRadius = size.width * 0.35;
    final currentRadius = maxRingRadius * _ringSize;

    // Particle burst
    for (int i = 0; i < 24; i++) {
      final angle = (i / 24) * pi * 2 + _random.nextDouble() * 0.3;
      final speed = 150 + _random.nextDouble() * 200;
      final isCyan = _random.nextBool();
      _particles.add(Particle(
        x: cx + cos(angle) * currentRadius,
        y: cy + sin(angle) * currentRadius,
        vx: cos(angle) * speed,
        vy: sin(angle) * speed,
        life: 0.6 + _random.nextDouble() * 0.4,
        color: isCyan ? const Color(0xFF00FFFF) : const Color(0xFFFF00FF),
        size: 2 + _random.nextDouble() * 3,
      ));
    }

    // Expanding ring
    _expandingRings.add(ExpandingRing(
      radius: currentRadius,
      maxRadius: currentRadius + 80,
      life: 0.5,
      color: const Color(0xFF00FFFF),
    ));
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _shakeController.dispose();
    _tickController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => _onTap(),
      behavior: HitTestBehavior.opaque,
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulseController, _shakeController]),
        builder: (context, _) {
          final size = MediaQuery.of(context).size;

          // Shake offset
          double shakeX = 0, shakeY = 0;
          if (_shakeController.isAnimating) {
            final progress = _shakeController.value;
            final decay = 1.0 - progress;
            shakeX = sin(progress * pi * 8) * 12 * decay;
            shakeY = cos(progress * pi * 6) * 8 * decay;
          }

          return Transform.translate(
            offset: Offset(shakeX, shakeY),
            child: Stack(
              children: [
                // Background
                CustomPaint(
                  size: size,
                  painter: _BackgroundPainter(
                    hue: _bgHue,
                    combo: _combo,
                  ),
                ),
                // Game canvas
                CustomPaint(
                  size: size,
                  painter: _GamePainter(
                    pulseValue: _isPlaying ? _pulseController.value : 0.5,
                    ringSize: _ringSize,
                    particles: _particles,
                    expandingRings: _expandingRings,
                    isPlaying: _isPlaying,
                  ),
                ),
                // Miss flash
                if (_missFlashOpacity > 0)
                  IgnorePointer(
                    child: Container(
                      width: size.width,
                      height: size.height,
                      color: Colors.red.withValues(alpha: _missFlashOpacity * 0.3),
                    ),
                  ),
                // UI overlay
                _buildUI(size),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildUI(Size size) {
    if (_isGameOver) {
      return _buildGameOverUI(size);
    }

    if (!_isPlaying) {
      return _buildStartUI(size);
    }

    return SafeArea(
      child: Column(
        children: [
          const SizedBox(height: 40),
          // Score
          Text(
            '$_score',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 56,
              fontWeight: FontWeight.w100,
              letterSpacing: 8,
            ),
          ),
          // Combo
          if (_combo > 1)
            Text(
              'x$_combo  ×${_comboMultiplier.toStringAsFixed(1)}',
              style: TextStyle(
                color: const Color(0xFF00FFFF).withValues(alpha: 0.9),
                fontSize: 22,
                fontWeight: FontWeight.w300,
                letterSpacing: 4,
              ),
            ),
          const Spacer(),
          // Tap result text
          if (_resultOpacity > 0)
            Opacity(
              opacity: _resultOpacity,
              child: Transform.scale(
                scale: _resultScale,
                child: Text(
                  _lastResult == TapResult.perfect
                      ? 'PERFECT'
                      : _lastResult == TapResult.good
                          ? 'GOOD'
                          : 'MISS',
                  style: TextStyle(
                    color: _lastResult == TapResult.perfect
                        ? const Color(0xFF00FFFF)
                        : _lastResult == TapResult.good
                            ? const Color(0xFFFF00FF)
                            : Colors.red,
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 8,
                  ),
                ),
              ),
            ),
          SizedBox(height: size.height * 0.18),
        ],
      ),
    );
  }

  Widget _buildStartUI(Size size) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ShaderMask(
            shaderCallback: (bounds) => const LinearGradient(
              colors: [Color(0xFFFF00FF), Color(0xFF00FFFF)],
            ).createShader(bounds),
            child: const Text(
              'PULSE TAP',
              style: TextStyle(
                color: Colors.white,
                fontSize: 48,
                fontWeight: FontWeight.w900,
                letterSpacing: 12,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (_highScore > 0)
            Text(
              'BEST: $_highScore',
              style: TextStyle(
                color: const Color(0xFF00FFFF).withValues(alpha: 0.6),
                fontSize: 18,
                fontWeight: FontWeight.w300,
                letterSpacing: 4,
              ),
            ),
          const SizedBox(height: 60),
          Text(
            'TAP TO START',
            style: TextStyle(
              color: const Color(0xFFFF00FF).withValues(alpha: 0.7),
              fontSize: 20,
              fontWeight: FontWeight.w300,
              letterSpacing: 6,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameOverUI(Size size) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'GAME OVER',
            style: TextStyle(
              color: Color(0xFFFF00FF),
              fontSize: 42,
              fontWeight: FontWeight.w900,
              letterSpacing: 8,
            ),
          ),
          const SizedBox(height: 30),
          Text(
            '$_score',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 72,
              fontWeight: FontWeight.w100,
              letterSpacing: 8,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'BEST: $_highScore',
            style: TextStyle(
              color: const Color(0xFF00FFFF).withValues(alpha: 0.7),
              fontSize: 22,
              fontWeight: FontWeight.w300,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 60),
          Text(
            'TAP TO RETRY',
            style: TextStyle(
              color: const Color(0xFFFF00FF).withValues(alpha: 0.7),
              fontSize: 20,
              fontWeight: FontWeight.w300,
              letterSpacing: 6,
            ),
          ),
        ],
      ),
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  final double hue;
  final int combo;

  _BackgroundPainter({required this.hue, required this.combo});

  @override
  void paint(Canvas canvas, Size size) {
    // Radial gradient background that shifts with combo
    final brightness = (0.02 + combo * 0.003).clamp(0.02, 0.12);
    final bgColor =
        HSVColor.fromAHSV(1.0, hue * 360, 0.8, brightness).toColor();

    final gradient = RadialGradient(
      center: Alignment.center,
      radius: 0.8,
      colors: [bgColor, Colors.black],
    );

    final paint = Paint()
      ..shader = gradient.createShader(
        Rect.fromLTWH(0, 0, size.width, size.height),
      );

    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) =>
      old.hue != hue || old.combo != combo;
}

class _GamePainter extends CustomPainter {
  final double pulseValue;
  final double ringSize;
  final List<Particle> particles;
  final List<ExpandingRing> expandingRings;
  final bool isPlaying;

  _GamePainter({
    required this.pulseValue,
    required this.ringSize,
    required this.particles,
    required this.expandingRings,
    required this.isPlaying,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxRadius = size.width * 0.35;

    if (!isPlaying && expandingRings.isEmpty && particles.isEmpty) return;

    // Draw expanding rings (from perfect taps)
    for (final ring in expandingRings) {
      final paint = Paint()
        ..color = ring.color.withValues(alpha: ring.opacity * 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0 * ring.opacity;
      canvas.drawCircle(Offset(cx, cy), ring.radius, paint);
    }

    if (isPlaying) {
      final currentMaxRadius = maxRadius * ringSize;
      final pulseRadius = currentMaxRadius * (0.3 + 0.7 * pulseValue);

      // Outer glow
      final glowPaint = Paint()
        ..color = const Color(0xFFFF00FF)
            .withValues(alpha: 0.1 + pulseValue * 0.15)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30);
      canvas.drawCircle(Offset(cx, cy), pulseRadius + 10, glowPaint);

      // Main ring
      final ringPaint = Paint()
        ..color = const Color(0xFFFF00FF)
            .withValues(alpha: 0.6 + pulseValue * 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 + pulseValue * 2.0;
      canvas.drawCircle(Offset(cx, cy), pulseRadius, ringPaint);

      // Inner ring (chromatic aberration effect — cyan offset)
      final innerPaint = Paint()
        ..color = const Color(0xFF00FFFF)
            .withValues(alpha: 0.2 + pulseValue * 0.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawCircle(
          Offset(cx + 2, cy + 1), pulseRadius - 4, innerPaint);

      // Outer chromatic ring
      final outerChromePaint = Paint()
        ..color = const Color(0xFF00FFFF)
            .withValues(alpha: 0.1 + pulseValue * 0.15)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      canvas.drawCircle(
          Offset(cx - 1.5, cy - 1), pulseRadius + 4, outerChromePaint);

      // Tap zone indicator (subtle ring at 90% expansion)
      if (ringSize > 0.1) {
        final tapZoneRadius = currentMaxRadius * (0.3 + 0.7 * 0.90);
        final tapZonePaint = Paint()
          ..color = const Color(0xFFFF00FF).withValues(alpha: 0.08)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0;
        canvas.drawCircle(Offset(cx, cy), tapZoneRadius, tapZonePaint);
      }

      // Center dot
      final dotPaint = Paint()
        ..color =
            const Color(0xFF00FFFF).withValues(alpha: 0.4 + pulseValue * 0.3);
      canvas.drawCircle(Offset(cx, cy), 3, dotPaint);
    }

    // Draw particles
    for (final p in particles) {
      final paint = Paint()
        ..color = p.color.withValues(alpha: p.opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      canvas.drawCircle(Offset(p.x, p.y), p.size * p.opacity, paint);
    }
  }

  @override
  bool shouldRepaint(_GamePainter old) => true;
}
