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
  runApp(const SliceStackApp());
}

class SliceStackApp extends StatelessWidget {
  const SliceStackApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Slice Stack',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(),
      home: const SliceStackGame(),
    );
  }
}

// Sunset palette colors
const List<Color> _palette = [
  Color(0xFFFF6B6B), // coral
  Color(0xFFFA8072), // salmon
  Color(0xFFFF8C42), // orange
  Color(0xFFFFAB40), // amber
  Color(0xFFFFD54F), // gold
];

Color _colorForLayer(int index) => _palette[index % _palette.length];

Color _darken(Color c, [double amount = 0.25]) {
  return Color.from(
    alpha: c.a,
    red: (c.r * (1 - amount)).clamp(0, 1),
    green: (c.g * (1 - amount)).clamp(0, 1),
    blue: (c.b * (1 - amount)).clamp(0, 1),
  );
}

class StackBlock {
  final double x;
  final double width;
  final Color color;
  StackBlock({required this.x, required this.width, required this.color});
}

class FallingPiece {
  double x;
  double y;
  double width;
  double velocityY;
  double velocityX;
  double rotation;
  double rotationSpeed;
  double opacity;
  Color color;
  FallingPiece({
    required this.x,
    required this.y,
    required this.width,
    required this.velocityY,
    required this.velocityX,
    required this.rotation,
    required this.rotationSpeed,
    required this.opacity,
    required this.color,
  });
}

class CrumbleBlock {
  double x, y, vx, vy, rotation, rotSpeed, opacity;
  double width, height;
  Color color;
  CrumbleBlock({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.rotation,
    required this.rotSpeed,
    required this.opacity,
    required this.width,
    required this.height,
    required this.color,
  });
}

enum GameState { menu, playing, gameOver }

class SliceStackGame extends StatefulWidget {
  const SliceStackGame({super.key});
  @override
  State<SliceStackGame> createState() => _SliceStackGameState();
}

