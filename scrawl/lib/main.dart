import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const ScrawlApp());
}

// ─── Colors ───
const kCream = Color(0xFFF5F0E8);
const kBlueLine = Color(0xFFB8CCE4);
const kRedMargin = Color(0xFFD4726A);
const kInkBlue = Color(0xFF1A3A6B);
const kPencil = Color(0xFF4A4A4A);
const kEraserPink = Color(0xFFF5C6C2);
const kBladeSilver = Color(0xFFA8A8A8);
const kInkBlotDark = Color(0xFF0D1B2A);

// ─── Constants ───
const double kGravity = 980.0;
const double kMaxFallSpeed = 900.0;
const double kBounceRestitution = 0.45;
const double kFriction = 0.92;
const double kLineFadeDuration = 3.0;
const int kMaxActiveLines = 3;
const double kNotebookLineSpacing = 32.0;
const double kFigureSize = 28.0;
const double kSlowFactor = 0.3;

class ScrawlApp extends StatelessWidget {
  const ScrawlApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SCRAWL',
      debugShowCheckedModeBanner: false,
      home: const ScrawlGame(),
    );
  }
}

// ─── Data classes ───

class DrawnLine {
  final Offset start;
  final Offset end;
  final List<Offset> points;
  double createdAt; // game time
  bool destroyed;

  DrawnLine({
    required this.start,
    required this.end,
    required this.points,
    required this.createdAt,
    this.destroyed = false,
  });

  double opacity(double gameTime) {
    if (destroyed) return 0.0;
    final age = gameTime - createdAt;
    if (age >= kLineFadeDuration) return 0.0;
    return 1.0 - (age / kLineFadeDuration);
  }

  bool isAlive(double gameTime) => opacity(gameTime) > 0.0;
}

enum ObstacleType { eraser, blade, inkBlot }

class Obstacle {
  final ObstacleType type;
  double x, y;
  double width, height;
  bool active;
  double oscillatePhase;

  Obstacle({
    required this.type,
    required this.x,
    required this.y,
    this.width = 40,
    this.height = 20,
    this.active = true,
    this.oscillatePhase = 0,
  });

  Rect get rect => Rect.fromLTWH(x - width / 2, y - height / 2, width, height);
}

class EraserParticle {
  double x, y, vx, vy, life, maxLife;
  EraserParticle(this.x, this.y, this.vx, this.vy, this.life) : maxLife = life;
}

class CrinkleParticle {
  double x, y, angle, scale, life, maxLife;
  CrinkleParticle(this.x, this.y, this.angle, this.scale, this.life)
      : maxLife = life;
}

// ─── Stick Figure ───

class StickFigure {
  double x, y;
  double vx, vy;
  bool onGround;
  double limbPhase;
  bool isDead;
  double happyDanceTimer;
  bool isSlowed;

  // Joint angles for ragdoll effect
  double leftArmAngle, rightArmAngle;
  double leftLegAngle, rightLegAngle;

  StickFigure({
    required this.x,
    required this.y,
    this.vx = 0,
    this.vy = 0,
    this.onGround = false,
    this.limbPhase = 0,
    this.isDead = false,
    this.happyDanceTimer = 0,
    this.isSlowed = false,
    this.leftArmAngle = 0,
    this.rightArmAngle = 0,
    this.leftLegAngle = 0,
    this.rightLegAngle = 0,
  });

  Rect get hitBox => Rect.fromCenter(
        center: Offset(x, y),
        width: kFigureSize * 0.6,
        height: kFigureSize * 1.8,
      );
}

// ─── Game State ───

class ScrawlGame extends StatefulWidget {
  const ScrawlGame({super.key});
  @override
  State<ScrawlGame> createState() => _ScrawlGameState();
}

class _ScrawlGameState extends State<ScrawlGame> with TickerProviderStateMixin {
  late AnimationController _ticker;
  double _lastTime = 0;

  // Game state
  late StickFigure _figure;
  final List<DrawnLine> _lines = [];
  final List<Obstacle> _obstacles = [];
  final List<EraserParticle> _eraserParticles = [];
  final List<CrinkleParticle> _crinkleParticles = [];
  double _cameraY = 0;
  double _gameTime = 0;
  int _score = 0;
  int _highScore = 0;
  bool _gameOver = false;
  bool _gameStarted = false;
  double _startY = 0;
  final Random _rng = Random();

  // Drawing state
  List<Offset>? _currentDrawPoints;
  Offset? _drawStart;

  // Obstacle generation
  double _lastObstacleDepth = 0;
  static const double _obstacleInterval = 300.0;

  // Screen
  double _screenW = 0;
  double _screenH = 0;

  // Wobble seed for pencil sketch effect
  double _wobbleSeed = 0;

  @override
  void initState() {
    super.initState();
    _loadHighScore();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(days: 365),
    )..addListener(_onTick);
    _resetGame();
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

