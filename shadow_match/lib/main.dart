import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─── Colors ───
const kBg = Color(0xFFF5F0E1);
const kDark = Color(0xFF3A3A3A);
const kGreen = Color(0xFF4CAF50);
const kRed = Color(0xFFE53935);
const kBorder = Color(0xFF2A2A2A);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ShadowMatchApp());
}

class ShadowMatchApp extends StatelessWidget {
  const ShadowMatchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Shadow Match',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto'),
      home: const HomeScreen(),
    );
  }
}

// ─── Home Screen ───
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _highScore = 0;
  int _highLevel = 0;
  late AnimationController _pulseCtrl;
  late Animation<double> _pulse;

  @override
  void initState() {
    super.initState();
    _loadHighScore();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulse = Tween(begin: 0.95, end: 1.05).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _highScore = prefs.getInt('highScore') ?? 0;
      _highLevel = prefs.getInt('highLevel') ?? 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ScaleTransition(
                scale: _pulse,
                child: CustomPaint(
                  size: const Size(80, 80),
                  painter: _LogoPainter(),
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'SHADOW MATCH',
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  color: kDark,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Match the shape to its shadow',
                style: TextStyle(
                  fontSize: 14,
                  color: kDark.withValues(alpha: 0.6),
                  letterSpacing: 1,
                ),
              ),
              const SizedBox(height: 48),
              _MenuButton(
                label: 'PLAY',
                onTap: () {
                  Navigator.of(context)
                      .push(
                        PageRouteBuilder(
                          pageBuilder: (_, __, ___) => const GameScreen(),
                          transitionsBuilder: (_, anim, __, child) {
                            return FadeTransition(opacity: anim, child: child);
                          },
                          transitionDuration: const Duration(milliseconds: 400),
                        ),
                      )
                      .then((_) => _loadHighScore());
                },
              ),
              const SizedBox(height: 40),
              if (_highScore > 0) ...[
                Text(
                  'HIGH SCORE: $_highScore',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: kDark.withValues(alpha: 0.7),
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'LEVEL: $_highLevel',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: kDark.withValues(alpha: 0.5),
                    letterSpacing: 1,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.2, size.height * 0.1)
      ..lineTo(size.width * 0.8, size.height * 0.1)
      ..lineTo(size.width * 0.8, size.height * 0.5)
      ..lineTo(size.width * 0.5, size.height * 0.5)
      ..lineTo(size.width * 0.5, size.height * 0.9)
      ..lineTo(size.width * 0.2, size.height * 0.9)
      ..close();

    // Shadow offset
    final shadowPaint = Paint()
      ..color = kDark.withValues(alpha: 0.2)
      ..style = PaintingStyle.fill;
    canvas.save();
    canvas.translate(6, 6);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final paint = Paint()
      ..color = kDark
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MenuButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _MenuButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.mediumImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 48, vertical: 16),
        decoration: BoxDecoration(
          color: kDark,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: kDark.withValues(alpha: 0.3),
              offset: const Offset(3, 3),
              blurRadius: 0,
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: kBg,
            letterSpacing: 4,
          ),
        ),
      ),
    );
  }
}

// ─── Shape Definitions ───
class ShapeData {
  final List<Offset> points;
  final String name;
  const ShapeData(this.points, this.name);
}

List<Offset> _normalize(List<Offset> pts) {
  if (pts.isEmpty) return pts;
  double minX = pts.map((p) => p.dx).reduce(min);
  double minY = pts.map((p) => p.dy).reduce(min);
  double maxX = pts.map((p) => p.dx).reduce(max);
  double maxY = pts.map((p) => p.dy).reduce(max);
  double w = maxX - minX;
  double h = maxY - minY;
  double s = max(w, h);
  if (s == 0) return pts;
  double cx = (minX + maxX) / 2;
  double cy = (minY + maxY) / 2;
  return pts.map((p) => Offset((p.dx - cx) / s, (p.dy - cy) / s)).toList();
}

