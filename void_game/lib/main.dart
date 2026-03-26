import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const VoidApp());
}

class VoidApp extends StatelessWidget {
  const VoidApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: VoidGame(),
    );
  }
}

// A wall segment defined by two endpoints
class Wall {
  final Offset p1;
  final Offset p2;
  final double thickness;
  double animProgress; // 0..1 ink spread animation
  final double createdAt; // game time when created

  Wall({
    required this.p1,
    required this.p2,
    this.thickness = 4.0,
    this.animProgress = 0.0,
    required this.createdAt,
  });

  Offset get center => (p1 + p2) / 2;

  // Distance from a point to this line segment
  double distanceTo(Offset point) {
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq == 0) return (point - p1).distance;
    var t = ((point.dx - p1.dx) * dx + (point.dy - p1.dy) * dy) / lenSq;
    t = t.clamp(0.0, 1.0);
    final proj = Offset(p1.dx + t * dx, p1.dy + t * dy);
    return (point - proj).distance;
  }
}

// Trail point for the fading trail behind the dot
class TrailPoint {
  final Offset position;
  double age; // seconds since creation
  TrailPoint(this.position, this.age);
}

// Ink splatter particle for death effect
class SplatterParticle {
  Offset position;
  Offset velocity;
  double size;
  double life; // 0..1, decreases over time

  SplatterParticle({
    required this.position,
    required this.velocity,
    required this.size,
    this.life = 1.0,
  });
}

enum GameState { waiting, playing, dead }

class VoidGame extends StatefulWidget {
  const VoidGame({super.key});

  @override
  State<VoidGame> createState() => _VoidGameState();
}