  void _resetGame() {
    _figure = StickFigure(x: _screenW > 0 ? _screenW / 2 : 200, y: 80);
    _lines.clear();
    _obstacles.clear();
    _eraserParticles.clear();
    _crinkleParticles.clear();
    _cameraY = 0;
    _gameTime = 0;
    _score = 0;
    _gameOver = false;
    _gameStarted = false;
    _startY = 80;
    _lastObstacleDepth = 0;
    _lastTime = 0;
    _wobbleSeed = _rng.nextDouble() * 1000;
    if (!_ticker.isAnimating) {
      _ticker.forward();
    }
  }

  void _onTick() {
    final now = _ticker.lastElapsedDuration?.inMicroseconds ?? 0;
    final currentTime = now / 1000000.0;
    double dt = currentTime - _lastTime;
    _lastTime = currentTime;

    if (dt <= 0 || dt > 0.1) dt = 0.016;
    if (_gameOver) {
      // Still update particles
      _updateParticles(dt);
      setState(() {});
      return;
    }

    _gameTime += dt;

    if (!_gameStarted) {
      // Wait for first draw to start
      setState(() {});
      return;
    }

    _updatePhysics(dt);
    _updateCamera();
    _updateObstacles(dt);
    _checkCollisions();
    _updateParticles(dt);
    _cleanupLines();
    _generateObstacles();

    // Score = distance fallen in notebook lines
    final distanceFallen = (_figure.y - _startY).clamp(0, double.infinity);
    _score = (distanceFallen / kNotebookLineSpacing).floor();

    if (_score > _highScore) {
      _highScore = _score;
      _saveHighScore();
    }

    setState(() {});
  }

  void _updatePhysics(double dt) {
    final fig = _figure;

    // Gravity
    double gravity = kGravity;
    if (fig.isSlowed) gravity *= kSlowFactor;
    fig.vy += gravity * dt;
    fig.vy = fig.vy.clamp(-kMaxFallSpeed, kMaxFallSpeed);

    if (fig.isSlowed) {
      fig.vx *= 0.95;
    } else {
      fig.vx *= kFriction;
    }

    fig.x += fig.vx * dt;
    fig.y += fig.vy * dt;

    fig.onGround = false;
    fig.isSlowed = false;

    // Platform collision
    for (final line in _lines) {
      if (!line.isAlive(_gameTime) || line.destroyed) continue;
      final collision = _checkLineCollision(fig, line);
      if (collision != null) {
        fig.y = collision.dy;
        fig.x = collision.dx;

        // Calculate line normal and bounce
        final dx = line.end.dx - line.start.dx;
        final dy = line.end.dy - line.start.dy;
        final len = sqrt(dx * dx + dy * dy);
        if (len < 1) continue;

        final nx = -dy / len;
        final ny = dx / len;
        // Ensure normal points up
        final normalUp = ny < 0 ? 1.0 : -1.0;
        final fnx = nx * normalUp;
        final fny = ny * normalUp;

        final dot = fig.vx * fnx + fig.vy * fny;
        if (dot < 0) {
          fig.vx -= (1 + kBounceRestitution) * dot * fnx;
          fig.vy -= (1 + kBounceRestitution) * dot * fny;
          fig.onGround = true;
          HapticFeedback.lightImpact();

          // Check if line is approximately horizontal for happy dance
          final angle = atan2(dy.abs(), dx.abs());
          if (angle < 0.15) {
            fig.happyDanceTimer = 0.5;
          }

          // Slide along line
          final tx = dx / len;
          fig.vx += tx * 20;
        }
      }
    }

    // Keep figure in horizontal bounds
    fig.x = fig.x.clamp(20.0, _screenW - 20.0);

    // Limb animation
    if (!fig.onGround) {
      // Flail limbs while falling
      fig.limbPhase += dt * 8;
      fig.leftArmAngle = sin(fig.limbPhase) * 0.6;
      fig.rightArmAngle = sin(fig.limbPhase + 1.5) * 0.6;
      fig.leftLegAngle = sin(fig.limbPhase + 0.5) * 0.4;
      fig.rightLegAngle = sin(fig.limbPhase + 2.0) * 0.4;
    } else if (fig.happyDanceTimer > 0) {
      fig.happyDanceTimer -= dt;
      fig.limbPhase += dt * 16;
      fig.leftArmAngle = sin(fig.limbPhase) * 1.2;
      fig.rightArmAngle = sin(fig.limbPhase + pi) * 1.2;
      fig.leftLegAngle = sin(fig.limbPhase * 2) * 0.3;
      fig.rightLegAngle = sin(fig.limbPhase * 2 + pi) * 0.3;
    } else if (fig.vx.abs() > 20) {
      // Walking/sliding animation
      fig.limbPhase += dt * 10;
      fig.leftArmAngle = sin(fig.limbPhase) * 0.3;
      fig.rightArmAngle = sin(fig.limbPhase + pi) * 0.3;
      fig.leftLegAngle = sin(fig.limbPhase) * 0.4;
      fig.rightLegAngle = sin(fig.limbPhase + pi) * 0.4;
    } else {
      // Idle
      fig.leftArmAngle *= 0.9;
      fig.rightArmAngle *= 0.9;
      fig.leftLegAngle *= 0.9;
      fig.rightLegAngle *= 0.9;
    }

    // Death: fell off bottom of visible area
    final bottomThreshold = _cameraY + _screenH + 50;
    if (fig.y > bottomThreshold) {
      _die();
    }
  }