// Simple shapes (levels 1-5)
final _simpleShapes = [
  ShapeData(_normalize([
    const Offset(0, 0), const Offset(1, 0), const Offset(1, 1),
    const Offset(2, 1), const Offset(2, 2), const Offset(0, 2),
  ]), 'L'),
  ShapeData(_normalize([
    const Offset(0, 0), const Offset(3, 0), const Offset(3, 1),
    const Offset(2, 1), const Offset(2, 2), const Offset(1, 2),
    const Offset(1, 1), const Offset(0, 1),
  ]), 'T'),
  ShapeData(_normalize([
    const Offset(0, 0), const Offset(2, 0), const Offset(2, 1),
    const Offset(3, 1), const Offset(3, 2), const Offset(1, 2),
    const Offset(1, 1), const Offset(0, 1),
  ]), 'Z'),
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2, 1), const Offset(1.5, 1),
    const Offset(1.5, 2), const Offset(0.5, 2), const Offset(0.5, 1),
    const Offset(0, 1),
  ]), 'Arrow'),
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2, 0), const Offset(2, 1),
    const Offset(3, 1), const Offset(3, 2), const Offset(2, 2),
    const Offset(2, 3), const Offset(1, 3), const Offset(1, 2),
    const Offset(0, 2), const Offset(0, 1), const Offset(1, 1),
  ]), 'Plus'),
];

// Medium shapes (levels 6-15)
final _mediumShapes = [
  ShapeData(_normalize([
    const Offset(0, 0), const Offset(2, 0), const Offset(3, 1.5),
    const Offset(1.5, 3), const Offset(0, 2),
  ]), 'Pentagon'),
  ShapeData(_normalize([
    const Offset(0, 0.5), const Offset(0.5, 0), const Offset(1, 0.5),
    const Offset(1, 1), const Offset(2, 1), const Offset(2, 0.5),
    const Offset(2.5, 0.5), const Offset(2.5, 1.5), const Offset(2, 1.5),
    const Offset(2, 2), const Offset(0.5, 2), const Offset(0, 1.5),
  ]), 'Key'),
  ShapeData(_normalize([
    const Offset(1.5, 0), const Offset(3, 2), const Offset(2, 1.5),
    const Offset(2, 3), const Offset(1, 3), const Offset(1, 1.5),
    const Offset(0, 2),
  ]), 'ArrowHead'),
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2, 0), const Offset(1.2, 1.5),
    const Offset(2.5, 1.5), const Offset(0.8, 3.5),
    const Offset(1.3, 2), const Offset(0, 2),
  ]), 'Lightning'),
  ShapeData(_normalize([
    const Offset(0, 0), const Offset(1, 0), const Offset(2, 1.5),
    const Offset(1, 3), const Offset(0, 3), const Offset(1, 1.5),
  ]), 'Chevron'),
  ShapeData(_normalize([
    const Offset(0.5, 0), const Offset(1.5, 0), const Offset(1.5, 2),
    const Offset(2.5, 2), const Offset(2.5, 3), const Offset(0, 3),
    const Offset(0, 2), const Offset(0.5, 2),
  ]), 'Hook'),
  ShapeData(_normalize([
    const Offset(1.5, 0), const Offset(2, 1), const Offset(3, 1),
    const Offset(2.2, 1.8), const Offset(2.5, 3),
    const Offset(1.5, 2.3), const Offset(0.5, 3),
    const Offset(0.8, 1.8), const Offset(0, 1), const Offset(1, 1),
  ]), 'Star'),
];

