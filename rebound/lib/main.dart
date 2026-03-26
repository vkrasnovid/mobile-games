import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─── CONSTANTS ───────────────────────────────────────────────────────────────

const Color kBackground = Color(0xFF0D0221);
const Color kWallColor = Color(0xFF00D4FF);
const Color kCoinColor = Color(0xFFFFD700);
const Color kBallColor = Color(0xFFFFFFFF);
const Color kBumperColor = Color(0xFFFF00FF);
const Color kTrailColor = Color(0xFF00D4FF);

const double kBallRadius = 8.0;
const double kCoinRadius = 10.0;
const double kBumperRadius = 18.0;
const double kFriction = 0.985;
const double kMinVelocity = 15.0;
const double kMaxLaunchSpeed = 800.0;
const double kLaunchMultiplier = 3.0;
const double kBumperBoost = 1.4;
const double kWallThickness = 3.0;
const int kTrailLength = 20;
const int kTotalLevels = 50;
const double kArenaMargin = 20.0;

// ─── DATA CLASSES ────────────────────────────────────────────────────────────

class Wall {
  final Offset a;
  final Offset b;
  const Wall(this.a, this.b);
}

class Coin {
  final Offset position;
  bool collected;
  double collectAnim;
  Coin(this.position, {this.collected = false, this.collectAnim = 0.0});
}

class Bumper {
  final Offset position;
  double flashAnim;
  Bumper(this.position, {this.flashAnim = 0.0});
}

class Particle {
  Offset position;
  Offset velocity;
  double life;
  Color color;
  Particle(this.position, this.velocity, this.life, this.color);
}

class TrailPoint {
  final Offset position;
  double alpha;
  TrailPoint(this.position, this.alpha);
}

class LevelData {
  final List<Wall> walls;
  final List<Coin> coins;
  final List<Bumper> bumpers;
  final Offset ballStart;
  LevelData(this.walls, this.coins, this.bumpers, this.ballStart);
}

// ─── LEVEL GENERATOR ─────────────────────────────────────────────────────────

class LevelGenerator {
  static LevelData generate(int level, double width, double height) {
    final rng = Random(level * 7919 + 42);
    final walls = <Wall>[];
    final coins = <Coin>[];
    final bumpers = <Bumper>[];

    final left = kArenaMargin;
    final top = kArenaMargin;
    final right = width - kArenaMargin;
    final bottom = height - kArenaMargin;

    // Arena boundary walls
    walls.add(Wall(Offset(left, top), Offset(right, top)));
    walls.add(Wall(Offset(right, top), Offset(right, bottom)));
    walls.add(Wall(Offset(right, bottom), Offset(left, bottom)));
    walls.add(Wall(Offset(left, bottom), Offset(left, top)));

    // Internal walls: more as level progresses
    final numInternalWalls = 2 + (level * 0.4).floor().clamp(0, 10);
    for (int i = 0; i < numInternalWalls; i++) {
      final wallLen = 40.0 + rng.nextDouble() * (60.0 + level * 2.0);
      final angle = rng.nextDouble() * pi;
      final cx = left + 60 + rng.nextDouble() * (right - left - 120);
      final cy = top + 80 + rng.nextDouble() * (bottom - top - 160);
      final dx = cos(angle) * wallLen / 2;
      final dy = sin(angle) * wallLen / 2;
      walls.add(Wall(Offset(cx - dx, cy - dy), Offset(cx + dx, cy + dy)));
    }

    // Coins: 5-12 based on level
    final numCoins = (5 + (level * 0.15).floor()).clamp(5, 12);
    for (int i = 0; i < numCoins; i++) {
      for (int attempt = 0; attempt < 20; attempt++) {
        final x = left + 40 + rng.nextDouble() * (right - left - 80);
        final y = top + 80 + rng.nextDouble() * (bottom - top - 160);
        final pos = Offset(x, y);
        bool tooClose = false;
        for (final c in coins) {
          if ((c.position - pos).distance < 35) {
            tooClose = true;
            break;
          }
        }
        if (!tooClose) {
          coins.add(Coin(pos));
          break;
        }
      }
    }

    // Bumpers: 1-5
    final numBumpers = (1 + (level * 0.1).floor()).clamp(1, 5);
    for (int i = 0; i < numBumpers; i++) {
      for (int attempt = 0; attempt < 20; attempt++) {
        final x = left + 50 + rng.nextDouble() * (right - left - 100);
        final y = top + 80 + rng.nextDouble() * (bottom - top - 160);
        final pos = Offset(x, y);
        bool tooClose = false;
        for (final c in coins) {
          if ((c.position - pos).distance < 35) {
            tooClose = true;
            break;
          }
        }
        for (final b in bumpers) {
          if ((b.position - pos).distance < 45) {
            tooClose = true;
            break;
          }
        }
        if (!tooClose) {
          bumpers.add(Bumper(pos));
          break;
        }
      }
    }

    // Ball start position: bottom center area
    final ballStart = Offset(
      width / 2 + (rng.nextDouble() - 0.5) * 60,
      bottom - 40,
    );

    return LevelData(walls, coins, bumpers, ballStart);
  }
}