class _SliceStackGameState extends State<SliceStackGame>
    with TickerProviderStateMixin {
  // Game state
  GameState _gameState = GameState.menu;
  final List<StackBlock> _tower = [];
  final List<FallingPiece> _fallingPieces = [];
  final List<CrumbleBlock> _crumbleBlocks = [];
  int _score = 0;
  int _highScore = 0;
  int _perfectStreak = 0;

  // Moving platform
  double _platformX = 0;
  double _platformWidth = 0;
  double _swingSpeed = 2.0;
  int _swingDirection = 1;

  // Dimensions
  static const double blockHeight = 22.0;
  static const double startWidth = 120.0;
  static const double perfectThreshold = 2.0;
  static const double minWidth = 5.0;
  static const double growAmount = 4.0;

  // Camera
  double _cameraY = 0;
  double _targetCameraY = 0;

  // Effects
  bool _showPerfect = false;
  double _perfectOpacity = 0;
  double _screenShakeX = 0;
  double _screenShakeY = 0;
  double _towerSwayAngle = 0;
  double _towerSwayTarget = 0;

  // Wind
  double _windOffset = 0;
  double _windPhase = 0;

  // Animation
  late AnimationController _gameLoop;
  DateTime _lastFrame = DateTime.now();

  // Perfect flash ring
  double _perfectRingRadius = 0;
  double _perfectRingOpacity = 0;

  @override
  void initState() {
    super.initState();
    _loadHighScore();

    _gameLoop = AnimationController(
      vsync: this,
      duration: const Duration(days: 1),
    )..addListener(_update);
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
      _gameState = GameState.playing;
      _tower.clear();
      _fallingPieces.clear();
      _crumbleBlocks.clear();
      _score = 0;
      _perfectStreak = 0;
      _cameraY = 0;
      _targetCameraY = 0;
      _showPerfect = false;
      _perfectOpacity = 0;
      _screenShakeX = 0;
      _screenShakeY = 0;
      _towerSwayAngle = 0;
      _towerSwayTarget = 0;
      _windOffset = 0;
      _windPhase = 0;
      _perfectRingRadius = 0;
      _perfectRingOpacity = 0;

      // Base block centered
      final screenWidth = MediaQuery.of(context).size.width;
      _tower.add(StackBlock(
        x: (screenWidth - startWidth) / 2,
        width: startWidth,
        color: _colorForLayer(0),
      ));

      // Setup moving platform
      _platformWidth = startWidth;
      _platformX = 0;
      _swingDirection = 1;
      _swingSpeed = 2.0;
    });

    _lastFrame = DateTime.now();
    if (!_gameLoop.isAnimating) {
      _gameLoop.repeat();
    }
  }

  void _update() {
    final now = DateTime.now();
    final dt = (now.difference(_lastFrame).inMicroseconds / 16667).clamp(0.1, 3.0);
    _lastFrame = now;

    if (_gameState == GameState.playing) {
      _updatePlaying(dt);
    } else if (_gameState == GameState.gameOver) {
      _updateGameOver(dt);
    }

    setState(() {});
  }

  void _updatePlaying(double dt) {
    final screenWidth = MediaQuery.of(context).size.width;

    // Wind effect at certain heights
    int windLevel = (_score / 10).floor();
    if (windLevel > 0) {
      _windPhase += 0.02 * dt * windLevel;
      _windOffset = sin(_windPhase) * (8.0 * windLevel).clamp(0, 30);
    }

    // Move platform
    _platformX += _swingSpeed * _swingDirection * dt + _windOffset * 0.05 * dt;

    if (_platformX + _platformWidth > screenWidth) {
      _swingDirection = -1;
    } else if (_platformX < 0) {
      _swingDirection = 1;
    }

    // Camera smooth follow
    _cameraY += (_targetCameraY - _cameraY) * 0.08 * dt;

    // Perfect text fade
    if (_showPerfect) {
      _perfectOpacity -= 0.02 * dt;
      if (_perfectOpacity <= 0) {
        _showPerfect = false;
        _perfectOpacity = 0;
      }
    }

    // Perfect ring expand
    if (_perfectRingOpacity > 0) {
      _perfectRingRadius += 3.0 * dt;
      _perfectRingOpacity -= 0.03 * dt;
      if (_perfectRingOpacity < 0) _perfectRingOpacity = 0;
    }

    // Screen shake decay
    _screenShakeX *= 0.85;
    _screenShakeY *= 0.85;

    // Tower sway decay
    _towerSwayAngle += (_towerSwayTarget - _towerSwayAngle) * 0.1 * dt;
    _towerSwayTarget *= 0.95;

    // Falling pieces
    _updateFallingPieces(dt);
  }

  void _updateGameOver(double dt) {
    // Update crumble blocks
    for (final block in _crumbleBlocks) {
      block.vy += 0.5 * dt; // gravity
      block.x += block.vx * dt;
      block.y += block.vy * dt;
      block.rotation += block.rotSpeed * dt;
      block.opacity -= 0.008 * dt;
    }
    _crumbleBlocks.removeWhere((b) => b.opacity <= 0);

    // Camera
    _cameraY += (_targetCameraY - _cameraY) * 0.05 * dt;

    // Screen shake decay
    _screenShakeX *= 0.9;
    _screenShakeY *= 0.9;

    if (_crumbleBlocks.isEmpty && _gameLoop.isAnimating) {
      // Keep loop running for menu rendering
    }
  }

  void _updateFallingPieces(double dt) {
    for (final piece in _fallingPieces) {
      piece.velocityY += 0.4 * dt;
      piece.y += piece.velocityY * dt;
      piece.x += piece.velocityX * dt;
      piece.rotation += piece.rotationSpeed * dt;
      piece.opacity -= 0.015 * dt;
    }
    _fallingPieces.removeWhere((p) => p.opacity <= 0);
  }

  void _dropPlatform() {
    if (_gameState != GameState.playing) return;

    final topBlock = _tower.last;
    final dropX = _platformX;
    final dropWidth = _platformWidth;

    // Calculate overlap
    final overlapLeft = max(dropX, topBlock.x);
    final overlapRight = min(dropX + dropWidth, topBlock.x + topBlock.width);
    final overlapWidth = overlapRight - overlapLeft;

    if (overlapWidth <= 0) {
      // Complete miss
      _triggerGameOver();
      return;
    }

    // Check for perfect
    final offset = (dropX - topBlock.x).abs();
    final isPerfect = offset <= perfectThreshold && (dropWidth - topBlock.width).abs() <= perfectThreshold;

    double newWidth;
    double newX;

    if (isPerfect) {
      _perfectStreak++;
      newX = topBlock.x;
      newWidth = topBlock.width;

      // Grow after 3+ consecutive perfects
      if (_perfectStreak >= 3) {
        newWidth = min(newWidth + growAmount, startWidth);
        newX = newX - growAmount / 2;
      }

      // Perfect effects
      _showPerfect = true;
      _perfectOpacity = 1.0;
      _perfectRingRadius = 0;
      _perfectRingOpacity = 1.0;
      _targetCameraY -= 2; // slight bounce

      HapticFeedback.mediumImpact();
    } else {
      _perfectStreak = 0;
      newX = overlapLeft;
      newWidth = overlapWidth;

      // Slice off piece
      if (dropX < topBlock.x) {
        // Overhangs left
        _fallingPieces.add(FallingPiece(
          x: dropX,
          y: 0, // will be positioned in paint
          width: topBlock.x - dropX,
          velocityY: 0,
          velocityX: -2,
          rotation: 0,
          rotationSpeed: 0.05 + Random().nextDouble() * 0.05,
          opacity: 1.0,
          color: _colorForLayer(_tower.length),
        ));
      }
      if (dropX + dropWidth > topBlock.x + topBlock.width) {
        // Overhangs right
        _fallingPieces.add(FallingPiece(
          x: topBlock.x + topBlock.width,
          y: 0,
          width: (dropX + dropWidth) - (topBlock.x + topBlock.width),
          velocityY: 0,
          velocityX: 2,
          rotation: 0,
          rotationSpeed: -(0.05 + Random().nextDouble() * 0.05),
          opacity: 1.0,
          color: _colorForLayer(_tower.length),
        ));
      }

      // Near miss sway
      if (newWidth < topBlock.width * 0.5) {
        _towerSwayTarget = (dropX > topBlock.x ? 0.02 : -0.02);
      }

      HapticFeedback.lightImpact();
    }

    if (newWidth < minWidth) {
      _triggerGameOver();
      return;
    }

    // Add new block
    _tower.add(StackBlock(
      x: newX,
      width: newWidth,
      color: _colorForLayer(_tower.length),
    ));
    _score = _tower.length - 1;

    // Update platform for next swing
    _platformWidth = newWidth;
    _platformX = Random().nextBool() ? 0 : MediaQuery.of(context).size.width - newWidth;
    _swingDirection = _platformX < MediaQuery.of(context).size.width / 2 ? 1 : -1;

    // Speed up
    _swingSpeed = 2.0 + (_score ~/ 5) * 0.5;

    // Camera follows up
    if (_tower.length > 8) {
      _targetCameraY = (_tower.length - 8) * blockHeight.toDouble();
    }
  }

  void _triggerGameOver() {
    _gameState = GameState.gameOver;

    // Update high score
    if (_score > _highScore) {
      _highScore = _score;
      _saveHighScore();
    }

    // Screen shake
    _screenShakeX = 8;
    _screenShakeY = 6;

    // Crumble animation - break tower into pieces
    final rng = Random();
    for (int i = _tower.length - 1; i >= 0; i--) {
      final block = _tower[i];
      final blockY = i * blockHeight;
      // Split each block into 2-3 pieces
      int pieces = 2 + rng.nextInt(2);
      double pieceWidth = block.width / pieces;
      for (int p = 0; p < pieces; p++) {
        _crumbleBlocks.add(CrumbleBlock(
          x: block.x + p * pieceWidth,
          y: blockY,
          vx: (rng.nextDouble() - 0.5) * 6,
          vy: -(rng.nextDouble() * 4 + ((_tower.length - i) * 0.5)),
          rotation: 0,
          rotSpeed: (rng.nextDouble() - 0.5) * 0.2,
          opacity: 1.0,
          width: pieceWidth,
          height: blockHeight,
          color: block.color,
        ));
      }
    }
    _tower.clear();

    HapticFeedback.heavyImpact();
  }

  @override
  void dispose() {
    _gameLoop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GestureDetector(
        onTapDown: (_) {
          if (_gameState == GameState.playing) {
            _dropPlatform();
          }
        },
        child: Stack(
          children: [
            // Game canvas
            CustomPaint(
              painter: _GamePainter(
                tower: _tower,
                fallingPieces: _fallingPieces,
                crumbleBlocks: _crumbleBlocks,
                cameraY: _cameraY,
                score: _score,
                highScore: _highScore,
                platformX: _platformX,
                platformWidth: _platformWidth,
                towerLength: _tower.length,
                gameState: _gameState,
                showPerfect: _showPerfect,
                perfectOpacity: _perfectOpacity,
                screenShakeX: _screenShakeX,
                screenShakeY: _screenShakeY,
                towerSwayAngle: _towerSwayAngle,
                perfectRingRadius: _perfectRingRadius,
                perfectRingOpacity: _perfectRingOpacity,
                perfectStreak: _perfectStreak,
              ),
              size: Size.infinite,
            ),

            // UI overlay
            if (_gameState == GameState.menu) _buildMenu(),
            if (_gameState == GameState.gameOver) _buildGameOver(),
          ],
        ),
      ),
    );
  }

  Widget _buildMenu() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'SLICE\nSTACK',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 52,
              fontWeight: FontWeight.w900,
              color: Color(0xFFFFD54F),
              letterSpacing: 6,
              height: 1.1,
              shadows: [
                Shadow(color: Color(0x80000000), offset: Offset(3, 3), blurRadius: 8),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (_highScore > 0)
            Text(
              'BEST: $_highScore',
              style: const TextStyle(
                fontSize: 18,
                color: Color(0xAAFFFFFF),
                letterSpacing: 3,
              ),
            ),
          const SizedBox(height: 48),
          GestureDetector(
            onTap: _startGame,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFF6B6B),
                borderRadius: BorderRadius.circular(30),
                boxShadow: const [
                  BoxShadow(color: Color(0x40000000), offset: Offset(0, 4), blurRadius: 12),
                ],
              ),
              child: const Text(
                'TAP TO PLAY',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameOver() {
    final isNewHigh = _score == _highScore && _score > 0;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'GAME OVER',
            style: TextStyle(
              fontSize: 42,
              fontWeight: FontWeight.w900,
              color: Color(0xFFFF6B6B),
              letterSpacing: 4,
              shadows: [
                Shadow(color: Color(0x80000000), offset: Offset(2, 2), blurRadius: 6),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'SCORE: $_score',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 8),
          if (isNewHigh)
            const Text(
              'NEW BEST!',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFFFFD54F),
                letterSpacing: 3,
              ),
            )
          else
            Text(
              'BEST: $_highScore',
              style: const TextStyle(
                fontSize: 18,
                color: Color(0xAAFFFFFF),
                letterSpacing: 2,
              ),
            ),
          const SizedBox(height: 40),
          GestureDetector(
            onTap: _startGame,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFF8C42),
                borderRadius: BorderRadius.circular(30),
                boxShadow: const [
                  BoxShadow(color: Color(0x40000000), offset: Offset(0, 4), blurRadius: 12),
                ],
              ),
              child: const Text(
                'PLAY AGAIN',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: 3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GamePainter extends CustomPainter {
  final List<StackBlock> tower;
  final List<FallingPiece> fallingPieces;
  final List<CrumbleBlock> crumbleBlocks;
  final double cameraY;
  final int score;
  final int highScore;
  final double platformX;
  final double platformWidth;
  final int towerLength;
  final GameState gameState;
  final bool showPerfect;
  final double perfectOpacity;
  final double screenShakeX;
  final double screenShakeY;
  final double towerSwayAngle;
  final double perfectRingRadius;
  final double perfectRingOpacity;
  final int perfectStreak;

  static const double blockHeight = 22.0;

  _GamePainter({
    required this.tower,
    required this.fallingPieces,
    required this.crumbleBlocks,
    required this.cameraY,
    required this.score,
    required this.highScore,
    required this.platformX,
    required this.platformWidth,
    required this.towerLength,
    required this.gameState,
    required this.showPerfect,
    required this.perfectOpacity,
    required this.screenShakeX,
    required this.screenShakeY,
    required this.towerSwayAngle,
    required this.perfectRingRadius,
    required this.perfectRingOpacity,
    required this.perfectStreak,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Background gradient - brightens as score increases
    final brightnessShift = (score * 2).clamp(0, 40).toDouble();
    final bgTop = Color.fromARGB(
      255,
      (0x2D + brightnessShift).round().clamp(0, 80),
      (0x1B + brightnessShift * 0.5).round().clamp(0, 60),
      (0x69 + brightnessShift * 0.3).round().clamp(0, 130),
    );
    const bgBottom = Color(0xFF1A0533);
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bgTop, bgBottom],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    // Apply screen shake
    canvas.save();
    canvas.translate(screenShakeX * (Random().nextDouble() - 0.5) * 2,
        screenShakeY * (Random().nextDouble() - 0.5) * 2);

    // Tower base Y position
    final baseY = size.height - 100;

    // Apply tower sway
    if (towerSwayAngle.abs() > 0.001) {
      canvas.save();
      canvas.translate(size.width / 2, baseY);
      // Use a small rotation matrix approach
      canvas.rotate(towerSwayAngle);
      canvas.translate(-size.width / 2, -baseY);
    }

    // Draw tower blocks
    for (int i = 0; i < tower.length; i++) {
      final block = tower[i];
      final y = baseY - (i + 1) * blockHeight + cameraY;

      if (y > size.height + blockHeight || y < -blockHeight) continue;

      _drawBlock(canvas, block.x, y, block.width, blockHeight, block.color);
    }

    if (towerSwayAngle.abs() > 0.001) {
      canvas.restore();
    }

    // Draw moving platform (only when playing)
    if (gameState == GameState.playing) {
      final platY = baseY - (towerLength) * blockHeight + cameraY - blockHeight;
      final platColor = _colorForLayer(towerLength);
      _drawBlock(canvas, platformX, platY, platformWidth, blockHeight, platColor);
    }

    // Draw falling pieces
    for (final piece in fallingPieces) {
      final y = baseY - (towerLength) * blockHeight + cameraY - blockHeight;
      canvas.save();
      final cx = piece.x + piece.width / 2;
      canvas.translate(cx, y + piece.y + blockHeight / 2);
      canvas.rotate(piece.rotation);
      canvas.translate(-cx, -(y + piece.y + blockHeight / 2));

      final paint = Paint()
        ..color = piece.color.withValues(alpha: piece.opacity.clamp(0, 1));
      canvas.drawRect(
        Rect.fromLTWH(piece.x, y + piece.y, piece.width, blockHeight),
        paint,
      );
      canvas.restore();
    }

    // Draw crumble blocks
    for (final block in crumbleBlocks) {
      final y = baseY - block.y + cameraY + block.vy * 0; // y is updated in state
      canvas.save();
      canvas.translate(block.x + block.width / 2, baseY - block.y + cameraY);
      canvas.rotate(block.rotation);
      final paint = Paint()
        ..color = block.color.withValues(alpha: block.opacity.clamp(0, 1));
      canvas.drawRect(
        Rect.fromLTWH(-block.width / 2, -block.height / 2, block.width, block.height),
        paint,
      );
      canvas.restore();
    }

    // Perfect ring effect
    if (perfectRingOpacity > 0) {
      final ringPaint = Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: perfectRingOpacity.clamp(0, 1))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3;
      final ringCenter = Offset(size.width / 2, baseY - (towerLength - 1) * blockHeight + cameraY);
      canvas.drawCircle(ringCenter, perfectRingRadius, ringPaint);
    }

    // Perfect text
    if (showPerfect && perfectOpacity > 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: perfectStreak >= 3 ? 'PERFECT! +GROW' : 'PERFECT!',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: const Color(0xFFFFD54F).withValues(alpha: perfectOpacity.clamp(0, 1)),
            letterSpacing: 4,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: (perfectOpacity * 0.5).clamp(0, 1)),
                offset: const Offset(2, 2),
                blurRadius: 4,
              ),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(
          (size.width - tp.width) / 2,
          baseY - (towerLength + 1) * blockHeight + cameraY - 20 + (1 - perfectOpacity) * 30,
        ),
      );
    }

    canvas.restore(); // screen shake

    // Score display (top left)
    if (gameState == GameState.playing) {
      _drawScore(canvas, size);
    }

    // Height counter on right side
    if (gameState == GameState.playing && score > 0) {
      final heightTp = TextPainter(
        text: TextSpan(
          text: '$score',
          style: TextStyle(
            fontSize: 64,
            fontWeight: FontWeight.w900,
            color: Colors.white.withValues(alpha: 0.12),
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      heightTp.paint(canvas, Offset(size.width - heightTp.width - 20, size.height / 2 - 32));
    }
  }

  void _drawBlock(Canvas canvas, double x, double y, double w, double h, Color color) {
    // Main face
    final mainPaint = Paint()..color = color;
    canvas.drawRect(Rect.fromLTWH(x, y, w, h), mainPaint);

    // Right shadow (3D effect)
    final rightShadow = Paint()..color = _darken(color, 0.3);
    const shadowW = 4.0;
    canvas.drawRect(Rect.fromLTWH(x + w - shadowW, y, shadowW, h), rightShadow);

    // Bottom shadow
    final bottomShadow = Paint()..color = _darken(color, 0.2);
    const shadowH = 4.0;
    canvas.drawRect(Rect.fromLTWH(x, y + h - shadowH, w, shadowH), bottomShadow);

    // Top highlight
    final highlight = Paint()
      ..color = Colors.white.withValues(alpha: 0.15);
    canvas.drawRect(Rect.fromLTWH(x, y, w, 2), highlight);
  }

  void _drawScore(Canvas canvas, Size size) {
    final scoreTp = TextPainter(
      text: TextSpan(
        text: 'SCORE  $score',
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Color(0xCCFFFFFF),
          letterSpacing: 2,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    scoreTp.paint(canvas, const Offset(20, 60));

    if (highScore > 0) {
      final bestTp = TextPainter(
        text: TextSpan(
          text: 'BEST  $highScore',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Color(0x88FFFFFF),
            letterSpacing: 2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      bestTp.paint(canvas, const Offset(20, 82));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