class _VoidGameState extends State<VoidGame>
    with SingleTickerProviderStateMixin {
  // Game state
  GameState _state = GameState.waiting;
  Offset _playerPos = Offset.zero;
  Offset _worldOffset = Offset.zero; // camera offset (player stays centered)
  double _score = 0;
  int _highScore = 0;
  double _totalDistance = 0;
  double _gameTime = 0;

  // Walls
  final List<Wall> _walls = [];
  double _lastWallSpawnDist = 0;
  double _corridorWidth = 120.0;
  final _random = Random();

  // Movement
  Offset? _dragStart;
  Offset _lastPlayerWorldPos = Offset.zero;
  double _currentSpeed = 0;

  // Trail
  final List<TrailPoint> _trail = [];

  // Death effect
  final List<SplatterParticle> _splatter = [];
  double _deathTimer = 0;
  bool _inverted = false;
  Offset _deathPos = Offset.zero;

  // Animation
  late AnimationController _ticker;
  double _lastTickTime = 0;

  // Screen size
  Size _screenSize = Size.zero;

  // Wall generation state
  Offset _lastCorridorDir = const Offset(0, -1);
  Offset _corridorTip = Offset.zero;
  double _corridorAngle = -pi / 2; // pointing up initially

  @override
  void initState() {
    super.initState();
    _loadHighScore();
    _ticker = AnimationController(
      vsync: this,
      duration: const Duration(days: 1), // run forever
    )..addListener(_tick);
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

  void _startGame() {
    _state = GameState.playing;
    _playerPos = Offset(_screenSize.width / 2, _screenSize.height / 2);
    _worldOffset = Offset.zero;
    _lastPlayerWorldPos = Offset.zero;
    _score = 0;
    _totalDistance = 0;
    _gameTime = 0;
    _walls.clear();
    _trail.clear();
    _splatter.clear();
    _lastWallSpawnDist = 0;
    _corridorWidth = 120.0;
    _currentSpeed = 0;
    _inverted = false;
    _deathTimer = 0;
    _corridorAngle = -pi / 2;
    _corridorTip = Offset.zero;
    _lastCorridorDir = const Offset(0, -1);

    // Generate initial corridor walls around spawn
    _generateInitialCorridor();

    _lastTickTime = 0;
    _ticker.forward(from: 0);
  }

  void _generateInitialCorridor() {
    // Create a safe corridor extending in all directions from spawn
    final center = Offset.zero; // world coords
    const len = 300.0;
    const halfW = 60.0;

    // Vertical corridor
    _walls.add(Wall(
      p1: Offset(center.dx - halfW, center.dy - len),
      p2: Offset(center.dx - halfW, center.dy + 80),
      createdAt: 0,
      animProgress: 1.0,
    ));
    _walls.add(Wall(
      p1: Offset(center.dx + halfW, center.dy - len),
      p2: Offset(center.dx + halfW, center.dy + 80),
      createdAt: 0,
      animProgress: 1.0,
    ));
    // Bottom cap
    _walls.add(Wall(
      p1: Offset(center.dx - halfW, center.dy + 80),
      p2: Offset(center.dx + halfW, center.dy + 80),
      createdAt: 0,
      animProgress: 1.0,
    ));

    _corridorTip = Offset(center.dx, center.dy - len);
  }

  void _tick() {
    final elapsed = _ticker.lastElapsedDuration?.inMicroseconds ?? 0;
    final t = elapsed / 1e6;
    final dt = _lastTickTime == 0 ? 1 / 60 : (t - _lastTickTime).clamp(0.0, 0.05);
    _lastTickTime = t;

    if (_state == GameState.playing) {
      _gameTime += dt;
      _updatePlaying(dt);
    } else if (_state == GameState.dead) {
      _updateDead(dt);
    }

    setState(() {});
  }

  void _updatePlaying(double dt) {
    // Update wall animations
    for (final wall in _walls) {
      if (wall.animProgress < 1.0) {
        wall.animProgress = (wall.animProgress + dt / 0.2).clamp(0.0, 1.0);
      }
    }

    // Update trail
    for (final tp in _trail) {
      tp.age += dt;
    }
    _trail.removeWhere((tp) => tp.age > 1.0);

    // Add trail point
    if (_currentSpeed > 5) {
      _trail.add(TrailPoint(
        _playerWorldPos,
        0,
      ));
    }

    // Score
    _score = _totalDistance / 10;

    // Narrow corridor over time
    _corridorWidth = (120.0 - _gameTime * 1.2).clamp(40.0, 120.0);

    // Generate walls ahead
    _generateWalls();

    // Cull distant walls
    _cullWalls();

    // Check collisions
    _checkCollision();
  }

  Offset get _playerWorldPos => _playerPos + _worldOffset * -1;

  void _generateWalls() {
    final playerWorld = Offset(-_worldOffset.dx, -_worldOffset.dy);
    final distFromTip = (playerWorld - _corridorTip).distance;

    // Generate more corridor when player gets within 400px of the tip
    if (distFromTip < 400 || _walls.length < 10) {
      _extendCorridor();
    }
  }

  void _extendCorridor() {
    final segmentLength = 80.0 + _random.nextDouble() * 60;
    final halfW = _corridorWidth / 2;

    // Decide corridor direction change
    final turnChance = 0.3 + (_gameTime * 0.01).clamp(0.0, 0.3);
    final sharpTurnChance = 0.05 + (_gameTime * 0.005).clamp(0.0, 0.15);

    double angleChange = 0;
    if (_random.nextDouble() < sharpTurnChance) {
      // Sharp turn
      angleChange = (_random.nextBool() ? 1 : -1) * (pi / 3 + _random.nextDouble() * pi / 6);
    } else if (_random.nextDouble() < turnChance) {
      // Gentle turn
      angleChange = (_random.nextBool() ? 1 : -1) * (pi / 8 + _random.nextDouble() * pi / 6);
    }

    _corridorAngle += angleChange;

    final dir = Offset(cos(_corridorAngle), sin(_corridorAngle));
    final perp = Offset(-dir.dy, dir.dx);

    final newTip = _corridorTip + dir * segmentLength;

    // Left wall
    _walls.add(Wall(
      p1: _corridorTip + perp * halfW,
      p2: newTip + perp * halfW,
      createdAt: _gameTime,
    ));

    // Right wall
    _walls.add(Wall(
      p1: _corridorTip - perp * halfW,
      p2: newTip - perp * halfW,
      createdAt: _gameTime,
    ));

    // Occasional obstacles inside corridor
    if (_gameTime > 3 && _random.nextDouble() < 0.25 + (_gameTime * 0.005).clamp(0.0, 0.25)) {
      final obstaclePos = _corridorTip + dir * (segmentLength * 0.5);
      final side = _random.nextBool() ? 1.0 : -1.0;
      final obstLen = halfW * (0.3 + _random.nextDouble() * 0.4);
      _walls.add(Wall(
        p1: obstaclePos + perp * (halfW * side),
        p2: obstaclePos + perp * (halfW * side - obstLen * side),
        createdAt: _gameTime,
        thickness: 3.0,
      ));
    }

    // Dead-end branches after some time
    if (_gameTime > 8 && _random.nextDouble() < 0.15) {
      final branchStart = _corridorTip + dir * (segmentLength * 0.3);
      final branchAngle = _corridorAngle + (_random.nextBool() ? 1 : -1) * (pi / 3);
      final branchDir = Offset(cos(branchAngle), sin(branchAngle));
      final branchPerp = Offset(-branchDir.dy, branchDir.dx);
      final branchLen = 60.0 + _random.nextDouble() * 40;
      final branchW = halfW * 0.8;
      final branchEnd = branchStart + branchDir * branchLen;

      // Branch walls
      _walls.add(Wall(p1: branchStart + branchPerp * branchW, p2: branchEnd + branchPerp * branchW, createdAt: _gameTime));
      _walls.add(Wall(p1: branchStart - branchPerp * branchW, p2: branchEnd - branchPerp * branchW, createdAt: _gameTime));
      // Cap
      _walls.add(Wall(p1: branchEnd + branchPerp * branchW, p2: branchEnd - branchPerp * branchW, createdAt: _gameTime));
    }

    _corridorTip = newTip;
  }

  void _cullWalls() {
    final playerWorld = Offset(-_worldOffset.dx, -_worldOffset.dy);
    _walls.removeWhere((wall) {
      final dist = (wall.center - playerWorld).distance;
      return dist > 1200;
    });
  }

  void _checkCollision() {
    final playerWorld = Offset(-_worldOffset.dx, -_worldOffset.dy);
    const playerRadius = 8.0;

    // Check screen edges
    if (_playerPos.dx < playerRadius ||
        _playerPos.dx > _screenSize.width - playerRadius ||
        _playerPos.dy < playerRadius ||
        _playerPos.dy > _screenSize.height - playerRadius) {
      _die(playerWorld);
      return;
    }

    // Check wall collisions
    for (final wall in _walls) {
      if (wall.animProgress < 0.3) continue; // not solid yet
      final dist = wall.distanceTo(playerWorld);
      if (dist < playerRadius + wall.thickness / 2) {
        _die(playerWorld);
        return;
      }
    }
  }

  void _die(Offset worldPos) {
    _state = GameState.dead;
    _deathPos = worldPos;
    _deathTimer = 0;
    _inverted = true;

    // Update high score
    final score = _score.floor();
    if (score > _highScore) {
      _highScore = score;
      _saveHighScore();
    }

    // Generate splatter particles
    _splatter.clear();
    for (int i = 0; i < 30; i++) {
      final angle = _random.nextDouble() * 2 * pi;
      final speed = 50 + _random.nextDouble() * 200;
      _splatter.add(SplatterParticle(
        position: _deathPos,
        velocity: Offset(cos(angle) * speed, sin(angle) * speed),
        size: 2 + _random.nextDouble() * 6,
      ));
    }

    // Haptic feedback
    HapticFeedback.heavyImpact();
  }

  void _updateDead(double dt) {
    _deathTimer += dt;

    // Un-invert after 0.3s
    if (_deathTimer > 0.3) {
      _inverted = false;
    }

    // Update splatter
    for (final p in _splatter) {
      p.position += p.velocity * dt;
      p.velocity *= 0.95;
      p.life -= dt * 1.5;
    }
    _splatter.removeWhere((p) => p.life <= 0);
  }

  void _onPanStart(DragStartDetails details) {
    if (_state == GameState.dead && _deathTimer > 0.5) {
      _startGame();
      return;
    }
    if (_state == GameState.waiting) {
      _startGame();
    }
    _dragStart = details.localPosition;
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (_state != GameState.playing) return;

    final delta = details.delta;
    final speed = delta.distance;
    _currentSpeed = speed / (1 / 60); // approximate px/s

    // Move the world (camera follows player)
    _worldOffset += delta;
    _totalDistance += speed;
  }

  void _onPanEnd(DragEndDetails details) {
    _currentSpeed = 0;
  }

  void _onTapUp(TapUpDetails details) {
    if (_state == GameState.dead && _deathTimer > 0.5) {
      _startGame();
    } else if (_state == GameState.waiting) {
      _startGame();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _screenSize = MediaQuery.of(context).size;
    _playerPos = Offset(_screenSize.width / 2, _screenSize.height / 2);

    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      onTapUp: _onTapUp,
      child: CustomPaint(
        painter: VoidPainter(
          state: _state,
          playerPos: _playerPos,
          worldOffset: _worldOffset,
          walls: _walls,
          trail: _trail,
          splatter: _splatter,
          score: _score.floor(),
          highScore: _highScore,
          inverted: _inverted,
          screenSize: _screenSize,
          gameTime: _gameTime,
          currentSpeed: _currentSpeed,
          deathPos: _deathPos,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class VoidPainter extends CustomPainter {
  final GameState state;
  final Offset playerPos;
  final Offset worldOffset;
  final List<Wall> walls;
  final List<TrailPoint> trail;
  final List<SplatterParticle> splatter;
  final int score;
  final int highScore;
  final bool inverted;
  final Size screenSize;
  final double gameTime;
  final double currentSpeed;
  final Offset deathPos;

  VoidPainter({
    required this.state,
    required this.playerPos,
    required this.worldOffset,
    required this.walls,
    required this.trail,
    required this.splatter,
    required this.score,
    required this.highScore,
    required this.inverted,
    required this.screenSize,
    required this.gameTime,
    required this.currentSpeed,
    required this.deathPos,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Background - slightly darkens as game progresses
    final bgDarken = (gameTime * 0.003).clamp(0.0, 0.08);
    final bgColor = inverted
        ? Colors.black
        : Color.fromRGBO(
            (255 * (1 - bgDarken)).round(),
            (255 * (1 - bgDarken)).round(),
            (255 * (1 - bgDarken)).round(),
            1,
          );
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height),
        Paint()..color = bgColor);

    final wallColor = inverted ? Colors.white : Colors.black;
    final dotColor = inverted ? Colors.black : Colors.white;
    final shadowColor = inverted
        ? Colors.white.withValues(alpha: 0.3)
        : Colors.black.withValues(alpha: 0.15);

    canvas.save();

    // Draw trail (in world space, translated to screen)
    _drawTrail(canvas, wallColor);

    // Draw walls
    _drawWalls(canvas, wallColor);

    // Draw splatter (death particles)
    if (state == GameState.dead) {
      _drawSplatter(canvas, wallColor);
    }

    canvas.restore();

    // Draw player dot (always at screen center)
    if (state == GameState.playing) {
      _drawPlayer(canvas, dotColor, shadowColor);
    }

    // Draw score
    _drawScore(canvas, size, wallColor);

    // Draw start prompt
    if (state == GameState.waiting) {
      _drawStartPrompt(canvas, size);
    }
  }

  void _drawTrail(Canvas canvas, Color wallColor) {
    for (final tp in trail) {
      final opacity = (1.0 - tp.age).clamp(0.0, 1.0) * 0.3;
      final screenPos = Offset(
        tp.position.dx + worldOffset.dx,
        tp.position.dy + worldOffset.dy,
      );
      // Only draw if on screen (with margin)
      if (screenPos.dx > -50 &&
          screenPos.dx < screenSize.width + 50 &&
          screenPos.dy > -50 &&
          screenPos.dy < screenSize.height + 50) {
        canvas.drawCircle(
          screenPos,
          3 * (1 - tp.age * 0.5),
          Paint()
            ..color = (inverted ? Colors.white : Colors.grey).withValues(alpha: opacity),
        );
      }
    }
  }

  void _drawWalls(Canvas canvas, Color wallColor) {
    final playerWorld = Offset(-worldOffset.dx, -worldOffset.dy);

    for (final wall in walls) {
      if (wall.animProgress <= 0) continue;

      // Calculate screen positions
      final sp1 = Offset(
        wall.p1.dx + worldOffset.dx,
        wall.p1.dy + worldOffset.dy,
      );
      final sp2 = Offset(
        wall.p2.dx + worldOffset.dx,
        wall.p2.dy + worldOffset.dy,
      );

      // Frustum cull
      if (!_isSegmentOnScreen(sp1, sp2)) continue;

      // Ink spread animation: draw from center outward
      final center = (sp1 + sp2) / 2;
      final animP = _easeOutCubic(wall.animProgress);
      final ap1 = Offset.lerp(center, sp1, animP)!;
      final ap2 = Offset.lerp(center, sp2, animP)!;

      // Near-miss glow
      final distToPlayer = wall.distanceTo(playerWorld);
      Color color = wallColor;
      if (state == GameState.playing && distToPlayer < 30 && wall.animProgress >= 0.3) {
        final glow = ((30 - distToPlayer) / 30).clamp(0.0, 1.0);
        color = Color.lerp(wallColor, Colors.red, glow * 0.5)!;
      }

      final paint = Paint()
        ..color = color.withValues(alpha: wall.animProgress)
        ..strokeWidth = wall.thickness * animP
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      canvas.drawLine(ap1, ap2, paint);
    }
  }

  bool _isSegmentOnScreen(Offset p1, Offset p2) {
    const margin = 100.0;
    final rect = Rect.fromLTRB(
      -margin,
      -margin,
      screenSize.width + margin,
      screenSize.height + margin,
    );
    return rect.contains(p1) || rect.contains(p2) ||
        _segmentIntersectsRect(p1, p2, rect);
  }

  bool _segmentIntersectsRect(Offset p1, Offset p2, Rect rect) {
    // Simple check: if both points are on same side of any edge, segment is outside
    if (p1.dx < rect.left && p2.dx < rect.left) return false;
    if (p1.dx > rect.right && p2.dx > rect.right) return false;
    if (p1.dy < rect.top && p2.dy < rect.top) return false;
    if (p1.dy > rect.bottom && p2.dy > rect.bottom) return false;
    return true;
  }

  double _easeOutCubic(double t) {
    return 1 - pow(1 - t, 3).toDouble();
  }

  void _drawSplatter(Canvas canvas, Color wallColor) {
    for (final p in splatter) {
      final screenPos = Offset(
        p.position.dx + worldOffset.dx,
        p.position.dy + worldOffset.dy,
      );
      final opacity = p.life.clamp(0.0, 1.0);
      canvas.drawCircle(
        screenPos,
        p.size * opacity,
        Paint()..color = wallColor.withValues(alpha: opacity * 0.8),
      );
    }
  }

  void _drawPlayer(Canvas canvas, Color dotColor, Color shadowColor) {
    // Shadow
    canvas.drawCircle(
      playerPos + const Offset(1, 2),
      9,
      Paint()..color = shadowColor,
    );
    // Dot
    canvas.drawCircle(
      playerPos,
      8,
      Paint()..color = dotColor,
    );
    // Subtle border so white dot visible on white bg
    canvas.drawCircle(
      playerPos,
      8,
      Paint()
        ..color = Colors.grey.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _drawScore(Canvas canvas, Size size, Color wallColor) {
    if (state == GameState.waiting) return;

    // Current score at top
    final scorePainter = TextPainter(
      text: TextSpan(
        text: '${score}',
        style: TextStyle(
          color: wallColor.withValues(alpha: 0.1),
          fontSize: 72,
          fontWeight: FontWeight.w100,
          letterSpacing: 4,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    scorePainter.paint(
      canvas,
      Offset((size.width - scorePainter.width) / 2, 60),
    );

    // High score after death
    if (state == GameState.dead && highScore > 0) {
      final hsPainter = TextPainter(
        text: TextSpan(
          text: 'best: $highScore',
          style: TextStyle(
            color: wallColor.withValues(alpha: 0.15),
            fontSize: 20,
            fontWeight: FontWeight.w300,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      hsPainter.paint(
        canvas,
        Offset((size.width - hsPainter.width) / 2, size.height - 80),
      );
    }
  }

  void _drawStartPrompt(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'drag to move',
        style: TextStyle(
          color: Colors.black.withValues(alpha: 0.12),
          fontSize: 18,
          fontWeight: FontWeight.w300,
          letterSpacing: 6,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset((size.width - painter.width) / 2, size.height / 2 + 60),
    );

    if (highScore > 0) {
      final hsPainter = TextPainter(
        text: TextSpan(
          text: 'best: $highScore',
          style: TextStyle(
            color: Colors.black.withValues(alpha: 0.1),
            fontSize: 16,
            fontWeight: FontWeight.w300,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      hsPainter.paint(
        canvas,
        Offset((size.width - hsPainter.width) / 2, size.height / 2 + 100),
      );
    }

    // Draw the player dot in waiting state too
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      8,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(size.width / 2, size.height / 2),
      8,
      Paint()
        ..color = Colors.grey.withValues(alpha: 0.2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