  Offset? _checkLineCollision(StickFigure fig, DrawnLine line) {
    // Check if figure's feet cross the line segment
    final feetY = fig.y + kFigureSize * 0.7;
    final prevFeetY = feetY - fig.vy * 0.016;
    final feetX = fig.x;

    final p1 = line.start;
    final p2 = line.end;

    // Simple segment check: is figure near the line and moving downward?
    if (fig.vy < 0) return null; // Moving up, skip

    final minX = min(p1.dx, p2.dx) - 10;
    final maxX = max(p1.dx, p2.dx) + 10;
    if (feetX < minX || feetX > maxX) return null;

    // Y value of line at figure's X position
    final dx = p2.dx - p1.dx;
    if (dx.abs() < 0.1) return null;
    final t = (feetX - p1.dx) / dx;
    if (t < -0.05 || t > 1.05) return null;

    final lineY = p1.dy + t * (p2.dy - p1.dy);

    // Check if feet crossed through line this frame
    final threshold = max(fig.vy.abs() * 0.02, 8.0);
    if (feetY >= lineY - threshold && prevFeetY <= lineY + threshold) {
      return Offset(feetX, lineY - kFigureSize * 0.7);
    }

    return null;
  }

  void _updateCamera() {
    // Camera follows figure, keeping it in upper third
    final targetCameraY = _figure.y - _screenH * 0.3;
    _cameraY += (targetCameraY - _cameraY) * 0.08;
    if (_cameraY < 0) _cameraY = 0;
  }

  void _updateObstacles(double dt) {
    for (final obs in _obstacles) {
      if (!obs.active) continue;
      // Oscillate erasers and blades
      if (obs.type == ObstacleType.eraser || obs.type == ObstacleType.blade) {
        obs.oscillatePhase += dt * 2;
        obs.x += sin(obs.oscillatePhase) * 0.8;
      }
    }
  }

  void _checkCollisions() {
    final figRect = _figure.hitBox;

    for (final obs in _obstacles) {
      if (!obs.active) continue;
      if (!figRect.overlaps(obs.rect)) continue;

      switch (obs.type) {
        case ObstacleType.eraser:
          // Destroy nearby lines
          obs.active = false;
          _spawnEraserParticles(obs.x, obs.y);
          for (final line in _lines) {
            if (!line.isAlive(_gameTime)) continue;
            final midX = (line.start.dx + line.end.dx) / 2;
            final midY = (line.start.dy + line.end.dy) / 2;
            final dist = sqrt(pow(midX - obs.x, 2) + pow(midY - obs.y, 2));
            if (dist < 120) {
              line.destroyed = true;
            }
          }
          break;
        case ObstacleType.blade:
          _die();
          break;
        case ObstacleType.inkBlot:
          _figure.isSlowed = true;
          break;
      }
    }
  }

  void _spawnEraserParticles(double x, double y) {
    for (int i = 0; i < 15; i++) {
      _eraserParticles.add(EraserParticle(
        x,
        y,
        (_rng.nextDouble() - 0.5) * 100,
        (_rng.nextDouble() - 0.5) * 100,
        0.5 + _rng.nextDouble() * 0.5,
      ));
    }
  }

  void _updateParticles(double dt) {
    for (final p in _eraserParticles) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.life -= dt;
    }
    _eraserParticles.removeWhere((p) => p.life <= 0);