// ─── PHYSICS HELPERS ─────────────────────────────────────────────────────────

Offset? lineLineIntersection(Offset p1, Offset p2, Offset p3, Offset p4) {
  final d1 = p2 - p1;
  final d2 = p4 - p3;
  final cross = d1.dx * d2.dy - d1.dy * d2.dx;
  if (cross.abs() < 1e-10) return null;
  final d3 = p3 - p1;
  final t = (d3.dx * d2.dy - d3.dy * d2.dx) / cross;
  final u = (d3.dx * d1.dy - d3.dy * d1.dx) / cross;
  if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
    return p1 + d1 * t;
  }
  return null;
}

Offset reflectVelocity(Offset velocity, Offset wallA, Offset wallB) {
  final wallDir = (wallB - wallA);
  final wallNormal = Offset(-wallDir.dy, wallDir.dx);
  final normalLen = wallNormal.distance;
  if (normalLen < 1e-10) return velocity;
  final n = wallNormal / normalLen;
  final dot = velocity.dx * n.dx + velocity.dy * n.dy;
  return velocity - n * (2 * dot);
}

List<Offset> predictTrajectory(
    Offset pos, Offset vel, List<Wall> walls, int bounces) {
  final points = <Offset>[pos];
  var p = pos;
  var v = vel;
  for (int b = 0; b < bounces; b++) {
    double minT = double.infinity;
    Wall? hitWall;
    for (final wall in walls) {
      final d = v;
      final denom = d.dx * (wall.b.dy - wall.a.dy) -
          d.dy * (wall.b.dx - wall.a.dx);
      if (denom.abs() < 1e-10) continue;
      final dp = wall.a - p;
      final t =
          (dp.dx * (wall.b.dy - wall.a.dy) - dp.dy * (wall.b.dx - wall.a.dx)) /
              denom;
      final u = (dp.dx * d.dy - dp.dy * d.dx) / denom;
      if (t > 0.001 && t < minT && u >= 0 && u <= 1) {
        minT = t;
        hitWall = wall;
      }
    }
    if (hitWall != null && minT < 10) {
      p = p + v * minT;
      points.add(p);
      v = reflectVelocity(v, hitWall.a, hitWall.b);
    } else {
      points.add(p + v * 0.5);
      break;
    }
  }
  return points;
}

// ─── MAIN ────────────────────────────────────────────────────────────────────

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ReboundApp());
}

class ReboundApp extends StatelessWidget {
  const ReboundApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'REBOUND',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: kBackground,
      ),
      home: const TitleScreen(),
    );
  }
}

// ─── TITLE SCREEN ────────────────────────────────────────────────────────────

class TitleScreen extends StatefulWidget {
  const TitleScreen({super.key});

  @override
  State<TitleScreen> createState() => _TitleScreenState();
}

