import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// === COLORS ===
const Color kRed = Color(0xFFFF4757);
const Color kBlue = Color(0xFF3742FA);
const Color kGreen = Color(0xFF2ED573);
const Color kYellow = Color(0xFFFFC312);
const Color kBg = Color(0xFF000000);
const List<Color> kColors = [kRed, kBlue, kGreen, kYellow];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ColorSurgeApp());
}

class ColorSurgeApp extends StatelessWidget {
  const ColorSurgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Color Surge',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const GamePage(),
    );
  }
}

// === DATA CLASSES ===

class Gate {
  final double y;
  final double radius;
  final List<int> segments; // indices into kColors, length 2-4
  final double spinSpeed; // radians per second
  final bool clockwise;
  double rotation = 0;
  bool passed = false;

  Gate({
    required this.y,
    required this.segments,
    required this.spinSpeed,
    required this.clockwise,
    this.radius = 60,
  });
}

class Star {
  final double x;
  final double y;
  bool collected = false;

  Star({required this.x, required this.y});
}

class ColorSwitcher {
  final double y;
  final int colorIndex;
  bool collected = false;

  ColorSwitcher({required this.y, required this.colorIndex});
}

class Particle {
  double x, y, vx, vy;
  double life;
  final Color color;
  final double size;

  Particle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    this.life = 1.0,
    this.size = 3.0,
  });
}

// === GAME STATE ===
enum GameState { waiting, playing, dead }