    for (final p in _crinkleParticles) {
      p.life -= dt;
      p.scale *= 0.98;
    }
    _crinkleParticles.removeWhere((p) => p.life <= 0);
  }

  void _cleanupLines() {
    _lines.removeWhere((l) => !l.isAlive(_gameTime));
  }

  void _generateObstacles() {
    final depth = _figure.y;
    while (depth > _lastObstacleDepth + _obstacleInterval) {
      _lastObstacleDepth += _obstacleInterval;
      if (_lastObstacleDepth < 400) continue; // No obstacles at start

      final numObs = 1 + _rng.nextInt(2);
      for (int i = 0; i < numObs; i++) {
        final type = ObstacleType.values[_rng.nextInt(3)];
        final ox = 60.0 + _rng.nextDouble() * (_screenW - 120);
        final oy = _lastObstacleDepth + _rng.nextDouble() * 100;
        double w = 40, h = 20;
        if (type == ObstacleType.eraser) {
          w = 50;
          h = 24;
        } else if (type == ObstacleType.blade) {
          w = 35;
          h = 35;
        } else {
          w = 30 + _rng.nextDouble() * 20;
          h = 25 + _rng.nextDouble() * 15;
        }
        _obstacles.add(Obstacle(
          type: type,
          x: ox,
          y: oy,
          width: w,
          height: h,
          oscillatePhase: _rng.nextDouble() * pi * 2,
        ));
      }
    }
  }

  void _die() {
    if (_gameOver) return;
    _gameOver = true;
    _figure.isDead = true;
    HapticFeedback.heavyImpact();

    // Spawn crinkle particles at death location
    for (int i = 0; i < 20; i++) {
      _crinkleParticles.add(CrinkleParticle(
        _figure.x + (_rng.nextDouble() - 0.5) * 60,
        _figure.y + (_rng.nextDouble() - 0.5) * 60,
        _rng.nextDouble() * pi * 2,
        0.5 + _rng.nextDouble(),
        1.0 + _rng.nextDouble(),
      ));
    }
  }

  // ─── Drawing ───

  void _onPanStart(DragStartDetails details) {
    if (_gameOver) return;
    if (!_gameStarted) _gameStarted = true;
    HapticFeedback.selectionClick();
    final pos = details.localPosition;
    final worldPos = Offset(pos.dx, pos.dy + _cameraY);
    _drawStart = worldPos;
    _currentDrawPoints = [worldPos];
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_gameOver || _currentDrawPoints == null) return;
    final pos = details.localPosition;
    final worldPos = Offset(pos.dx, pos.dy + _cameraY);
    _currentDrawPoints!.add(worldPos);
  }

  void _onPanEnd(DragEndDetails details) {
    if (_gameOver || _currentDrawPoints == null || _drawStart == null) return;
    final points = _currentDrawPoints!;
    if (points.length < 2) {
      _currentDrawPoints = null;
      _drawStart = null;
      return;
    }

    final start = points.first;
    final end = points.last;

    // Don't add tiny lines
    final dist = (end - start).distance;
    if (dist < 15) {
      _currentDrawPoints = null;
      _drawStart = null;
      return;
    }

    _lines.add(DrawnLine(
      start: start,
      end: end,
      points: List.from(points),
      createdAt: _gameTime,
    ));

    // Enforce max active lines
    while (_lines.where((l) => l.isAlive(_gameTime)).length > kMaxActiveLines) {
      final oldest =
          _lines.firstWhere((l) => l.isAlive(_gameTime) && !l.destroyed);
      oldest.destroyed = true;
    }

    _currentDrawPoints = null;
    _drawStart = null;
    HapticFeedback.lightImpact();
  }

  void _onTapDown(TapDownDetails details) {
    if (_gameOver) {
      _resetGame();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      _screenW = constraints.maxWidth;
      _screenH = constraints.maxHeight;
      if (_figure.x == 200 && _screenW != 200) {
        _figure.x = _screenW / 2;
      }
      return GestureDetector(
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        onTapDown: _onTapDown,
        child: CustomPaint(
          painter: ScrawlPainter(
            figure: _figure,
            lines: _lines,
            currentDrawPoints: _currentDrawPoints,
            obstacles: _obstacles,
            eraserParticles: _eraserParticles,
            crinkleParticles: _crinkleParticles,
            cameraY: _cameraY,
            gameTime: _gameTime,
            score: _score,
            highScore: _highScore,
            gameOver: _gameOver,
            gameStarted: _gameStarted,
            screenW: _screenW,
            screenH: _screenH,
            wobbleSeed: _wobbleSeed,
          ),
          size: Size.infinite,
        ),
      );
    });
  }
}

// ─── Painter ───

class ScrawlPainter extends CustomPainter {
  final StickFigure figure;
  final List<DrawnLine> lines;
  final List<Offset>? currentDrawPoints;
  final List<Obstacle> obstacles;
  final List<EraserParticle> eraserParticles;
  final List<CrinkleParticle> crinkleParticles;
  final double cameraY;
  final double gameTime;
  final int score;
  final int highScore;
  final bool gameOver;
  final bool gameStarted;
  final double screenW;
  final double screenH;
  final double wobbleSeed;

