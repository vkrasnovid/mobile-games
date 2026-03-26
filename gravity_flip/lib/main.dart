import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const GravityFlipApp());
}

class GravityFlipApp extends StatelessWidget {
  const GravityFlipApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gravity Flip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const GameScreen(),
    );
  }
}

// ── Data types ──────────────────────────────────────────────────────────────

enum GameState { menu, playing, dead }

class Spike {
  double x;
  final bool onCeiling; // true = ceiling spike (points down), false = floor
  final double width;
  final double height;

  Spike({
    required this.x,
    required this.onCeiling,
    this.width = 30,
    this.height = 40,
  });
}

class Coin {
  double x;
  double y;
  bool collected;

  Coin({required this.x, required this.y, this.collected = false});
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

class TrailPoint {
  final double x, y;
  double opacity;

  TrailPoint({required this.x, required this.y, this.opacity = 1.0});
}

class ParallaxShape {
  double x, y;
  final double size;
  final double speedFactor;
  final int sides; // 3=triangle, 4=square, 6=hexagon
  final double opacity;

  ParallaxShape({
    required this.x,
    required this.y,
    required this.size,
    required this.speedFactor,
    required this.sides,
    required this.opacity,
  });
}

// ── Game Screen ─────────────────────────────────────────────────────────────

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  late Ticker _ticker;

  // Game state
  GameState _state = GameState.menu;
  double _worldOffset = 0;
  double _score = 0;
  int _displayScore = 0;
  int _highScore = 0;
  int _coinBonus = 0;

  // Ball physics
  double _ballX = 0;
  double _ballY = 0;
  double _ballVY = 0;
  bool _gravityDown = true; // true = falling down
  static const double _ballRadius = 10;
  static const double _gravity = 3800.0;
  static const double _maxVY = 1200.0;

  // World boundaries (set from screen size)
  double _ceilingY = 0;
  double _floorY = 0;
  static const double _wallMargin = 60;

  // Scroll speed
  double _scrollSpeed = 200;
  static const double _baseScrollSpeed = 200;
  static const double _maxScrollSpeed = 500;

  // Obstacles & coins
  final List<Spike> _spikes = [];
  final List<Coin> _coins = [];
  double _nextSpikeX = 0;
  final Random _rng = Random();

  // Visual effects
  final List<Particle> _particles = [];
  final List<TrailPoint> _trail = [];
  final List<ParallaxShape> _parallaxShapes = [];
  double _shakeTimer = 0;
  double _slowMoTimer = 0;
  double _deathBallX = 0;
  double _deathBallY = 0;