class GamePage extends StatefulWidget {
  const GamePage({super.key});

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin {
  late AnimationController _ticker;
  double _lastTime = 0;

  // Ball
  double ballX = 0;
  double ballY = 0;
  double ballVelocity = 0;
  int ballColorIndex = 0;
  static const double ballRadius = 12;
  static const double gravity = 980;
  static const double jumpImpulse = -520;

  // Camera
  double cameraY = 0;
  double highestBallY = 0;

  // Game
  GameState gameState = GameState.waiting;
  int score = 0;
  int highScore = 0;
  int gatesPassed = 0;

  // World objects
  final List<Gate> gates = [];
  final List<Star> stars = [];
  final List<ColorSwitcher> colorSwitchers = [];
  final List<Particle> particles = [];
  final List<Particle> sparkles = [];
  double nextGateY = 0;
  static const double gateSpacing = 280;

  // Effects
  double screenShake = 0;
  double colorFlashTimer = 0;
  double deathFlashTimer = 0;
  double bgHueShift = 0;

  // Gate pass glow effect
  double gatePassGlow = 0;
  Color gatePassGlowColor = kRed;

  final Random _rng = Random();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _loadHighScore();
    _ticker =
        AnimationController(vsync: this, duration: const Duration(days: 1));
    _ticker.addListener(_onTick);
    _ticker.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _resetGame();
    }
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      highScore = prefs.getInt('color_surge_high') ?? 0;
    });
  }

  Future<void> _saveHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('color_surge_high', highScore);
  }

  void _resetGame() {
    final size = MediaQuery.of(context).size;
    ballX = size.width / 2;
    ballY = size.height * 0.75;
    ballVelocity = 0;
    ballColorIndex = _rng.nextInt(4);
    cameraY = 0;
    highestBallY = ballY;
    score = 0;
    gatesPassed = 0;
    gates.clear();
    stars.clear();
    colorSwitchers.clear();
    particles.clear();
    sparkles.clear();
    screenShake = 0;
    colorFlashTimer = 0;
    deathFlashTimer = 0;
    gatePassGlow = 0;
    bgHueShift = 0;
    nextGateY = ballY - 350;
    _generateGates(size);
  }

  void _generateGates(Size size) {
    final centerX = size.width / 2;
    while (nextGateY > cameraY - size.height * 2) {
      final gateIndex = gates.length;
      final baseSpeed = 1.2 + (gateIndex ~/ 5) * 0.25;
      final speed = baseSpeed + _rng.nextDouble() * 0.5;

      // Segment count: mostly 4, occasionally 3 or 2
      int segCount = 4;
      if (gateIndex > 3) {
        final r = _rng.nextDouble();
        if (r < 0.12) {
          segCount = 2;
        } else if (r < 0.30) {
          segCount = 3;
        }
      }

      List<int> segments;
      if (segCount == 4) {
        segments = [0, 1, 2, 3];
        segments.shuffle(_rng);
      } else {
        final available = List.generate(4, (i) => i)..shuffle(_rng);
        segments = available.sublist(0, segCount);
      }

      gates.add(Gate(
        y: nextGateY,
        segments: segments,
        spinSpeed: speed,
        clockwise: _rng.nextBool(),
        radius: 55 + _rng.nextDouble() * 15,
      ));

      // Star between gates
      if (_rng.nextDouble() < 0.45) {
        final starOffset = (_rng.nextDouble() - 0.5) * size.width * 0.5;
        stars.add(Star(
          x: centerX + starOffset,
          y: nextGateY + gateSpacing * 0.5,
        ));
      }

      // Color switcher (less common)
      if (_rng.nextDouble() < 0.12 && gateIndex > 2) {
        colorSwitchers.add(ColorSwitcher(
          y: nextGateY + gateSpacing * 0.35,
          colorIndex: _rng.nextInt(4),
        ));
      }

      nextGateY -= gateSpacing;
    }
  }

  void _onTick() {
    final time = _ticker.lastElapsedDuration?.inMicroseconds ?? 0;
    final now = time / 1e6;
    final dt = (now - _lastTime).clamp(0.0, 0.05);
    _lastTime = now;
    if (dt <= 0) return;
    setState(() => _update(dt));
  }

  void _update(double dt) {
    // Always spin gates
    _updateGateRotations(dt);

    if (gameState == GameState.waiting) return;

    if (gameState == GameState.dead) {
      _updateParticles(dt);
      _updateSparkles(dt);
      screenShake = (screenShake - dt * 40).clamp(0.0, 20.0);
      deathFlashTimer = (deathFlashTimer - dt * 4).clamp(0.0, 1.0);
      return;
    }

    // === Playing ===
    final size = MediaQuery.of(context).size;

    // Ball physics
    ballVelocity += gravity * dt;
    ballY += ballVelocity * dt;

    // Keep ball horizontally centered
    ballX = size.width / 2;

    // Camera follows ball upward
    if (ballY < highestBallY) {
      highestBallY = ballY;
    }
    final targetCameraY = highestBallY - size.height * 0.65;
    cameraY += (targetCameraY - cameraY) * 4 * dt;

    // Generate more gates
    _generateGates(size);

    // Effects timers
    colorFlashTimer = (colorFlashTimer - dt * 5).clamp(0.0, 1.0);
    gatePassGlow = (gatePassGlow - dt * 4).clamp(0.0, 1.0);
    bgHueShift = (score * 2.0) % 360;

    // Collisions
    _checkGateCollisions(size);
    _checkStarCollection();
    _checkColorSwitcherCollection(size);

    // Update particles
    _updateParticles(dt);
    _updateSparkles(dt);

    // Ball fell below screen
    if (ballY > cameraY + size.height + 100) {
      _die();
    }
  }

  void _updateGateRotations(double dt) {
    for (final gate in gates) {
      final dir = gate.clockwise ? 1.0 : -1.0;
      gate.rotation += dir * gate.spinSpeed * dt;
    }
  }

  void _checkGateCollisions(Size size) {
    final centerX = size.width / 2;

    for (final gate in gates) {
      if (gate.passed) continue;

      final dy = ballY - gate.y;
      final dx = ballX - centerX;
      final dist = sqrt(dx * dx + dy * dy);

      // Check if ball is crossing through the gate ring
      final ringInner = gate.radius - 8;
      final ringOuter = gate.radius + 8;

      if (dist >= ringInner - ballRadius && dist <= ringOuter + ballRadius) {
        // Ball is in the gate zone
        // Determine which segment the ball is in
        double angle = atan2(dy, dx) - gate.rotation;
        angle = angle % (2 * pi);
        if (angle < 0) angle += 2 * pi;

        final segCount = gate.segments.length;
        final segAngle = 2 * pi / segCount;
        final segIndex = (angle / segAngle).floor() % segCount;
        final hitColorIndex = gate.segments[segIndex];

        if (hitColorIndex == ballColorIndex) {
          // Safe — pass through
          if (ballVelocity < 0 && dy.abs() < 15) {
            gate.passed = true;
            _onGatePassed(gate);
          }
        } else {
          // Wrong color — death
          if (dy.abs() < ballRadius + 8) {
            _die();
            return;
          }
        }
      }
    }
  }

  void _onGatePassed(Gate gate) {
    gatesPassed++;
    score++;

    // Gate pass glow
    gatePassGlow = 1.0;
    gatePassGlowColor = kColors[ballColorIndex];

    // Change ball color randomly
    int newColor;
    do {
      newColor = _rng.nextInt(4);
    } while (newColor == ballColorIndex);
    ballColorIndex = newColor;
    colorFlashTimer = 1.0;

    HapticFeedback.lightImpact();

    // Ensure upcoming gates have ball color available (fairness)
    for (final g in gates) {
      if (!g.passed &&
          g.segments.length < 4 &&
          !g.segments.contains(ballColorIndex)) {
        g.segments[_rng.nextInt(g.segments.length)] = ballColorIndex;
      }
    }
  }

  void _checkStarCollection() {
    for (final star in stars) {
      if (star.collected) continue;
      final dx = ballX - star.x;
      final dy = ballY - star.y;
      if (dx * dx + dy * dy < 900) {
        star.collected = true;
        score += 5;
        HapticFeedback.selectionClick();
        // Sparkle burst
        for (int i = 0; i < 12; i++) {
          final angle = _rng.nextDouble() * 2 * pi;
          final speed = 40 + _rng.nextDouble() * 80;
          sparkles.add(Particle(
            x: star.x,
            y: star.y,
            vx: cos(angle) * speed,
            vy: sin(angle) * speed,
            color: kYellow,
            life: 0.8,
            size: 2 + _rng.nextDouble() * 2,
          ));
        }
      }
    }
  }

  void _checkColorSwitcherCollection(Size size) {
    final centerX = size.width / 2;
    for (final cs in colorSwitchers) {
      if (cs.collected) continue;
      final dx = ballX - centerX;
      final dy = ballY - cs.y;
      if (dx * dx + dy * dy < 900) {
        cs.collected = true;
        ballColorIndex = cs.colorIndex;
        colorFlashTimer = 1.0;
        HapticFeedback.selectionClick();
        // Ensure fairness for upcoming gates
        for (final g in gates) {
          if (!g.passed &&
              g.segments.length < 4 &&
              !g.segments.contains(ballColorIndex)) {
            g.segments[_rng.nextInt(g.segments.length)] = ballColorIndex;
          }
        }
      }
    }
  }

  void _die() {
    if (gameState == GameState.dead) return;
    gameState = GameState.dead;
    screenShake = 15;
    deathFlashTimer = 1.0;
    HapticFeedback.heavyImpact();

    // Death particle burst
    final color = kColors[ballColorIndex];
    for (int i = 0; i < 25; i++) {
      final angle = _rng.nextDouble() * 2 * pi;
      final speed = 80 + _rng.nextDouble() * 200;
      particles.add(Particle(
        x: ballX,
        y: ballY,
        vx: cos(angle) * speed,
        vy: sin(angle) * speed - 100,
        color: color,
        life: 0.8 + _rng.nextDouble() * 0.5,
        size: 2 + _rng.nextDouble() * 4,
      ));
    }

    if (score > highScore) {
      highScore = score;
      _saveHighScore();
    }
  }

  void _updateParticles(double dt) {
    for (int i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += gravity * 0.5 * dt;
      p.life -= dt;
      if (p.life <= 0) particles.removeAt(i);
    }
  }

  void _updateSparkles(double dt) {
    for (int i = sparkles.length - 1; i >= 0; i--) {
      final s = sparkles[i];
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      s.life -= dt * 1.5;
      if (s.life <= 0) sparkles.removeAt(i);
    }
  }

  void _onTap() {
    if (gameState == GameState.waiting) {
      gameState = GameState.playing;
      ballVelocity = jumpImpulse;
      HapticFeedback.lightImpact();
      return;
    }
    if (gameState == GameState.dead) {
      gameState = GameState.waiting;
      _resetGame();
      return;
    }
    // Playing — jump
    ballVelocity = jumpImpulse;
    HapticFeedback.lightImpact();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: GestureDetector(
        onTapDown: (_) => _onTap(),
        behavior: HitTestBehavior.opaque,
        child: CustomPaint(
          painter: GamePainter(state: this),
          size: Size.infinite,
        ),
      ),
    );
  }
}