  ScrawlPainter({
    required this.figure,
    required this.lines,
    required this.currentDrawPoints,
    required this.obstacles,
    required this.eraserParticles,
    required this.crinkleParticles,
    required this.cameraY,
    required this.gameTime,
    required this.score,
    required this.highScore,
    required this.gameOver,
    required this.gameStarted,
    required this.screenW,
    required this.screenH,
    required this.wobbleSeed,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = kCream,
    );

    // Notebook lines
    _drawNotebookLines(canvas, size);

    // Red margin line
    canvas.drawLine(
      Offset(44, 0),
      Offset(44, size.height),
      Paint()
        ..color = kRedMargin.withValues(alpha: 0.4)
        ..strokeWidth = 1.5,
    );

    canvas.save();
    canvas.translate(0, -cameraY);

    // Drawn lines (platforms)
    _drawPlatformLines(canvas);

    // Current drawing line
    if (currentDrawPoints != null && currentDrawPoints!.length > 1) {
      _drawInkLine(canvas, currentDrawPoints!, 1.0);
    }

    // Obstacles
    _drawObstacles(canvas);

    // Eraser particles
    _drawEraserParticles(canvas);

    // Stick figure
    _drawStickFigure(canvas);

    // Crinkle particles
    _drawCrinkleParticles(canvas);

    canvas.restore();

    // HUD
    _drawHUD(canvas, size);

    // Game over / start screens
    if (gameOver) {
      _drawGameOver(canvas, size);
    } else if (!gameStarted) {
      _drawStartScreen(canvas, size);
    }
  }