// Hard shapes (level 16+)
final _hardShapes = [
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2.5, 0.3), const Offset(3, 1.5),
    const Offset(2.8, 2.5), const Offset(2, 3.2), const Offset(0.8, 3),
    const Offset(0, 2), const Offset(0.3, 0.8),
  ]), 'Irregular1'),
  ShapeData(_normalize([
    const Offset(0.5, 0), const Offset(2, 0), const Offset(3, 0.5),
    const Offset(3, 2), const Offset(2.5, 3), const Offset(1, 3.5),
    const Offset(0, 2.5), const Offset(0, 1),
  ]), 'Irregular2'),
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2, 0.2), const Offset(3, 1),
    const Offset(3.2, 2), const Offset(2.5, 3), const Offset(1.5, 3.5),
    const Offset(0.5, 3), const Offset(0, 2), const Offset(0.2, 1),
  ]), 'Irregular3'),
  ShapeData(_normalize([
    const Offset(1.5, 0), const Offset(2.8, 0.5), const Offset(3.5, 1.5),
    const Offset(3, 2.8), const Offset(2, 3.5), const Offset(0.8, 3.2),
    const Offset(0, 2), const Offset(0.2, 0.8), const Offset(0.8, 0.2),
  ]), 'Irregular4'),
  ShapeData(_normalize([
    const Offset(0.8, 0), const Offset(2, 0), const Offset(3, 0.8),
    const Offset(3.5, 2), const Offset(2.8, 3.2), const Offset(1.5, 3.5),
    const Offset(0.3, 3), const Offset(0, 1.5), const Offset(0.3, 0.5),
  ]), 'Irregular5'),
  ShapeData(_normalize([
    const Offset(1, 0), const Offset(2.5, 0), const Offset(3.2, 0.8),
    const Offset(3, 2), const Offset(3.5, 3), const Offset(2, 3.5),
    const Offset(0.5, 3), const Offset(0, 1.8), const Offset(0.5, 0.5),
  ]), 'Irregular6'),
];

// ─── Transform operations ───
enum TransformOp { rotateCW, rotateCCW, flipH, flipV }

List<Offset> _applyTransform(List<Offset> pts, TransformOp op) {
  switch (op) {
    case TransformOp.rotateCW:
      return pts.map((p) => Offset(p.dy, -p.dx)).toList();
    case TransformOp.rotateCCW:
      return pts.map((p) => Offset(-p.dy, p.dx)).toList();
    case TransformOp.flipH:
      return pts.map((p) => Offset(-p.dx, p.dy)).toList();
    case TransformOp.flipV:
      return pts.map((p) => Offset(p.dx, -p.dy)).toList();
  }
}

List<Offset> _applyTransforms(List<Offset> pts, List<TransformOp> ops) {
  var result = pts;
  for (final op in ops) {
    result = _applyTransform(result, op);
  }
  return _normalize(result);
}

bool _shapesMatch(List<Offset> a, List<Offset> b) {
  if (a.length != b.length) return false;
  const tolerance = 0.02;
  final na = _normalize(a);
  final nb = _normalize(b);
  for (int i = 0; i < na.length; i++) {
    if ((na[i].dx - nb[i].dx).abs() > tolerance ||
        (na[i].dy - nb[i].dy).abs() > tolerance) {
      return false;
    }
  }
  return true;
}

bool _isOneAway(List<Offset> current, List<Offset> shadow) {
  for (final op in TransformOp.values) {
    final transformed = _applyTransform(current, op);
    if (_shapesMatch(_normalize(transformed), shadow)) return true;
  }
  return false;
}

// ─── Level Generator ───
class LevelData {
  final List<Offset> shapePoints;
  final List<Offset> shadowPoints;
  final List<TransformOp> solution;
  LevelData(this.shapePoints, this.shadowPoints, this.solution);
}

LevelData generateLevel(int level, Random rng) {
  ShapeData shape;
  if (level <= 5) {
    shape = _simpleShapes[rng.nextInt(_simpleShapes.length)];
  } else if (level <= 15) {
    shape = _mediumShapes[rng.nextInt(_mediumShapes.length)];
  } else {
    shape = _hardShapes[rng.nextInt(_hardShapes.length)];
  }

  int numTransforms;
  if (level <= 3) {
    numTransforms = 1;
  } else if (level <= 7) {
    numTransforms = rng.nextInt(2) + 1;
  } else if (level <= 12) {
    numTransforms = rng.nextInt(2) + 2;
  } else if (level <= 20) {
    numTransforms = rng.nextInt(2) + 3;
  } else {
    numTransforms = rng.nextInt(3) + 3;
  }

  final ops = <TransformOp>[];
  for (int i = 0; i < numTransforms; i++) {
    ops.add(TransformOp.values[rng.nextInt(TransformOp.values.length)]);
  }

  final shapePoints = _normalize(shape.points);
  final shadowPoints = _applyTransforms(shapePoints, ops);

  // If they already match, add one more transform
  if (_shapesMatch(shapePoints, shadowPoints)) {
    ops.add(TransformOp.rotateCW);
    return LevelData(
      shapePoints,
      _applyTransforms(shapePoints, ops),
      ops,
    );
  }

  return LevelData(shapePoints, shadowPoints, ops);
}