// === PAINTER ===

class GamePainter extends CustomPainter {
  final _GamePageState state;

  GamePainter({required this.state});

  @override
  void paint(Canvas canvas, Size size) {
    // Background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = kBg,
    );

    // Subtle background hue glow
    if (state.score > 0) {
      final hue = state.bgHueShift % 360;
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width / 2, size.height / 2),
            size.height * 0.8,
            [
              HSLColor.fromAHSL(0.06, hue, 0.8, 0.3).toColor(),
              Colors.transparent,
            ],
          ),
      );
    }

    // Death flash overlay
    if (state.deathFlashTimer > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()
          ..color = Colors.white.withValues(alpha: state.deathFlashTimer * 0.3),
      );
    }

    canvas.save();

    // Screen shake
    if (state.screenShake > 0) {
      final rng = Random();
      canvas.translate(
        (rng.nextDouble() - 0.5) * state.screenShake * 2,
        (rng.nextDouble() - 0.5) * state.screenShake * 2,
      );
    }

    // Camera
    canvas.translate(0, -state.cameraY);

    final centerX = size.width / 2;

    // Draw gates
    for (final gate in state.gates) {
      _drawGate(canvas, gate, centerX);
    }

    // Draw stars
    for (final star in state.stars) {
      if (!star.collected) _drawStar(canvas, star);
    }

    // Draw color switchers
    for (final cs in state.colorSwitchers) {
      if (!cs.collected) _drawColorSwitcher(canvas, cs, centerX);
    }

    // Draw ball
    if (state.gameState != GameState.dead) {
      _drawBall(canvas);
    }

    // Draw particles
    for (final p in state.particles) {
      canvas.drawCircle(
        Offset(p.x, p.y),
        p.size * p.life.clamp(0.0, 1.0),
        Paint()..color = p.color.withValues(alpha: p.life.clamp(0.0, 1.0)),
      );
    }

    // Draw sparkles
    for (final s in state.sparkles) {
      canvas.drawCircle(
        Offset(s.x, s.y),
        s.size * s.life.clamp(0.0, 1.0),
        Paint()..color = s.color.withValues(alpha: s.life.clamp(0.0, 1.0)),
      );
    }

    canvas.restore();

    // HUD (fixed on screen)
    _drawHUD(canvas, size);
  }

  void _drawGate(Canvas canvas, Gate gate, double centerX) {
    final segCount = gate.segments.length;
    final segAngle = 2 * pi / segCount;
    const gapAngle = 0.08;

    canvas.save();
    canvas.translate(centerX, gate.y);
    canvas.rotate(gate.rotation);

    for (int i = 0; i < segCount; i++) {
      final color = kColors[gate.segments[i]];
      final startAngle = i * segAngle + gapAngle;
      final sweepAngle = segAngle - gapAngle * 2;

      // Outer glow
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: gate.radius),
        startAngle,
        sweepAngle,
        false,
        Paint()
          ..color = color.withValues(alpha: 0.15)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 24
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );

      // Main arc
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: gate.radius),
        startAngle,
        sweepAngle,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round,
      );
    }

    canvas.restore();
  }

  void _drawBall(Canvas canvas) {
    final color = kColors[state.ballColorIndex];
    final pos = Offset(state.ballX, state.ballY);

    // Outer glow
    canvas.drawCircle(
      pos,
      _GamePageState.ballRadius * 3,
      Paint()
        ..shader = ui.Gradient.radial(
          pos,
          _GamePageState.ballRadius * 3,
          [color.withValues(alpha: 0.4), Colors.transparent],
        ),
    );

    // Color change flash
    if (state.colorFlashTimer > 0.5) {
      final a = ((state.colorFlashTimer - 0.5) * 2).clamp(0.0, 1.0);
      canvas.drawCircle(
        pos,
        _GamePageState.ballRadius * 1.5,
        Paint()..color = Colors.white.withValues(alpha: a * 0.8),
      );
    }

    // Ball body
    canvas.drawCircle(pos, _GamePageState.ballRadius, Paint()..color = color);

    // Inner highlight
    canvas.drawCircle(
      pos,
      _GamePageState.ballRadius,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(state.ballX - 3, state.ballY - 3),
          _GamePageState.ballRadius,
          [Colors.white.withValues(alpha: 0.3), Colors.transparent],
        ),
    );
  }

  void _drawStar(Canvas canvas, Star star) {
    final center = Offset(star.x, star.y);

    // Glow
    canvas.drawCircle(
      center,
      20,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          20,
          [kYellow.withValues(alpha: 0.3), Colors.transparent],
        ),
    );

    // Star shape
    final path = Path();
    const points = 5;
    const outerR = 10.0;
    const innerR = 4.5;
    for (int i = 0; i < points * 2; i++) {
      final angle = (i * pi / points) - pi / 2;
      final r = i.isEven ? outerR : innerR;
      final x = star.x + cos(angle) * r;
      final y = star.y + sin(angle) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = kYellow);
  }

  void _drawColorSwitcher(Canvas canvas, ColorSwitcher cs, double centerX) {
    final color = kColors[cs.colorIndex];
    final center = Offset(centerX, cs.y);

    // Glow
    canvas.drawCircle(
      center,
      25,
      Paint()
        ..shader = ui.Gradient.radial(
          center,
          25,
          [color.withValues(alpha: 0.2), Colors.transparent],
        ),
    );

    // Ring
    canvas.drawCircle(
      center,
      15,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4,
    );

    // Inner dot
    canvas.drawCircle(center, 5, Paint()..color = color);
  }

  void _drawHUD(Canvas canvas, Size size) {
    // Score
    _drawText(
      canvas,
      '${state.score}',
      Offset(size.width / 2, 60),
      48,
      Colors.white.withValues(alpha: 0.9),
      fontWeight: FontWeight.w200,
      letterSpacing: 2,
      center: true,
    );

    // High score
    if (state.highScore > 0) {
      _drawText(
        canvas,
        'BEST ${state.highScore}',
        Offset(size.width / 2, 115),
        14,
        Colors.white.withValues(alpha: 0.4),
        fontWeight: FontWeight.w300,
        letterSpacing: 3,
        center: true,
      );
    }

    // Waiting state
    if (state.gameState == GameState.waiting) {
      _drawText(
        canvas,
        'COLOR SURGE',
        Offset(size.width / 2, size.height * 0.35),
        32,
        Colors.white.withValues(alpha: 0.9),
        fontWeight: FontWeight.w100,
        letterSpacing: 8,
        center: true,
      );
      _drawText(
        canvas,
        'TAP TO START',
        Offset(size.width / 2, size.height * 0.35 + 50),
        16,
        Colors.white.withValues(alpha: 0.5),
        fontWeight: FontWeight.w300,
        letterSpacing: 4,
        center: true,
      );
    }

    // Dead state
    if (state.gameState == GameState.dead) {
      _drawText(
        canvas,
        'TAP TO RETRY',
        Offset(size.width / 2, size.height * 0.6),
        18,
        Colors.white.withValues(alpha: 0.6),
        fontWeight: FontWeight.w300,
        letterSpacing: 4,
        center: true,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset position,
    double fontSize,
    Color color, {
    FontWeight fontWeight = FontWeight.normal,
    double letterSpacing = 0,
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: fontSize,
          fontWeight: fontWeight,
          letterSpacing: letterSpacing,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final offset =
        center ? Offset(position.dx - tp.width / 2, position.dy) : position;
    tp.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