  // Screen size
  double _screenW = 0;
  double _screenH = 0;

  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _loadHighScore();
    _ticker = createTicker(_onTick);
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _highScore = prefs.getInt('high_score') ?? 0;
    });
  }

  Future<void> _saveHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('high_score', _highScore);
  }

  void _initParallax() {
    _parallaxShapes.clear();
    for (int layer = 0; layer < 3; layer++) {
      final count = 8 + layer * 4;
      final speedFactor = 0.15 + layer * 0.15;
      final baseOpacity = 0.06 + layer * 0.04;
      for (int i = 0; i < count; i++) {
        _parallaxShapes.add(ParallaxShape(
          x: _rng.nextDouble() * (_screenW + 200) - 100,
          y: _rng.nextDouble() * _screenH,
          size: 10 + _rng.nextDouble() * (25 - layer * 5),
          speedFactor: speedFactor,
          sides: [3, 4, 6][_rng.nextInt(3)],
          opacity: baseOpacity + _rng.nextDouble() * 0.03,
        ));
      }
    }
  }

  void _startGame() {
    _state = GameState.playing;
    _worldOffset = 0;
    _score = 0;
    _displayScore = 0;
    _coinBonus = 0;
    _scrollSpeed = _baseScrollSpeed;

    _ballX = _screenW * 0.2;
    _ballY = _screenH / 2;
    _ballVY = 0;
    _gravityDown = true;

    _ceilingY = _wallMargin;
    _floorY = _screenH - _wallMargin;

    _spikes.clear();
    _coins.clear();
    _particles.clear();
    _trail.clear();
    _shakeTimer = 0;
    _slowMoTimer = 0;

    _nextSpikeX = _screenW + 100;
    _generateInitialObstacles();
  }

  void _generateInitialObstacles() {
    while (_nextSpikeX < _worldOffset + _screenW + 600) {
      _spawnObstacleGroup();
    }
  }

  void _spawnObstacleGroup() {
    final difficulty = (_score / 50).clamp(0, 8).toDouble();
    final gapBase = 180 - difficulty * 10;
    final gap = gapBase + _rng.nextDouble() * 40;

    // Pattern selection
    final pattern = _rng.nextInt(10);

    if (pattern < 4) {
      // Single spike (floor or ceiling)
      final onCeiling = _rng.nextBool();
      _spikes.add(Spike(
        x: _nextSpikeX,
        onCeiling: onCeiling,
        width: 28 + _rng.nextDouble() * 12,
        height: 35 + _rng.nextDouble() * 15,
      ));
      // Coin on opposite side
      if (_rng.nextDouble() < 0.5) {
        _coins.add(Coin(
          x: _nextSpikeX,
          y: onCeiling ? _floorY - 60 : _ceilingY + 60,
        ));
      }
      _nextSpikeX += gap;
    } else if (pattern < 7) {
      // Both sides — narrow corridor
      _spikes.add(Spike(
        x: _nextSpikeX,
        onCeiling: true,
        width: 28 + _rng.nextDouble() * 10,
        height: 35 + difficulty * 3,
      ));
      _spikes.add(Spike(
        x: _nextSpikeX,
        onCeiling: false,
        width: 28 + _rng.nextDouble() * 10,
        height: 35 + difficulty * 3,
      ));
      // Coin in the middle
      if (_rng.nextDouble() < 0.4) {
        _coins.add(Coin(
          x: _nextSpikeX + 40,
          y: _screenH / 2,
        ));
      }
      _nextSpikeX += gap * 1.2;
    } else if (pattern < 9) {
      // Quick-switch: alternating floor/ceiling
      final count = 2 + _rng.nextInt(2);
      bool onCeiling = _rng.nextBool();
      for (int i = 0; i < count; i++) {
        _spikes.add(Spike(
          x: _nextSpikeX + i * (gap * 0.5),
          onCeiling: onCeiling,
          width: 26,
          height: 38 + difficulty * 2,
        ));
        onCeiling = !onCeiling;
      }
      if (_rng.nextDouble() < 0.3) {
        _coins.add(Coin(
          x: _nextSpikeX + gap * 0.25,
          y: _screenH / 2,
        ));
      }
      _nextSpikeX += gap * 0.5 * count + gap * 0.6;
    } else {
      // Cluster
      final clusterWidth = 60.0;
      final onCeiling = _rng.nextBool();
      for (int i = 0; i < 3; i++) {
        _spikes.add(Spike(
          x: _nextSpikeX + i * (clusterWidth / 2),
          onCeiling: onCeiling,
          width: 24,
          height: 30 + difficulty * 2,
        ));
      }
      _coins.add(Coin(
        x: _nextSpikeX + clusterWidth / 2,
        y: onCeiling ? _floorY - 50 : _ceilingY + 50,
      ));
      _nextSpikeX += clusterWidth + gap;
    }
  }

  void _flipGravity() {
    if (_state != GameState.playing) return;
    _gravityDown = !_gravityDown;
    // Give a strong initial impulse for snappy feel
    _ballVY = _gravityDown ? 400 : -400;
    HapticFeedback.lightImpact();
  }

  void _onTap() {
    switch (_state) {
      case GameState.menu:
        _startGame();
        break;
      case GameState.playing:
        _flipGravity();
        break;
      case GameState.dead:
        if (_slowMoTimer <= 0 && _shakeTimer <= 0) {
          _startGame();
        }
        break;
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }

    double dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;

    // Clamp dt to avoid spiral of death
    dt = dt.clamp(0, 0.05);

    // Slow-mo effect on death
    if (_slowMoTimer > 0) {
      _slowMoTimer -= dt;
      dt *= 0.2;
    }

    setState(() {
      _updateParallax(dt);
      _updateParticles(dt);

      if (_shakeTimer > 0) _shakeTimer -= dt;

      if (_state == GameState.playing) {
        _updatePlaying(dt);
      }
    });
  }

  void _updatePlaying(double dt) {
    // Scroll world
    _worldOffset += _scrollSpeed * dt;

    // Score
    _score += dt * 2;
    _displayScore = _score.floor() + _coinBonus;

    // Speed ramp every 50 points
    _scrollSpeed =
        (_baseScrollSpeed + (_displayScore / 50).floor() * 20)
            .clamp(0, _maxScrollSpeed)
            .toDouble();

    // Ball physics
    final gravDir = _gravityDown ? 1.0 : -1.0;
    _ballVY += _gravity * gravDir * dt;
    _ballVY = _ballVY.clamp(-_maxVY, _maxVY);
    _ballY += _ballVY * dt;

    // Wall collisions
    if (_ballY - _ballRadius < _ceilingY) {
      _ballY = _ceilingY + _ballRadius;
      _ballVY = 0;
    }
    if (_ballY + _ballRadius > _floorY) {
      _ballY = _floorY - _ballRadius;
      _ballVY = 0;
    }

    // Trail
    _trail.insert(0, TrailPoint(x: _ballX, y: _ballY));
    if (_trail.length > 30) _trail.removeLast();
    for (int i = 0; i < _trail.length; i++) {
      _trail[i].opacity = 1.0 - (i / 30);
    }

    // Generate obstacles
    while (_nextSpikeX < _worldOffset + _screenW + 600) {
      _spawnObstacleGroup();
    }

    // Remove off-screen obstacles
    _spikes.removeWhere((s) => s.x - _worldOffset < -60);
    _coins.removeWhere((c) => c.x - _worldOffset < -60);

    // Collision detection
    for (final spike in _spikes) {
      if (_checkSpikeCollision(spike)) {
        _die();
        return;
      }
    }

    // Coin collection
    for (final coin in _coins) {
      if (!coin.collected) {
        final cx = coin.x - _worldOffset;
        final dx = _ballX - cx;
        final dy = _ballY - coin.y;
        if (dx * dx + dy * dy < 625) {
          // 25^2
          coin.collected = true;
          _coinBonus += 5;
          // Sparkle particles
          for (int i = 0; i < 6; i++) {
            final angle = _rng.nextDouble() * 2 * pi;
            _particles.add(Particle(
              x: cx,
              y: coin.y,
              vx: cos(angle) * 80,
              vy: sin(angle) * 80,
              color: Colors.amber,
              size: 2,
              life: 0.5,
            ));
          }
          HapticFeedback.selectionClick();
        }
      }
    }
  }

  bool _checkSpikeCollision(Spike spike) {
    final sx = spike.x - _worldOffset;
    final dx = _ballX - sx;
    if (dx.abs() > spike.width / 2 + _ballRadius) return false;

    double tipY, baseY;
    if (spike.onCeiling) {
      baseY = _ceilingY;
      tipY = _ceilingY + spike.height;
    } else {
      baseY = _floorY;
      tipY = _floorY - spike.height;
    }

    // Check if ball center is within spike x range
    if (dx.abs() > spike.width / 2 + _ballRadius) return false;

    // Triangle narrowing: at the tip, width = 0; at base, width = spike.width
    final ballDistFromBase = spike.onCeiling
        ? (_ballY - baseY).abs()
        : (baseY - _ballY).abs();
    final spikeWidthAtBallY =
        (1 - (ballDistFromBase / spike.height).clamp(0, 1)) * spike.width / 2;

    if (dx.abs() < spikeWidthAtBallY + _ballRadius * 0.7) {
      if (spike.onCeiling) {
        return _ballY - _ballRadius < tipY;
      } else {
        return _ballY + _ballRadius > tipY;
      }
    }
    return false;
  }

  void _die() {
    _state = GameState.dead;
    _deathBallX = _ballX;
    _deathBallY = _ballY;
    _shakeTimer = 0.2;
    _slowMoTimer = 0.3;

    // Update high score
    if (_displayScore > _highScore) {
      _highScore = _displayScore;
      _saveHighScore();
    }

    // Death particles
    for (int i = 0; i < 30; i++) {
      final angle = _rng.nextDouble() * 2 * pi;
      final speed = 100 + _rng.nextDouble() * 300;
      final colors = [
        const Color(0xFF9B59B6),
        const Color(0xFFF39C12),
        Colors.white,
        const Color(0xFFE74C3C),
      ];
      _particles.add(Particle(
        x: _ballX,
        y: _ballY,
        vx: cos(angle) * speed,
        vy: sin(angle) * speed,
        color: colors[_rng.nextInt(colors.length)],
        size: 2 + _rng.nextDouble() * 4,
        life: 0.6 + _rng.nextDouble() * 0.6,
      ));
    }

    HapticFeedback.heavyImpact();
  }

  void _updateParticles(double dt) {
    for (final p in _particles) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += 200 * dt; // gravity on particles
      p.life -= dt;
    }
    _particles.removeWhere((p) => p.life <= 0);
  }

  void _updateParallax(double dt) {
    if (_parallaxShapes.isEmpty && _screenW > 0) {
      _initParallax();
    }
    final speed = _state == GameState.playing ? _scrollSpeed : 60.0;
    for (final shape in _parallaxShapes) {
      shape.x -= speed * shape.speedFactor * dt;
      if (shape.x < -30) {
        shape.x = _screenW + 30;
        shape.y = _rng.nextDouble() * _screenH;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          _screenW = constraints.maxWidth;
          _screenH = constraints.maxHeight;
          if (_ceilingY == 0) {
            _ceilingY = _wallMargin;
            _floorY = _screenH - _wallMargin;
            _ballX = _screenW * 0.2;
            _ballY = _screenH / 2;
          }

          return GestureDetector(
            onTapDown: (_) => _onTap(),
            behavior: HitTestBehavior.opaque,
            child: CustomPaint(
              painter: GamePainter(
                state: _state,
                screenW: _screenW,
                screenH: _screenH,
                ballX: _ballX,
                ballY: _ballY,
                ballRadius: _ballRadius,
                gravityDown: _gravityDown,
                ceilingY: _ceilingY,
                floorY: _floorY,
                spikes: _spikes,
                coins: _coins,
                worldOffset: _worldOffset,
                trail: _trail,
                particles: _particles,
                parallaxShapes: _parallaxShapes,
                shakeTimer: _shakeTimer,
                score: _displayScore,
                highScore: _highScore,
                scrollSpeed: _scrollSpeed,
                maxScrollSpeed: _maxScrollSpeed,
                deathBallX: _deathBallX,
                deathBallY: _deathBallY,
              ),
              size: Size(_screenW, _screenH),
            ),
          );
        },
      ),
    );
  }
}