  void _drawNotebookLines(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = kBlueLine.withValues(alpha: 0.5)
      ..strokeWidth = 0.8;

    final startLine = (cameraY / kNotebookLineSpacing).floor();
    final endLine = startLine + (size.height / kNotebookLineSpacing).ceil() + 2;

    for (int i = startLine; i <= endLine; i++) {
      final y = i * kNotebookLineSpacing - cameraY;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  void _drawPlatformLines(Canvas canvas) {
    for (final line in lines) {
      final opacity = line.opacity(gameTime);
      if (opacity <= 0) continue;
      _drawInkLine(canvas, line.points, opacity);
    }
  }

  void _drawInkLine(Canvas canvas, List<Offset> points, double opacity) {
    if (points.length < 2) return;

    final paint = Paint()
      ..color = kInkBlue.withValues(alpha: opacity)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final path = Path();
    path.moveTo(points[0].dx, points[0].dy);

    for (int i = 1; i < points.length; i++) {
      // Simulate pen pressure with varying width
      final t = i / points.length;
      final pressure = 1.5 + sin(t * pi) * 1.5;
      paint.strokeWidth = pressure;

      if (i < points.length - 1) {
        final mid = Offset(
          (points[i].dx + points[i + 1].dx) / 2,
          (points[i].dy + points[i + 1].dy) / 2,
        );
        path.quadraticBezierTo(points[i].dx, points[i].dy, mid.dx, mid.dy);
      } else {
        path.lineTo(points[i].dx, points[i].dy);
      }
    }

    // Draw slightly rough edges by offsetting
    canvas.drawPath(path, paint);

    // Second pass with thinner line for ink depth effect
    paint.strokeWidth = 1.0;
    paint.color = kInkBlue.withValues(alpha: opacity * 0.3);
    canvas.drawPath(path, paint);
  }

  void _drawStickFigure(Canvas canvas) {
    final fig = figure;
    final cx = fig.x;
    final cy = fig.y;
    final s = kFigureSize;

    // Wobble for pencil-sketch effect
    double wobble(double seed) {
      return sin(gameTime * 5 + seed + wobbleSeed) * 1.2;
    }

    final pencilPaint = Paint()
      ..color = fig.isDead
          ? kPencil.withValues(alpha: 0.5)
          : kPencil
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    if (fig.isDead) {
      // Crumpled figure
      _drawDeadFigure(canvas, cx, cy, s, pencilPaint);
      return;
    }

    // Head (circle)
    final headY = cy - s * 0.6;
    canvas.drawCircle(
      Offset(cx + wobble(0), headY + wobble(1)),
      s * 0.22,
      pencilPaint,
    );

    // Eyes
    final eyePaint = Paint()
      ..color = kPencil
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
        Offset(cx - 3 + wobble(2), headY - 1 + wobble(3)), 1.5, eyePaint);
    canvas.drawCircle(
        Offset(cx + 3 + wobble(4), headY - 1 + wobble(5)), 1.5, eyePaint);

    // Happy dance mouth
    if (fig.happyDanceTimer > 0) {
      canvas.drawArc(
        Rect.fromCenter(
            center: Offset(cx + wobble(6), headY + 3), width: 6, height: 4),
        0,
        pi,
        false,
        pencilPaint..strokeWidth = 1.2,
      );
      pencilPaint.strokeWidth = 2.0;
    }

    // Body (neck to hip)
    final neckY = cy - s * 0.38;
    final hipY = cy + s * 0.2;
    canvas.drawLine(
      Offset(cx + wobble(10), neckY),
      Offset(cx + wobble(11), hipY),
      pencilPaint,
    );

    // Arms
    final shoulderY = neckY + s * 0.1;
    // Left arm
    final leftElbowX = cx - s * 0.25 * cos(fig.leftArmAngle - 0.5);
    final leftElbowY = shoulderY + s * 0.25 * sin(fig.leftArmAngle + 0.8);
    final leftHandX = leftElbowX - s * 0.2 * cos(fig.leftArmAngle - 0.3);
    final leftHandY = leftElbowY + s * 0.2 * sin(fig.leftArmAngle + 0.6);
    canvas.drawLine(
      Offset(cx + wobble(20), shoulderY),
      Offset(leftElbowX + wobble(21), leftElbowY),
      pencilPaint,
    );
    canvas.drawLine(
      Offset(leftElbowX + wobble(22), leftElbowY),
      Offset(leftHandX + wobble(23), leftHandY),
      pencilPaint,
    );

    // Right arm
    final rightElbowX = cx + s * 0.25 * cos(fig.rightArmAngle - 0.5);
    final rightElbowY = shoulderY + s * 0.25 * sin(fig.rightArmAngle + 0.8);
    final rightHandX = rightElbowX + s * 0.2 * cos(fig.rightArmAngle - 0.3);
    final rightHandY = rightElbowY + s * 0.2 * sin(fig.rightArmAngle + 0.6);
    canvas.drawLine(
      Offset(cx + wobble(30), shoulderY),
      Offset(rightElbowX + wobble(31), rightElbowY),
      pencilPaint,
    );
    canvas.drawLine(
      Offset(rightElbowX + wobble(32), rightElbowY),
      Offset(rightHandX + wobble(33), rightHandY),
      pencilPaint,
    );

    // Legs
    // Left leg
    final leftKneeX = cx - s * 0.15 * cos(fig.leftLegAngle);
    final leftKneeY = hipY + s * 0.3;
    final leftFootX = leftKneeX - s * 0.1 * cos(fig.leftLegAngle + 0.3);
    final leftFootY = leftKneeY + s * 0.3;
    canvas.drawLine(
      Offset(cx + wobble(40), hipY),
      Offset(leftKneeX + wobble(41), leftKneeY),
      pencilPaint,
    );
    canvas.drawLine(
      Offset(leftKneeX + wobble(42), leftKneeY),
      Offset(leftFootX + wobble(43), leftFootY),
      pencilPaint,
    );

    // Right leg
    final rightKneeX = cx + s * 0.15 * cos(fig.rightLegAngle);
    final rightKneeY = hipY + s * 0.3;
    final rightFootX = rightKneeX + s * 0.1 * cos(fig.rightLegAngle + 0.3);
    final rightFootY = rightKneeY + s * 0.3;
    canvas.drawLine(
      Offset(cx + wobble(50), hipY),
      Offset(rightKneeX + wobble(51), rightKneeY),
      pencilPaint,
    );
    canvas.drawLine(
      Offset(rightKneeX + wobble(52), rightKneeY),
      Offset(rightFootX + wobble(53), rightFootY),
      pencilPaint,
    );
  }

  void _drawDeadFigure(
      Canvas canvas, double cx, double cy, double s, Paint paint) {
    // Crumpled stick figure
    final collapsed = s * 0.3;
    // Head tilted
    canvas.drawCircle(
        Offset(cx - 5, cy - collapsed * 0.3), s * 0.18, paint);
    // Body crumpled
    canvas.drawLine(
      Offset(cx - 3, cy - collapsed * 0.1),
      Offset(cx + 2, cy + collapsed * 0.2),
      paint,
    );
    // Arms splayed
    canvas.drawLine(
      Offset(cx, cy),
      Offset(cx - s * 0.4, cy + collapsed * 0.1),
      paint,
    );
    canvas.drawLine(
      Offset(cx, cy),
      Offset(cx + s * 0.35, cy - collapsed * 0.05),
      paint,
    );
    // Legs bent
    canvas.drawLine(
      Offset(cx, cy + collapsed * 0.2),
      Offset(cx - s * 0.2, cy + collapsed * 0.5),
      paint,
    );
    canvas.drawLine(
      Offset(cx, cy + collapsed * 0.2),
      Offset(cx + s * 0.25, cy + collapsed * 0.4),
      paint,
    );
    // X eyes
    final eyeY = cy - collapsed * 0.3;
    final eyeX = cx - 5;
    paint.strokeWidth = 1.5;
    canvas.drawLine(Offset(eyeX - 2, eyeY - 2), Offset(eyeX + 2, eyeY + 2), paint);
    canvas.drawLine(Offset(eyeX - 2, eyeY + 2), Offset(eyeX + 2, eyeY - 2), paint);
    final eyeX2 = cx + 1;
    canvas.drawLine(Offset(eyeX2 - 2, eyeY - 2), Offset(eyeX2 + 2, eyeY + 2), paint);
    canvas.drawLine(Offset(eyeX2 - 2, eyeY + 2), Offset(eyeX2 + 2, eyeY - 2), paint);
  }

  void _drawObstacles(Canvas canvas) {
    for (final obs in obstacles) {
      if (!obs.active) continue;

      // Only draw if on screen
      if (obs.y < cameraY - 50 || obs.y > cameraY + screenH + 50) continue;

      switch (obs.type) {
        case ObstacleType.eraser:
          _drawEraser(canvas, obs);
          break;
        case ObstacleType.blade:
          _drawBlade(canvas, obs);
          break;
        case ObstacleType.inkBlot:
          _drawInkBlot(canvas, obs);
          break;
      }
    }
  }

  void _drawEraser(Canvas canvas, Obstacle obs) {
    final rect = RRect.fromRectAndRadius(obs.rect, const Radius.circular(3));
    canvas.drawRRect(
      rect,
      Paint()..color = kEraserPink,
    );
    // Eraser band
    canvas.drawRect(
      Rect.fromLTWH(obs.x - obs.width / 2, obs.y - 2, obs.width, 4),
      Paint()..color = const Color(0xFF8B7355),
    );
    // Label
    final tp = TextPainter(
      text: const TextSpan(
        text: 'ERASER',
        style: TextStyle(
          color: Color(0xFF9B4B4B),
          fontSize: 7,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    tp.layout();
    tp.paint(canvas, Offset(obs.x - tp.width / 2, obs.y + 3));
  }

  void _drawBlade(Canvas canvas, Obstacle obs) {
    final paint = Paint()
      ..color = kBladeSilver
      ..style = PaintingStyle.fill;

    // Triangle blade shape
    final path = Path();
    path.moveTo(obs.x, obs.y - obs.height / 2);
    path.lineTo(obs.x + obs.width / 2, obs.y + obs.height / 2);
    path.lineTo(obs.x - obs.width / 2, obs.y + obs.height / 2);
    path.close();
    canvas.drawPath(path, paint);

    // Edge highlight
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF666666)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Hole in center
    canvas.drawCircle(
      Offset(obs.x, obs.y + obs.height * 0.1),
      3,
      Paint()..color = kCream,
    );
  }

  void _drawInkBlot(Canvas canvas, Obstacle obs) {
    final paint = Paint()
      ..color = kInkBlotDark.withValues(alpha: 0.7)
      ..style = PaintingStyle.fill;

    // Irregular ink blot shape using multiple overlapping circles
    final rng = Random(obs.x.toInt() ^ obs.y.toInt());
    for (int i = 0; i < 5; i++) {
      final ox = (rng.nextDouble() - 0.5) * obs.width * 0.6;
      final oy = (rng.nextDouble() - 0.5) * obs.height * 0.6;
      final r = 5.0 + rng.nextDouble() * 8;
      canvas.drawCircle(Offset(obs.x + ox, obs.y + oy), r, paint);
    }
  }

  void _drawEraserParticles(Canvas canvas) {
    for (final p in eraserParticles) {
      final alpha = (p.life / p.maxLife).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(p.x, p.y),
        2 + (1 - alpha) * 3,
        Paint()..color = Colors.white.withValues(alpha: alpha * 0.8),
      );
    }
  }

  void _drawCrinkleParticles(Canvas canvas) {
    for (final p in crinkleParticles) {
      final alpha = (p.life / p.maxLife).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(p.x, p.y);
      canvas.rotate(p.angle);
      final size = 4.0 * p.scale;
      canvas.drawLine(
        Offset(-size, -size),
        Offset(size, size),
        Paint()
          ..color = kPencil.withValues(alpha: alpha * 0.6)
          ..strokeWidth = 1,
      );
      canvas.drawLine(
        Offset(-size, size),
        Offset(size, -size),
        Paint()
          ..color = kPencil.withValues(alpha: alpha * 0.4)
          ..strokeWidth = 0.8,
      );
      canvas.restore();
    }
  }

  void _drawHUD(Canvas canvas, Size size) {
    // Score
    final scorePainter = TextPainter(
      text: TextSpan(
        text: '$score',
        style: TextStyle(
          color: kInkBlue.withValues(alpha: 0.8),
          fontSize: 42,
          fontWeight: FontWeight.w300,
          fontFamily: 'monospace',
          letterSpacing: 2,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    scorePainter.layout();
    scorePainter.paint(
      canvas,
      Offset(size.width - scorePainter.width - 20, 16),
    );

    // High score
    if (highScore > 0) {
      final hiPainter = TextPainter(
        text: TextSpan(
          text: 'BEST $highScore',
          style: TextStyle(
            color: kRedMargin.withValues(alpha: 0.6),
            fontSize: 14,
            fontWeight: FontWeight.w400,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      hiPainter.layout();
      hiPainter.paint(
        canvas,
        Offset(size.width - hiPainter.width - 20, 62),
      );
    }

    // Active lines indicator
    final activeCount = lines.where((l) => l.isAlive(gameTime)).length;
    for (int i = 0; i < kMaxActiveLines; i++) {
      final x = 56.0 + i * 14.0;
      final y = 20.0;
      canvas.drawCircle(
        Offset(x, y),
        4,
        Paint()
          ..color = i < activeCount
              ? kInkBlue.withValues(alpha: 0.7)
              : kInkBlue.withValues(alpha: 0.15)
          ..style = i < activeCount ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  }

  void _drawStartScreen(Canvas canvas, Size size) {
    // Title
    final titlePainter = TextPainter(
      text: TextSpan(
        text: 'SCRAWL',
        style: TextStyle(
          color: kPencil,
          fontSize: 52,
          fontWeight: FontWeight.w200,
          fontFamily: 'monospace',
          letterSpacing: 12,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    titlePainter.layout();
    titlePainter.paint(
      canvas,
      Offset((size.width - titlePainter.width) / 2, size.height * 0.25),
    );

    // Subtitle
    final subPainter = TextPainter(
      text: TextSpan(
        text: 'draw to catch the falling figure',
        style: TextStyle(
          color: kPencil.withValues(alpha: 0.5),
          fontSize: 16,
          fontWeight: FontWeight.w300,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    subPainter.layout();
    subPainter.paint(
      canvas,
      Offset((size.width - subPainter.width) / 2, size.height * 0.25 + 62),
    );

    // Draw prompt
    final promptAlpha = (sin(gameTime * 3) * 0.3 + 0.7).clamp(0.0, 1.0);
    final promptPainter = TextPainter(
      text: TextSpan(
        text: 'draw to start',
        style: TextStyle(
          color: kInkBlue.withValues(alpha: promptAlpha),
          fontSize: 20,
          fontWeight: FontWeight.w400,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    promptPainter.layout();
    promptPainter.paint(
      canvas,
      Offset((size.width - promptPainter.width) / 2, size.height * 0.55),
    );

    // Instructions
    final instructions = [
      '• draw lines to catch the figure',
      '• lines fade after 3 seconds',
      '• max 3 lines at a time',
      '• avoid blades, watch for erasers',
    ];
    for (int i = 0; i < instructions.length; i++) {
      final tp = TextPainter(
        text: TextSpan(
          text: instructions[i],
          style: TextStyle(
            color: kPencil.withValues(alpha: 0.4),
            fontSize: 13,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      tp.layout();
      tp.paint(
        canvas,
        Offset((size.width - tp.width) / 2, size.height * 0.65 + i * 24),
      );
    }
  }

  void _drawGameOver(Canvas canvas, Size size) {
    // Dimmed overlay
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = kCream.withValues(alpha: 0.7),
    );

    final titlePainter = TextPainter(
      text: TextSpan(
        text: 'SCRAWL',
        style: TextStyle(
          color: kPencil.withValues(alpha: 0.3),
          fontSize: 36,
          fontWeight: FontWeight.w200,
          fontFamily: 'monospace',
          letterSpacing: 8,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    titlePainter.layout();
    titlePainter.paint(
      canvas,
      Offset((size.width - titlePainter.width) / 2, size.height * 0.25),
    );

    // Score display
    final scorePainter = TextPainter(
      text: TextSpan(
        text: '$score',
        style: TextStyle(
          color: kInkBlue,
          fontSize: 72,
          fontWeight: FontWeight.w200,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    scorePainter.layout();
    scorePainter.paint(
      canvas,
      Offset((size.width - scorePainter.width) / 2, size.height * 0.33),
    );

    final linesPainter = TextPainter(
      text: TextSpan(
        text: 'notebook lines',
        style: TextStyle(
          color: kPencil.withValues(alpha: 0.5),
          fontSize: 16,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    linesPainter.layout();
    linesPainter.paint(
      canvas,
      Offset((size.width - linesPainter.width) / 2, size.height * 0.33 + 80),
    );

    // High score
    if (score >= highScore && highScore > 0) {
      final newBestPainter = TextPainter(
        text: TextSpan(
          text: 'NEW BEST!',
          style: TextStyle(
            color: kRedMargin,
            fontSize: 18,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      );
      newBestPainter.layout();
      newBestPainter.paint(
        canvas,
        Offset(
            (size.width - newBestPainter.width) / 2, size.height * 0.33 + 108),
      );
    }

    // Tap to restart
    final promptAlpha = (sin(gameTime * 3) * 0.3 + 0.7).clamp(0.0, 1.0);
    final restartPainter = TextPainter(
      text: TextSpan(
        text: 'tap to restart',
        style: TextStyle(
          color: kInkBlue.withValues(alpha: promptAlpha),
          fontSize: 18,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    restartPainter.layout();
    restartPainter.paint(
      canvas,
      Offset((size.width - restartPainter.width) / 2, size.height * 0.6),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