class _TitleScreenState extends State<TitleScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  int _totalStars = 0;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _loadStars();
  }

  Future<void> _loadStars() async {
    final prefs = await SharedPreferences.getInstance();
    int total = 0;
    for (int i = 0; i < kTotalLevels; i++) {
      total += prefs.getInt('stars_$i') ?? 0;
    }
    setState(() => _totalStars = total);
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.center,
            radius: 1.2,
            colors: [Color(0xFF1A0A3E), kBackground],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) {
                    final scale = 1.0 + _pulseController.value * 0.05;
                    return Transform.scale(
                      scale: scale,
                      child: ShaderMask(
                        shaderCallback: (bounds) => const LinearGradient(
                          colors: [kWallColor, kBumperColor, kWallColor],
                        ).createShader(bounds),
                        child: const Text(
                          'REBOUND',
                          style: TextStyle(
                            fontSize: 52,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 12,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Text(
                  'PHYSICS PUZZLE',
                  style: TextStyle(
                    fontSize: 14,
                    letterSpacing: 6,
                    color: kWallColor.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: 40),
                if (_totalStars > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.star, color: kCoinColor, size: 24),
                        const SizedBox(width: 6),
                        Text(
                          '$_totalStars / ${kTotalLevels * 3}',
                          style: const TextStyle(
                            color: kCoinColor,
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    Navigator.push(
                      context,
                      PageRouteBuilder(
                        pageBuilder: (_, __, ___) => const LevelSelectScreen(),
                        transitionsBuilder: (_, anim, __, child) =>
                            FadeTransition(opacity: anim, child: child),
                        transitionDuration: const Duration(milliseconds: 400),
                      ),
                    ).then((_) => _loadStars());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 48, vertical: 16),
                    decoration: BoxDecoration(
                      border: Border.all(color: kWallColor, width: 2),
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(
                          color: kWallColor.withValues(alpha: 0.3),
                          blurRadius: 20,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: const Text(
                      'PLAY',
                      style: TextStyle(
                        color: kWallColor,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 8,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── LEVEL SELECT SCREEN ─────────────────────────────────────────────────────

class LevelSelectScreen extends StatefulWidget {
  const LevelSelectScreen({super.key});

  @override
  State<LevelSelectScreen> createState() => _LevelSelectScreenState();
}

class _LevelSelectScreenState extends State<LevelSelectScreen> {
  final Map<int, int> _starMap = {};
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadProgress();
  }

  Future<void> _loadProgress() async {
    final prefs = await SharedPreferences.getInstance();
    for (int i = 0; i < kTotalLevels; i++) {
      _starMap[i] = prefs.getInt('stars_$i') ?? 0;
    }
    setState(() => _loaded = true);
  }

  bool _isUnlocked(int level) {
    if (level == 0) return true;
    return (_starMap[level - 1] ?? 0) > 0;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.5,
            colors: [Color(0xFF1A0A3E), kBackground],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back, color: kWallColor),
                      onPressed: () => Navigator.pop(context),
                    ),
                    const Expanded(
                      child: Text(
                        'SELECT LEVEL',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: kWallColor,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: _loaded
                    ? GridView.builder(
                        padding: const EdgeInsets.all(20),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 5,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                        ),
                        itemCount: kTotalLevels,
                        itemBuilder: (context, index) {
                          final stars = _starMap[index] ?? 0;
                          final unlocked = _isUnlocked(index);
                          return GestureDetector(
                            onTap: unlocked
                                ? () {
                                    HapticFeedback.lightImpact();
                                    Navigator.push(
                                      context,
                                      PageRouteBuilder(
                                        pageBuilder: (_, __, ___) =>
                                            GameScreen(level: index),
                                        transitionsBuilder:
                                            (_, anim, __, child) =>
                                                FadeTransition(
                                                    opacity: anim,
                                                    child: child),
                                        transitionDuration:
                                            const Duration(milliseconds: 300),
                                      ),
                                    ).then((_) => _loadProgress());
                                  }
                                : null,
                            child: Container(
                              decoration: BoxDecoration(
                                color: unlocked
                                    ? kBackground
                                    : kBackground.withValues(alpha: 0.5),
                                border: Border.all(
                                  color: unlocked
                                      ? (stars > 0
                                          ? kCoinColor.withValues(alpha: 0.6)
                                          : kWallColor.withValues(alpha: 0.4))
                                      : Colors.white12,
                                  width: 1.5,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: unlocked && stars > 0
                                    ? [
                                        BoxShadow(
                                          color: kCoinColor
                                              .withValues(alpha: 0.15),
                                          blurRadius: 8,
                                        )
                                      ]
                                    : null,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '${index + 1}',
                                    style: TextStyle(
                                      color: unlocked
                                          ? Colors.white
                                          : Colors.white24,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (stars > 0) ...[
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: List.generate(
                                        3,
                                        (i) => Icon(
                                          i < stars
                                              ? Icons.star
                                              : Icons.star_border,
                                          size: 10,
                                          color: i < stars
                                              ? kCoinColor
                                              : Colors.white24,
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (!unlocked)
                                    Icon(
                                      Icons.lock,
                                      size: 12,
                                      color: Colors.white24,
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      )
                    : const Center(
                        child:
                            CircularProgressIndicator(color: kWallColor)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── GAME SCREEN ─────────────────────────────────────────────────────────────

class GameScreen extends StatefulWidget {
  final int level;
  const GameScreen({super.key, required this.level});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  // Game state
  late LevelData _levelData;
  Offset _ballPos = Offset.zero;
  Offset _ballVel = Offset.zero;
  bool _ballMoving = false;
  bool _aiming = false;
  Offset? _aimStart;
  Offset? _aimCurrent;
  int _launches = 0;
  int _coinsCollected = 0;
  int _totalCoins = 0;
  bool _levelComplete = false;
  bool _initialized = false;
  Size _arenaSize = Size.zero;

  // Animations
  final List<TrailPoint> _trail = [];
  final List<Particle> _particles = [];
  final List<Particle> _confetti = [];
  double _screenShake = 0;
  double _ballStretch = 0;
  int _starsAwarded = 0;
  double _starAnimProgress = 0;

  // Bounce flash
  final List<_BounceFlash> _bounceFlashes = [];

  // Ticker
  Ticker? _ticker;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick)..start();
  }

  void _initLevel(Size size) {
    _arenaSize = size;
    _levelData = LevelGenerator.generate(widget.level, size.width, size.height);
    _ballPos = _levelData.ballStart;
    _ballVel = Offset.zero;
    _ballMoving = false;
    _aiming = false;
    _launches = 0;
    _coinsCollected = 0;
    _totalCoins = _levelData.coins.length;
    _levelComplete = false;
    _trail.clear();
    _particles.clear();
    _confetti.clear();
    _bounceFlashes.clear();
    _starsAwarded = 0;
    _starAnimProgress = 0;
    _initialized = true;
  }

  void _onTick(Duration elapsed) {
    if (!_initialized) return;
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : (elapsed - _lastTick).inMicroseconds / 1000000.0;
    _lastTick = elapsed;

    if (dt > 0.1) return; // skip large gaps

    setState(() {
      if (_levelComplete) {
        _starAnimProgress = (_starAnimProgress + dt * 2).clamp(0.0, 1.0);
        _updateParticles(dt);
        _updateConfetti(dt);
        return;
      }

      if (_ballMoving) {
        _updateBall(dt);
      }

      _updateParticles(dt);
      _updateConfetti(dt);

      // Update bounce flashes
      for (final flash in _bounceFlashes) {
        flash.life -= dt * 4;
      }
      _bounceFlashes.removeWhere((f) => f.life <= 0);

      // Update coin animations
      for (final coin in _levelData.coins) {
        if (coin.collectAnim > 0) {
          coin.collectAnim -= dt * 4;
        }
      }

      // Update bumper flashes
      for (final bumper in _levelData.bumpers) {
        if (bumper.flashAnim > 0) {
          bumper.flashAnim -= dt * 3;
        }
      }

      // Screen shake decay
      _screenShake *= 0.85;
      if (_screenShake < 0.5) _screenShake = 0;

      // Ball stretch decay
      _ballStretch *= 0.9;
    });
  }

  void _updateBall(double dt) {
    // Sub-step for better collision
    const subSteps = 4;
    final subDt = dt / subSteps;

    for (int step = 0; step < subSteps; step++) {
      _ballPos += _ballVel * subDt;

      // Wall collision
      for (final wall in _levelData.walls) {
        if (_checkWallCollision(wall)) {
          break;
        }
      }

      // Coin collision
      for (final coin in _levelData.coins) {
        if (!coin.collected) {
          if ((_ballPos - coin.position).distance <
              kBallRadius + kCoinRadius) {
            coin.collected = true;
            coin.collectAnim = 1.0;
            _coinsCollected++;
            HapticFeedback.lightImpact();
            _spawnCoinParticles(coin.position);

            if (_coinsCollected >= _totalCoins) {
              _onLevelComplete();
              return;
            }
          }
        }
      }

      // Bumper collision
      for (final bumper in _levelData.bumpers) {
        final dist = (_ballPos - bumper.position).distance;
        if (dist < kBallRadius + kBumperRadius) {
          final normal = (_ballPos - bumper.position) / dist;
          _ballPos =
              bumper.position + normal * (kBallRadius + kBumperRadius + 1);
          final dot =
              _ballVel.dx * normal.dx + _ballVel.dy * normal.dy;
          _ballVel = (_ballVel - normal * (2 * dot)) * kBumperBoost;
          bumper.flashAnim = 1.0;
          _screenShake = 3;
          _ballStretch = 0.3;
          HapticFeedback.mediumImpact();
          _spawnBounceFlash(_ballPos);
        }
      }
    }

    // Friction
    _ballVel *= pow(kFriction, dt * 60).toDouble();

    // Trail
    _trail.insert(0, TrailPoint(_ballPos, 1.0));
    if (_trail.length > kTrailLength) {
      _trail.removeRange(kTrailLength, _trail.length);
    }
    for (int i = 0; i < _trail.length; i++) {
      _trail[i].alpha = 1.0 - i / kTrailLength;
    }

    // Stop condition
    if (_ballVel.distance < kMinVelocity) {
      _ballVel = Offset.zero;
      _ballMoving = false;
      _trail.clear();
    }
  }

  bool _checkWallCollision(Wall wall) {
    // Point-to-line-segment distance
    final ap = _ballPos - wall.a;
    final ab = wall.b - wall.a;
    final abLen2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (abLen2 < 1e-10) return false;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / abLen2).clamp(0.0, 1.0);
    final closest = wall.a + ab * t;
    final dist = (_ballPos - closest).distance;

    if (dist < kBallRadius) {
      // Push ball out
      final normal = (_ballPos - closest);
      final normalLen = normal.distance;
      if (normalLen < 1e-10) return false;
      final n = normal / normalLen;
      _ballPos = closest + n * (kBallRadius + 0.5);

      // Reflect velocity
      final dot = _ballVel.dx * n.dx + _ballVel.dy * n.dy;
      if (dot < 0) {
        _ballVel = _ballVel - n * (2 * dot);
        _screenShake = 2;
        _ballStretch = 0.2;
        _spawnBounceFlash(closest);
      }
      return true;
    }
    return false;
  }

  void _spawnBounceFlash(Offset pos) {
    _bounceFlashes.add(_BounceFlash(pos, 1.0));
  }

  void _spawnCoinParticles(Offset pos) {
    final rng = Random();
    for (int i = 0; i < 12; i++) {
      final angle = rng.nextDouble() * 2 * pi;
      final speed = 80 + rng.nextDouble() * 120;
      _particles.add(Particle(
        pos,
        Offset(cos(angle) * speed, sin(angle) * speed),
        1.0,
        kCoinColor,
      ));
    }
  }

  void _spawnConfetti() {
    final rng = Random();
    final colors = [kWallColor, kCoinColor, kBumperColor, Colors.white];
    for (int i = 0; i < 60; i++) {
      final angle = rng.nextDouble() * 2 * pi;
      final speed = 100 + rng.nextDouble() * 300;
      _confetti.add(Particle(
        _ballPos,
        Offset(cos(angle) * speed, sin(angle) * speed - 100),
        1.0 + rng.nextDouble(),
        colors[rng.nextInt(colors.length)],
      ));
    }
  }

  void _updateParticles(double dt) {
    for (final p in _particles) {
      p.position += p.velocity * dt;
      p.velocity *= 0.95;
      p.life -= dt * 2;
    }
    _particles.removeWhere((p) => p.life <= 0);
  }

  void _updateConfetti(double dt) {
    for (final p in _confetti) {
      p.position += p.velocity * dt;
      p.velocity = Offset(p.velocity.dx * 0.98, p.velocity.dy + 200 * dt);
      p.life -= dt * 0.7;
    }
    _confetti.removeWhere((p) => p.life <= 0);
  }

  void _onLevelComplete() {
    _ballMoving = false;
    _levelComplete = true;

    if (_launches <= 1) {
      _starsAwarded = 3;
    } else if (_launches <= 2) {
      _starsAwarded = 2;
    } else {
      _starsAwarded = 1;
    }

    HapticFeedback.heavyImpact();
    _spawnConfetti();
    _saveProgress();
  }

  Future<void> _saveProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getInt('stars_${widget.level}') ?? 0;
    if (_starsAwarded > existing) {
      await prefs.setInt('stars_${widget.level}', _starsAwarded);
    }
  }

  void _onPanStart(DragStartDetails details) {
    if (_ballMoving || _levelComplete) return;
    final touchPos = details.localPosition;
    if ((touchPos - _ballPos).distance < 80) {
      _aiming = true;
      _aimStart = _ballPos;
      _aimCurrent = touchPos;
    }
  }

  void _onPanUpdate(DragUpdateDetails details) {
    if (!_aiming) return;
    setState(() {
      _aimCurrent = details.localPosition;
    });
  }

  void _onPanEnd(DragEndDetails details) {
    if (!_aiming || _aimCurrent == null) return;
    final drag = _ballPos - _aimCurrent!;
    final speed =
        (drag.distance * kLaunchMultiplier).clamp(0.0, kMaxLaunchSpeed);
    if (speed > 20) {
      final dir = drag / drag.distance;
      _ballVel = dir * speed;
      _ballMoving = true;
      _launches++;
      _ballStretch = 0.3;
      HapticFeedback.mediumImpact();
    }
    _aiming = false;
    _aimStart = null;
    _aimCurrent = null;
  }

  @override
  void dispose() {
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (!_initialized) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              setState(() {
                _initLevel(
                    Size(constraints.maxWidth, constraints.maxHeight));
              });
            });
            return const SizedBox.expand(
              child: ColoredBox(color: kBackground),
            );
          }

          return GestureDetector(
            onPanStart: _onPanStart,
            onPanUpdate: _onPanUpdate,
            onPanEnd: _onPanEnd,
            child: Stack(
              children: [
                CustomPaint(
                  size: Size(constraints.maxWidth, constraints.maxHeight),
                  painter: GamePainter(
                    levelData: _levelData,
                    ballPos: _ballPos,
                    ballVel: _ballVel,
                    ballMoving: _ballMoving,
                    aiming: _aiming,
                    aimStart: _aimStart,
                    aimCurrent: _aimCurrent,
                    trail: _trail,
                    particles: _particles,
                    confetti: _confetti,
                    bounceFlashes: _bounceFlashes,
                    screenShake: _screenShake,
                    ballStretch: _ballStretch,
                    levelComplete: _levelComplete,
                    starsAwarded: _starsAwarded,
                    starAnimProgress: _starAnimProgress,
                  ),
                ),
                // HUD
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: kWallColor.withValues(alpha: 0.5)),
                            ),
                            child: const Icon(Icons.arrow_back,
                                color: kWallColor, size: 20),
                          ),
                        ),
                        Text(
                          'LEVEL ${widget.level + 1}',
                          style: TextStyle(
                            color: kWallColor.withValues(alpha: 0.8),
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 3,
                          ),
                        ),
                        Row(
                          children: [
                            const Icon(Icons.circle,
                                color: kCoinColor, size: 12),
                            const SizedBox(width: 4),
                            Text(
                              '$_coinsCollected/$_totalCoins',
                              style: const TextStyle(
                                color: kCoinColor,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Icon(Icons.rocket_launch,
                                color: kWallColor.withValues(alpha: 0.7),
                                size: 14),
                            const SizedBox(width: 4),
                            Text(
                              '$_launches',
                              style: TextStyle(
                                color: kWallColor.withValues(alpha: 0.8),
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                // Level complete overlay
                if (_levelComplete && _starAnimProgress > 0.5)
                  _buildCompleteOverlay(),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCompleteOverlay() {
    final opacity =
        ((_starAnimProgress - 0.5) * 2).clamp(0.0, 1.0);
    return AnimatedOpacity(
      opacity: opacity,
      duration: const Duration(milliseconds: 200),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(32),
          margin: const EdgeInsets.symmetric(horizontal: 40),
          decoration: BoxDecoration(
            color: kBackground.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: kWallColor, width: 2),
            boxShadow: [
              BoxShadow(
                color: kWallColor.withValues(alpha: 0.3),
                blurRadius: 30,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'LEVEL COMPLETE!',
                style: TextStyle(
                  color: kCoinColor,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 4,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  3,
                  (i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      i < _starsAwarded ? Icons.star : Icons.star_border,
                      size: 40,
                      color:
                          i < _starsAwarded ? kCoinColor : Colors.white24,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$_launches ${_launches == 1 ? "launch" : "launches"}',
                style: TextStyle(
                  color: kWallColor.withValues(alpha: 0.7),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _buildButton('RETRY', Icons.refresh, () {
                    setState(() {
                      _initLevel(_arenaSize);
                    });
                  }),
                  const SizedBox(width: 16),
                  if (widget.level < kTotalLevels - 1)
                    _buildButton('NEXT', Icons.arrow_forward, () {
                      Navigator.pushReplacement(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (_, __, ___) =>
                              GameScreen(level: widget.level + 1),
                          transitionsBuilder: (_, anim, __, child) =>
                              FadeTransition(
                                  opacity: anim, child: child),
                          transitionDuration:
                              const Duration(milliseconds: 300),
                        ),
                      );
                    }),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildButton(String text, IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          border: Border.all(color: kWallColor),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Icon(icon, color: kWallColor, size: 18),
            const SizedBox(width: 6),
            Text(
              text,
              style: const TextStyle(
                color: kWallColor,
                fontWeight: FontWeight.bold,
                letterSpacing: 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BounceFlash {
  final Offset position;
  double life;
  _BounceFlash(this.position, this.life);
}

// ─── GAME PAINTER ────────────────────────────────────────────────────────────

class GamePainter extends CustomPainter {
  final LevelData levelData;
  final Offset ballPos;
  final Offset ballVel;
  final bool ballMoving;
  final bool aiming;
  final Offset? aimStart;
  final Offset? aimCurrent;
  final List<TrailPoint> trail;
  final List<Particle> particles;
  final List<Particle> confetti;
  final List<_BounceFlash> bounceFlashes;
  final double screenShake;
  final double ballStretch;
  final bool levelComplete;
  final int starsAwarded;
  final double starAnimProgress;

  GamePainter({
    required this.levelData,
    required this.ballPos,
    required this.ballVel,
    required this.ballMoving,
    required this.aiming,
    required this.aimStart,
    required this.aimCurrent,
    required this.trail,
    required this.particles,
    required this.confetti,
    required this.bounceFlashes,
    required this.screenShake,
    required this.ballStretch,
    required this.levelComplete,
    required this.starsAwarded,
    required this.starAnimProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Screen shake
    if (screenShake > 0) {
      final rng = Random();
      canvas.translate(
        (rng.nextDouble() - 0.5) * screenShake * 2,
        (rng.nextDouble() - 0.5) * screenShake * 2,
      );
    }

    // Background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = kBackground,
    );

    // Grid lines (subtle)
    final gridPaint = Paint()
      ..color = kWallColor.withValues(alpha: 0.04)
      ..strokeWidth = 0.5;
    for (double x = 0; x < size.width; x += 30) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += 30) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Walls
    final wallPaint = Paint()
      ..color = kWallColor
      ..strokeWidth = kWallThickness
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final wallGlowPaint = Paint()
      ..color = kWallColor.withValues(alpha: 0.2)
      ..strokeWidth = kWallThickness + 6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);

    for (final wall in levelData.walls) {
      canvas.drawLine(wall.a, wall.b, wallGlowPaint);
      canvas.drawLine(wall.a, wall.b, wallPaint);
    }

    // Bumpers
    for (final bumper in levelData.bumpers) {
      final flash = bumper.flashAnim.clamp(0.0, 1.0);
      final brightness = 0.6 + flash * 0.4;
      final bumperColor =
          Color.lerp(kBumperColor, Colors.white, flash * 0.5)!;

      // Ripple effect
      if (flash > 0) {
        final rippleRadius = kBumperRadius + (1 - flash) * 30;
        canvas.drawCircle(
          bumper.position,
          rippleRadius,
          Paint()
            ..color = kBumperColor.withValues(alpha: flash * 0.3)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }

      // Glow
      canvas.drawCircle(
        bumper.position,
        kBumperRadius + 8,
        Paint()
          ..color = bumperColor.withValues(alpha: 0.15 + flash * 0.2)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );

      // Body
      canvas.drawCircle(
        bumper.position,
        kBumperRadius,
        Paint()
          ..color = bumperColor.withValues(alpha: brightness)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );

      // Inner ring
      canvas.drawCircle(
        bumper.position,
        kBumperRadius * 0.5,
        Paint()
          ..color = bumperColor.withValues(alpha: brightness * 0.6)
          ..style = PaintingStyle.fill,
      );
    }

    // Coins
    for (final coin in _visibleCoins()) {
      final anim = coin.collectAnim.clamp(0.0, 1.0);
      if (coin.collected && anim <= 0) continue;

      final scale = coin.collected ? 1.0 + anim * 0.5 : 1.0;
      final alpha = coin.collected ? anim : 1.0;

      // Glow
      canvas.drawCircle(
        coin.position,
        kCoinRadius * scale + 10,
        Paint()
          ..color = kCoinColor.withValues(alpha: 0.15 * alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );

      // Coin body
      canvas.drawCircle(
        coin.position,
        kCoinRadius * scale,
        Paint()..color = kCoinColor.withValues(alpha: alpha * 0.9),
      );

      // Coin shine
      canvas.drawCircle(
        coin.position + const Offset(-3, -3),
        kCoinRadius * 0.4 * scale,
        Paint()..color = Colors.white.withValues(alpha: 0.4 * alpha),
      );
    }

    // Trail
    if (trail.length >= 2) {
      for (int i = 0; i < trail.length - 1; i++) {
        final alpha = trail[i].alpha * 0.8;
        final width = (1 - i / trail.length) * 4 + 1;
        canvas.drawLine(
          trail[i].position,
          trail[i + 1].position,
          Paint()
            ..color = kTrailColor.withValues(alpha: alpha)
            ..strokeWidth = width
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // Aim line
    if (aiming && aimCurrent != null) {
      final drag = ballPos - aimCurrent!;
      final speed =
          (drag.distance * kLaunchMultiplier).clamp(0.0, kMaxLaunchSpeed);
      if (speed > 20) {
        final dir = drag / drag.distance;
        final launchVel = dir * speed;

        // Predicted trajectory
        final prediction =
            predictTrajectory(ballPos, launchVel, levelData.walls, 3);
        for (int i = 0; i < prediction.length - 1; i++) {
          final segStart = prediction[i];
          final segEnd = prediction[i + 1];
          final totalDist = (segEnd - segStart).distance;
          const dashLen = 8.0;
          const gapLen = 6.0;
          double d = 0;
          while (d < totalDist) {
            final t1 = d / totalDist;
            final t2 = ((d + dashLen) / totalDist).clamp(0.0, 1.0);
            final alpha = (1.0 - (i * 0.3 + t1 * 0.3)).clamp(0.2, 0.8);
            canvas.drawLine(
              Offset.lerp(segStart, segEnd, t1)!,
              Offset.lerp(segStart, segEnd, t2)!,
              Paint()
                ..color = Colors.white.withValues(alpha: alpha)
                ..strokeWidth = 2
                ..strokeCap = StrokeCap.round,
            );
            d += dashLen + gapLen;
          }
        }

        // Power indicator
        final powerFrac = speed / kMaxLaunchSpeed;
        final powerColor =
            Color.lerp(kWallColor, const Color(0xFFFF4444), powerFrac)!;
        canvas.drawLine(
          ballPos,
          ballPos + dir * 25,
          Paint()
            ..color = powerColor.withValues(alpha: 0.6)
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // Ball
    if (!levelComplete || starAnimProgress < 0.5) {
      canvas.save();
      canvas.translate(ballPos.dx, ballPos.dy);

      // Squash & stretch
      if (ballStretch > 0.01 && ballVel.distance > 1) {
        final angle = atan2(ballVel.dy, ballVel.dx);
        canvas.rotate(angle);
        canvas.scale(1.0 + ballStretch, 1.0 - ballStretch * 0.5);
        canvas.rotate(-angle);
      }

      // Ball glow
      canvas.drawCircle(
        Offset.zero,
        kBallRadius + 8,
        Paint()
          ..color = kTrailColor.withValues(alpha: 0.2)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );

      // Ball body
      canvas.drawCircle(
        Offset.zero,
        kBallRadius,
        Paint()..color = kBallColor,
      );

      // Ball shine
      canvas.drawCircle(
        const Offset(-2, -2),
        kBallRadius * 0.4,
        Paint()..color = Colors.white.withValues(alpha: 0.6),
      );

      canvas.restore();
    }

    // Bounce flashes
    for (final flash in bounceFlashes) {
      final alpha = flash.life.clamp(0.0, 1.0);
      final radius = (1 - alpha) * 20 + 5;
      canvas.drawCircle(
        flash.position,
        radius,
        Paint()
          ..color = kWallColor.withValues(alpha: alpha * 0.6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // Particles
    for (final p in particles) {
      final alpha = p.life.clamp(0.0, 1.0);
      final radius = alpha * 3;
      canvas.drawCircle(
        p.position,
        radius,
        Paint()..color = p.color.withValues(alpha: alpha),
      );
    }

    // Confetti
    for (final p in confetti) {
      final alpha = p.life.clamp(0.0, 1.0);
      canvas.drawRect(
        Rect.fromCenter(center: p.position, width: 6, height: 6),
        Paint()..color = p.color.withValues(alpha: alpha),
      );
    }
  }

  List<Coin> _visibleCoins() => levelData.coins;

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