// ── Rendering ───────────────────────────────────────────────────────────────

class GamePainter extends CustomPainter {
  final GameState state;
  final double screenW, screenH;
  final double ballX, ballY, ballRadius;
  final bool gravityDown;
  final double ceilingY, floorY;
  final List<Spike> spikes;
  final List<Coin> coins;
  final double worldOffset;
  final List<TrailPoint> trail;
  final List<Particle> particles;
  final List<ParallaxShape> parallaxShapes;
  final double shakeTimer;
  final int score;
  final int highScore;
  final double scrollSpeed, maxScrollSpeed;
  final double deathBallX, deathBallY;

  static const _purple = Color(0xFF9B59B6);
  static const _orange = Color(0xFFF39C12);
  static const _bgDark = Color(0xFF1a0a2e);
  static const _bgMid = Color(0xFF2d1b4e);

  GamePainter({
    required this.state,
    required this.screenW,
    required this.screenH,
    required this.ballX,
    required this.ballY,
    required this.ballRadius,
    required this.gravityDown,
    required this.ceilingY,
    required this.floorY,
    required this.spikes,
    required this.coins,
    required this.worldOffset,
    required this.trail,
    required this.particles,
    required this.parallaxShapes,
    required this.shakeTimer,
    required this.score,
    required this.highScore,
    required this.scrollSpeed,
    required this.maxScrollSpeed,
    required this.deathBallX,
    required this.deathBallY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Screen shake offset
    double shakeX = 0, shakeY = 0;
    if (shakeTimer > 0) {
      final rng = Random();
      shakeX = (rng.nextDouble() - 0.5) * 10;
      shakeY = (rng.nextDouble() - 0.5) * 10;
    }
    canvas.save();
    canvas.translate(shakeX, shakeY);

    _drawBackground(canvas, size);
    _drawParallax(canvas);
    _drawWalls(canvas, size);
    _drawSpeedLines(canvas, size);
    _drawTrail(canvas);
    _drawCoins(canvas);
    _drawSpikes(canvas);

    if (state == GameState.playing) {
      _drawBall(canvas, ballX, ballY);
    } else if (state == GameState.menu) {
      _drawBall(canvas, ballX, ballY);
    }

    _drawParticles(canvas);
    _drawUI(canvas, size);

    canvas.restore();
  }

  void _drawBackground(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, size.height),
        [_bgDark, _bgMid],
      );
    canvas.drawRect(Offset.zero & size, bgPaint);
  }

  void _drawParallax(Canvas canvas) {
    for (final shape in parallaxShapes) {
      final paint = Paint()
        ..color = _purple.withValues(alpha: shape.opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;

      final path = Path();
      for (int i = 0; i < shape.sides; i++) {
        final angle = (2 * pi / shape.sides) * i - pi / 2;
        final x = shape.x + cos(angle) * shape.size;
        final y = shape.y + sin(angle) * shape.size;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, paint);
    }
  }

  void _drawWalls(Canvas canvas, Size size) {
    // Ceiling
    final wallPaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, 0),
        Offset(size.width, 0),
        [_purple, _orange],
      );

    // Ceiling bar
    canvas.drawRect(
      Rect.fromLTRB(0, ceilingY - 3, size.width, ceilingY),
      wallPaint,
    );
    // Floor bar
    canvas.drawRect(
      Rect.fromLTRB(0, floorY, size.width, floorY + 3),
      wallPaint,
    );

    // Glow effect
    final ceilGlow = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, ceilingY),
        Offset(0, ceilingY + 20),
        [_purple.withValues(alpha: 0.3), Colors.transparent],
      );
    canvas.drawRect(
      Rect.fromLTRB(0, ceilingY, size.width, ceilingY + 20),
      ceilGlow,
    );
    final floorGlow = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, floorY - 20),
        Offset(0, floorY),
        [Colors.transparent, _orange.withValues(alpha: 0.3)],
      );
    canvas.drawRect(
      Rect.fromLTRB(0, floorY - 20, size.width, floorY),
      floorGlow,
    );
  }

  void _drawSpeedLines(Canvas canvas, Size size) {
    final speedRatio = (scrollSpeed - 200) / (maxScrollSpeed - 200);
    if (speedRatio <= 0.1) return;

    final paint = Paint()
      ..color = Colors.white.withValues(alpha: speedRatio * 0.15)
      ..strokeWidth = 1;

    final rng = Random(42); // deterministic
    for (int i = 0; i < 12; i++) {
      final y = rng.nextDouble() * size.height;
      final x = rng.nextDouble() * 40;
      final len = 20 + speedRatio * 40;
      canvas.drawLine(Offset(x, y), Offset(x + len, y), paint);
      // Right side
      final x2 = size.width - rng.nextDouble() * 40;
      canvas.drawLine(Offset(x2 - len, y + 30), Offset(x2, y + 30), paint);
    }
  }

  void _drawTrail(Canvas canvas) {
    if (trail.length < 2) return;
    for (int i = 1; i < trail.length; i++) {
      final t = trail[i];
      final alpha = t.opacity * 0.6;
      if (alpha <= 0) continue;
      final radius = ballRadius * t.opacity * 0.8;
      final paint = Paint()
        ..color = _orange.withValues(alpha: alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawCircle(Offset(t.x, t.y), radius, paint);
    }
  }

  void _drawBall(Canvas canvas, double bx, double by) {
    // Glow
    final glowPaint = Paint()
      ..color = _orange.withValues(alpha: 0.4)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawCircle(Offset(bx, by), ballRadius + 4, glowPaint);

    // Ball gradient
    final ballPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset(bx - 3, by - 3),
        ballRadius,
        [Colors.white, _orange],
      );
    canvas.drawCircle(Offset(bx, by), ballRadius, ballPaint);

    // Highlight
    final highlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.6);
    canvas.drawCircle(Offset(bx - 3, by - 3), 3, highlightPaint);
  }

  void _drawSpikes(Canvas canvas) {
    for (final spike in spikes) {
      final sx = spike.x - worldOffset;
      if (sx < -50 || sx > screenW + 50) continue;

      final path = Path();
      if (spike.onCeiling) {
        // Points down from ceiling
        path.moveTo(sx - spike.width / 2, ceilingY);
        path.lineTo(sx, ceilingY + spike.height);
        path.lineTo(sx + spike.width / 2, ceilingY);
      } else {
        // Points up from floor
        path.moveTo(sx - spike.width / 2, floorY);
        path.lineTo(sx, floorY - spike.height);
        path.lineTo(sx + spike.width / 2, floorY);
      }
      path.close();

      // Spike fill
      final fillPaint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(sx, spike.onCeiling ? ceilingY : floorY),
          Offset(
              sx, spike.onCeiling ? ceilingY + spike.height : floorY - spike.height),
          [
            spike.onCeiling ? _purple : _orange,
            spike.onCeiling
                ? _purple.withValues(alpha: 0.5)
                : _orange.withValues(alpha: 0.5),
          ],
        );
      canvas.drawPath(path, fillPaint);

      // Spike outline glow
      final strokePaint = Paint()
        ..color = (spike.onCeiling ? _purple : _orange).withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawPath(path, strokePaint);
    }
  }

  void _drawCoins(Canvas canvas) {
    for (final coin in coins) {
      if (coin.collected) continue;
      final cx = coin.x - worldOffset;
      if (cx < -30 || cx > screenW + 30) continue;

      // Coin glow
      final glowPaint = Paint()
        ..color = Colors.amber.withValues(alpha: 0.3)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawCircle(Offset(cx, coin.y), 12, glowPaint);

      // Coin body
      final coinPaint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(cx - 2, coin.y - 2),
          10,
          [Colors.yellow, Colors.amber.shade700],
        );
      canvas.drawCircle(Offset(cx, coin.y), 8, coinPaint);

      // Inner highlight
      final innerPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.5);
      canvas.drawCircle(Offset(cx - 2, coin.y - 2), 3, innerPaint);
    }
  }

  void _drawParticles(Canvas canvas) {
    for (final p in particles) {
      final alpha = p.life.clamp(0.0, 1.0);
      final paint = Paint()
        ..color = p.color.withValues(alpha: alpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      canvas.drawCircle(Offset(p.x, p.y), p.size * alpha, paint);
    }
  }

  void _drawUI(Canvas canvas, Size size) {
    if (state == GameState.playing) {
      _drawScore(canvas, size);
    } else if (state == GameState.menu) {
      _drawMenu(canvas, size);
    } else if (state == GameState.dead) {
      _drawScore(canvas, size);
      _drawDeathScreen(canvas, size);
    }
  }

  void _drawScore(Canvas canvas, Size size) {
    final scoreText = TextPainter(
      text: TextSpan(
        text: '$score',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 48,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(color: _purple, blurRadius: 10),
            Shadow(color: _orange, blurRadius: 20),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scoreText.paint(
      canvas,
      Offset((size.width - scoreText.width) / 2, 12),
    );
  }

  void _drawMenu(Canvas canvas, Size size) {
    // Title
    final titlePainter = TextPainter(
      text: const TextSpan(
        text: 'GRAVITY FLIP',
        style: TextStyle(
          color: Colors.white,
          fontSize: 42,
          fontWeight: FontWeight.w900,
          letterSpacing: 4,
          shadows: [
            Shadow(color: _purple, blurRadius: 15),
            Shadow(color: _orange, blurRadius: 30),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    titlePainter.paint(
      canvas,
      Offset((size.width - titlePainter.width) / 2, size.height * 0.25),
    );

    // Subtitle
    final subPainter = TextPainter(
      text: const TextSpan(
        text: 'TAP TO START',
        style: TextStyle(
          color: Colors.white70,
          fontSize: 20,
          fontWeight: FontWeight.w300,
          letterSpacing: 6,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    subPainter.paint(
      canvas,
      Offset((size.width - subPainter.width) / 2, size.height * 0.65),
    );

    // High score
    if (highScore > 0) {
      final hsPainter = TextPainter(
        text: TextSpan(
          text: 'BEST: $highScore',
          style: TextStyle(
            color: _orange.withValues(alpha: 0.8),
            fontSize: 18,
            fontWeight: FontWeight.w500,
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      hsPainter.paint(
        canvas,
        Offset((size.width - hsPainter.width) / 2, size.height * 0.72),
      );
    }
  }

  void _drawDeathScreen(Canvas canvas, Size size) {
    // Overlay
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.black.withValues(alpha: 0.4),
    );

    // Game Over
    final goPainter = TextPainter(
      text: const TextSpan(
        text: 'GAME OVER',
        style: TextStyle(
          color: Colors.white,
          fontSize: 36,
          fontWeight: FontWeight.w900,
          letterSpacing: 4,
          shadows: [
            Shadow(color: Color(0xFFE74C3C), blurRadius: 15),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    goPainter.paint(
      canvas,
      Offset((size.width - goPainter.width) / 2, size.height * 0.3),
    );

    // Score display
    final scorePainter = TextPainter(
      text: TextSpan(
        text: 'SCORE: $score',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 28,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scorePainter.paint(
      canvas,
      Offset((size.width - scorePainter.width) / 2, size.height * 0.42),
    );

    // High score
    final hsPainter = TextPainter(
      text: TextSpan(
        text: 'BEST: $highScore',
        style: TextStyle(
          color: _orange.withValues(alpha: 0.9),
          fontSize: 22,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    hsPainter.paint(
      canvas,
      Offset((size.width - hsPainter.width) / 2, size.height * 0.50),
    );

    // Tap to restart
    final restartPainter = TextPainter(
      text: const TextSpan(
        text: 'TAP TO RESTART',
        style: TextStyle(
          color: Colors.white60,
          fontSize: 18,
          fontWeight: FontWeight.w300,
          letterSpacing: 4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    restartPainter.paint(
      canvas,
      Offset((size.width - restartPainter.width) / 2, size.height * 0.65),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