// ─── Game Screen ───
class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  final Random _rng = Random();
  int _level = 1;
  int _score = 0;
  int _lives = 3;
  late LevelData _levelData;
  late List<Offset> _currentShape;
  late List<Offset> _shadowShape;

  Timer? _gameTimer;
  double _timeLeft = 10.0;
  double _maxTime = 10.0;

  late AnimationController _rotateCtrl;
  late AnimationController _flipCtrl;
  late AnimationController _matchCtrl;
  late AnimationController _failCtrl;
  late AnimationController _levelTransCtrl;
  late Animation<double> _matchScale;

  bool _isAnimating = false;
  bool _matched = false;
  bool _timedOut = false;
  bool _gameOver = false;
  bool _showLevelTransition = false;

  TransformOp? _lastOp;
  late List<Offset> _prevShape;

  final List<_Particle> _particles = [];
  late AnimationController _particleCtrl;
  late AnimationController _hintPulseCtrl;

  @override
  void initState() {
    super.initState();

    _rotateCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _flipCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _matchCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _matchScale = Tween(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _matchCtrl, curve: Curves.elasticOut),
    );
    _failCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _levelTransCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    );
    _particleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _hintPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);

    _startLevel();
  }

  @override
  void dispose() {
    _gameTimer?.cancel();
    _rotateCtrl.dispose();
    _flipCtrl.dispose();
    _matchCtrl.dispose();
    _failCtrl.dispose();
    _levelTransCtrl.dispose();
    _particleCtrl.dispose();
    _hintPulseCtrl.dispose();
    super.dispose();
  }

  double get _timerDuration {
    double t = 10.0 - ((_level - 1) ~/ 5) * 0.5;
    return t.clamp(3.0, 10.0);
  }

  void _startLevel() {
    _gameTimer?.cancel();
    _levelData = generateLevel(_level, _rng);
    _currentShape = List.from(_levelData.shapePoints);
    _shadowShape = _levelData.shadowPoints;
    _prevShape = List.from(_currentShape);
    _maxTime = _timerDuration;
    _timeLeft = _maxTime;
    _matched = false;
    _timedOut = false;
    _isAnimating = false;
    _lastOp = null;
    _particles.clear();

    _showLevelTransition = true;
    _levelTransCtrl.forward(from: 0).then((_) {
      if (!mounted) return;
      setState(() => _showLevelTransition = false);
      _startTimer();
    });

    setState(() {});
  }

  void _startTimer() {
    _gameTimer?.cancel();
    _gameTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted || _matched || _timedOut || _gameOver) {
        timer.cancel();
        return;
      }
      setState(() {
        _timeLeft -= 0.05;
        if (_timeLeft <= 0) {
          _timeLeft = 0;
          _onTimeout();
        }
      });
    });
  }

  void _onTimeout() {
    _timedOut = true;
    _gameTimer?.cancel();
    HapticFeedback.heavyImpact();
    _failCtrl.forward(from: 0);
    setState(() {
      _lives--;
    });
    if (_lives <= 0) {
      _onGameOver();
    } else {
      Future.delayed(const Duration(milliseconds: 1200), () {
        if (!mounted || _gameOver) return;
        _level++;
        _startLevel();
      });
    }
  }

  void _onMatch() {
    _matched = true;
    _gameTimer?.cancel();
    HapticFeedback.mediumImpact();

    int timeBonus = (_timeLeft * 20).round();
    _score += 100 + timeBonus;

    _particles.clear();
    for (int i = 0; i < 20; i++) {
      _particles.add(_Particle(
        angle: _rng.nextDouble() * 2 * pi,
        speed: 1.0 + _rng.nextDouble() * 2.0,
        size: 3.0 + _rng.nextDouble() * 5.0,
      ));
    }

    _matchCtrl.forward(from: 0);
    _particleCtrl.forward(from: 0);

    setState(() {});

    Future.delayed(const Duration(milliseconds: 1000), () {
      if (!mounted || _gameOver) return;
      _level++;
      _startLevel();
    });
  }

  void _onGameOver() async {
    _gameOver = true;
    _gameTimer?.cancel();

    final prefs = await SharedPreferences.getInstance();
    final prevScore = prefs.getInt('highScore') ?? 0;
    final prevLevel = prefs.getInt('highLevel') ?? 0;
    if (_score > prevScore) {
      await prefs.setInt('highScore', _score);
    }
    if (_level > prevLevel) {
      await prefs.setInt('highLevel', _level);
    }

    if (!mounted) return;
    setState(() {});
  }

  void _applyOp(TransformOp op) {
    if (_isAnimating || _matched || _timedOut || _gameOver || _showLevelTransition) {
      return;
    }

    _isAnimating = true;
    _prevShape = List.from(_currentShape);
    _lastOp = op;

    final ctrl = (op == TransformOp.flipH || op == TransformOp.flipV)
        ? _flipCtrl
        : _rotateCtrl;

    ctrl.forward(from: 0).then((_) {
      if (!mounted) return;
      _currentShape = _normalize(_applyTransform(_currentShape, op));
      _isAnimating = false;
      setState(() {});

      if (_shapesMatch(_currentShape, _shadowShape)) {
        _onMatch();
      }
    });

    HapticFeedback.lightImpact();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: SafeArea(
        child: _gameOver ? _buildGameOver() : _buildGame(),
      ),
    );
  }

  Widget _buildGame() {
    final isNearMatch = !_matched && !_timedOut && !_isAnimating &&
        _isOneAway(_currentShape, _shadowShape);

    return Column(
      children: [
        _buildTopBar(),
        Expanded(
          child: Stack(
            children: [
              if (_showLevelTransition)
                AnimatedBuilder(
                  animation: _levelTransCtrl,
                  builder: (context, _) {
                    return Center(
                      child: Opacity(
                        opacity: _levelTransCtrl.value < 0.5
                            ? _levelTransCtrl.value * 2
                            : 2 - _levelTransCtrl.value * 2,
                        child: Transform.scale(
                          scale: 0.8 + _levelTransCtrl.value * 0.4,
                          child: Text(
                            'LEVEL $_level',
                            style: const TextStyle(
                              fontSize: 48,
                              fontWeight: FontWeight.w900,
                              color: kDark,
                              letterSpacing: 6,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              if (!_showLevelTransition)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildShapeDisplay(
                          isPlayer: true,
                          isNearMatch: false,
                        ),
                      ),
                      Container(
                        width: 2,
                        height: 200,
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: kDark.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                      Expanded(
                        child: _buildShapeDisplay(
                          isPlayer: false,
                          isNearMatch: isNearMatch,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!_showLevelTransition) _buildControls(),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildTopBar() {
    final timerFraction =
        _maxTime > 0 ? (_timeLeft / _maxTime).clamp(0.0, 1.0) : 0.0;
    final isLow = _timeLeft <= 3.0 && !_matched && !_timedOut;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: const Icon(Icons.arrow_back, color: kDark, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'LVL $_level',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: kDark,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
              Text(
                '$_score',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: kDark,
                  letterSpacing: 1,
                ),
              ),
              Row(
                children: List.generate(3, (i) {
                  return Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Icon(
                      i < _lives ? Icons.favorite : Icons.favorite_border,
                      color: i < _lives ? kRed : kDark.withValues(alpha: 0.3),
                      size: 24,
                    ),
                  );
                }),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: kDark.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: timerFraction,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 100),
                decoration: BoxDecoration(
                  color: isLow
                      ? (_timeLeft % 0.5 < 0.25
                          ? kRed
                          : kRed.withValues(alpha: 0.6))
                      : kDark,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShapeDisplay(
      {required bool isPlayer, required bool isNearMatch}) {
    return Center(
      child: SizedBox(
        width: 160,
        height: 160,
        child: AnimatedBuilder(
          animation: Listenable.merge([
            _rotateCtrl,
            _flipCtrl,
            _matchCtrl,
            _failCtrl,
            _particleCtrl,
            _hintPulseCtrl,
          ]),
          builder: (context, _) {
            if (isPlayer) {
              return _buildPlayerShape();
            } else {
              return _buildShadowShape(isNearMatch);
            }
          },
        ),
      ),
    );
  }

  Widget _buildPlayerShape() {
    double rotation = 0;
    double scaleX = 1;
    double scaleY = 1;
    List<Offset> displayPoints = _currentShape;

    if (_isAnimating && _lastOp != null) {
      if (_lastOp == TransformOp.rotateCW) {
        rotation = _rotateCtrl.value * pi / 2;
        displayPoints = _prevShape;
      } else if (_lastOp == TransformOp.rotateCCW) {
        rotation = -_rotateCtrl.value * pi / 2;
        displayPoints = _prevShape;
      } else if (_lastOp == TransformOp.flipH) {
        final v = _flipCtrl.value;
        if (v <= 0.5) {
          scaleX = 1 - 2 * v;
          displayPoints = _prevShape;
        } else {
          scaleX = -1 + 2 * v;
          displayPoints = _currentShape;
        }
      } else if (_lastOp == TransformOp.flipV) {
        final v = _flipCtrl.value;
        if (v <= 0.5) {
          scaleY = 1 - 2 * v;
          displayPoints = _prevShape;
        } else {
          scaleY = -1 + 2 * v;
          displayPoints = _currentShape;
        }
      }
    }

    // Ensure non-zero scales for transform
    if (scaleX.abs() < 0.01) scaleX = 0.01;
    if (scaleY.abs() < 0.01) scaleY = 0.01;

    double scale = _matched ? _matchScale.value : 1.0;
    Color shapeColor = _matched
        ? Color.lerp(Colors.white, kGreen, _matchCtrl.value)!
        : _timedOut
            ? Color.lerp(Colors.white, kRed, _failCtrl.value)!
            : Colors.white;
    Color borderColor = _matched
        ? kGreen
        : _timedOut
            ? kRed
            : kBorder;

    double shakeX = 0;
    if (_timedOut) {
      shakeX = sin(_failCtrl.value * pi * 4) * 8 * (1 - _failCtrl.value);
    }

    return Transform.translate(
      offset: Offset(shakeX, 0),
      child: Transform.scale(
        scale: scale,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateZ(rotation)
            ..scale(scaleX, scaleY),
          child: Stack(
            children: [
              CustomPaint(
                size: const Size(160, 160),
                painter: ShapePainter(
                  points: displayPoints,
                  fillColor: shapeColor,
                  borderColor: borderColor,
                  borderWidth: 2.5,
                ),
              ),
              if (_matched)
                CustomPaint(
                  size: const Size(160, 160),
                  painter: _ParticlePainter(
                    particles: _particles,
                    progress: _particleCtrl.value,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShadowShape(bool isNearMatch) {
    double pulseScale = 1.0;
    if (isNearMatch) {
      pulseScale = 1.0 + _hintPulseCtrl.value * 0.05;
    }

    return Transform.scale(
      scale: pulseScale,
      child: CustomPaint(
        size: const Size(160, 160),
        painter: ShapePainter(
          points: _shadowShape,
          fillColor: kDark,
          borderColor: kDark,
          borderWidth: 0,
          isShadow: true,
        ),
      ),
    );
  }

  Widget _buildControls() {
    final enabled = !_isAnimating && !_matched && !_timedOut && !_gameOver;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _ControlButton(
            icon: Icons.rotate_left,
            label: 'CCW',
            onTap: () => _applyOp(TransformOp.rotateCCW),
            enabled: enabled,
          ),
          _ControlButton(
            icon: Icons.rotate_right,
            label: 'CW',
            onTap: () => _applyOp(TransformOp.rotateCW),
            enabled: enabled,
          ),
          _ControlButton(
            icon: Icons.flip,
            label: 'H-FLIP',
            onTap: () => _applyOp(TransformOp.flipH),
            enabled: enabled,
          ),
          _ControlButton(
            icon: Icons.swap_vert,
            label: 'V-FLIP',
            onTap: () => _applyOp(TransformOp.flipV),
            enabled: enabled,
          ),
        ],
      ),
    );
  }

  Widget _buildGameOver() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.sentiment_dissatisfied,
              size: 64, color: kDark.withValues(alpha: 0.4)),
          const SizedBox(height: 24),
          const Text(
            'GAME OVER',
            style: TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.w900,
              color: kDark,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Level $_level',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: kDark.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Score: $_score',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: kDark,
            ),
          ),
          const SizedBox(height: 40),
          _MenuButton(
            label: 'RETRY',
            onTap: () {
              setState(() {
                _level = 1;
                _score = 0;
                _lives = 3;
                _gameOver = false;
                _startLevel();
              });
            },
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: Text(
              'HOME',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: kDark.withValues(alpha: 0.5),
                letterSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Control Button ───
class _ControlButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled ? kDark : kDark.withValues(alpha: 0.25);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: enabled ? Colors.white : kBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color, width: 2),
              boxShadow: enabled
                  ? [
                      BoxShadow(
                        color: kDark.withValues(alpha: 0.15),
                        offset: const Offset(2, 2),
                        blurRadius: 0,
                      ),
                    ]
                  : [],
            ),
            child: Icon(icon, color: color, size: 28),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Shape Painter ───
class ShapePainter extends CustomPainter {
  final List<Offset> points;
  final Color fillColor;
  final Color borderColor;
  final double borderWidth;
  final bool isShadow;

  ShapePainter({
    required this.points,
    required this.fillColor,
    required this.borderColor,
    this.borderWidth = 2,
    this.isShadow = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    const margin = 20.0;
    final drawSize = min(size.width, size.height) - margin * 2;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final scaledPoints = points.map((p) {
      return Offset(cx + p.dx * drawSize, cy + p.dy * drawSize);
    }).toList();

    final path = Path()..moveTo(scaledPoints[0].dx, scaledPoints[0].dy);
    for (int i = 1; i < scaledPoints.length; i++) {
      path.lineTo(scaledPoints[i].dx, scaledPoints[i].dy);
    }
    path.close();

    // Paper-craft shadow underneath
    if (!isShadow) {
      final shadowPaint = Paint()
        ..color = kDark.withValues(alpha: 0.1)
        ..style = PaintingStyle.fill;
      canvas.save();
      canvas.translate(3, 3);
      canvas.drawPath(path, shadowPaint);
      canvas.restore();
    }

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    if (borderWidth > 0) {
      final borderPaint = Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = borderWidth
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, borderPaint);
    }
  }

  @override
  bool shouldRepaint(covariant ShapePainter old) {
    return old.points != points ||
        old.fillColor != fillColor ||
        old.borderColor != borderColor;
  }
}

// ─── Particle System ───
class _Particle {
  final double angle;
  final double speed;
  final double size;
  _Particle({required this.angle, required this.speed, required this.size});
}

class _ParticlePainter extends CustomPainter {
  final List<_Particle> particles;
  final double progress;

  _ParticlePainter({required this.particles, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    for (final p in particles) {
      final dist = p.speed * progress * 60;
      final x = cx + cos(p.angle) * dist;
      final y = cy + sin(p.angle) * dist;
      final opacity = (1 - progress).clamp(0.0, 1.0);

      final paint = Paint()
        ..color = kGreen.withValues(alpha: opacity)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(Offset(x, y), p.size * (1 - progress * 0.5), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter old) => true;
}
