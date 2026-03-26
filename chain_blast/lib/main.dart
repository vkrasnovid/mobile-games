import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const kCols = 6;
const kRows = 8;
const kTotalRounds = 10;
const kCascadeDelay = Duration(milliseconds: 300);
const kFuseTime = Duration(milliseconds: 500);
const kBgColor = Color(0xFF1A1A2E);
const kMinGroupSize = 3;

const orbColors = [
  Color(0xFFFF6B6B), // coral
  Color(0xFF4ECDC4), // mint
  Color(0xFFA78BFA), // lavender
  Color(0xFFFBBF24), // gold
  Color(0xFF60A5FA), // sky
];

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(const ChainBlastApp());
}

class ChainBlastApp extends StatelessWidget {
  const ChainBlastApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chain Blast',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(scaffoldBackgroundColor: kBgColor),
      home: const GameScreen(),
    );
  }
}

class Particle {
  Offset position;
  Offset velocity;
  Color color;
  double life;
  double size;

  Particle({
    required this.position,
    required this.velocity,
    required this.color,
    this.life = 1.0,
    this.size = 4.0,
  });
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  final _random = Random();

  // Grid: -1 = empty, 0..4 = color index
  List<List<int>> grid = [];

  // Animation state
  Set<int> explodingCells = {};
  List<Particle> particles = [];
  bool isCascading = false;
  bool isFusing = false;
  int? fusingCell;

  // Score
  int roundScore = 0;
  int totalScore = 0;
  int currentRound = 1;
  int highScore = 0;
  bool gameOver = false;
  bool roundOver = false;

  // Combo text
  String comboText = '';
  double comboOpacity = 0.0;

  // Screen shake
  double shakeX = 0;
  double shakeY = 0;

  // Confetti
  List<Particle> confetti = [];

  // Animation controllers
  late AnimationController _breatheController;
  late AnimationController _particleController;

  @override
  void initState() {
    super.initState();
    _breatheController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);

    _particleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 16),
    )..addListener(_updateParticles);
    _particleController.repeat();

    _loadHighScore();
    _generateGrid();
  }

  @override
  void dispose() {
    _breatheController.dispose();
    _particleController.dispose();
    super.dispose();
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      highScore = prefs.getInt('chain_blast_high') ?? 0;
    });
  }

  Future<void> _saveHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('chain_blast_high', highScore);
  }

  void _generateGrid() {
    grid = List.generate(
      kRows,
      (_) => List.generate(kCols, (_) => _random.nextInt(orbColors.length)),
    );
    roundScore = 0;
    roundOver = false;
  }

  int _cellIndex(int row, int col) => row * kCols + col;

  Set<int> _floodFill(int row, int col) {
    final color = grid[row][col];
    if (color < 0) return {};
    final visited = <int>{};
    final queue = <List<int>>[];
    queue.add([row, col]);
    visited.add(_cellIndex(row, col));

    while (queue.isNotEmpty) {
      final cell = queue.removeAt(0);
      final r = cell[0], c = cell[1];
      for (final d in [[-1, 0], [1, 0], [0, -1], [0, 1]]) {
        final nr = r + d[0], nc = c + d[1];
        if (nr < 0 || nr >= kRows || nc < 0 || nc >= kCols) continue;
        final idx = _cellIndex(nr, nc);
        if (visited.contains(idx)) continue;
        if (grid[nr][nc] == color) {
          visited.add(idx);
          queue.add([nr, nc]);
        }
      }
    }
    return visited;
  }

  Set<int> _findGroups() {
    final toExplode = <int>{};
    final visited = <int>{};

    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        final idx = _cellIndex(r, c);
        if (grid[r][c] < 0 || visited.contains(idx)) continue;
        final group = _floodFill(r, c);
        visited.addAll(group);
        if (group.length >= kMinGroupSize) {
          toExplode.addAll(group);
        }
      }
    }
    return toExplode;
  }

  void _applyGravity() {
    for (int c = 0; c < kCols; c++) {
      final column = <int>[];
      for (int r = kRows - 1; r >= 0; r--) {
        if (grid[r][c] >= 0) column.add(grid[r][c]);
      }
      for (int r = kRows - 1; r >= 0; r--) {
        final idx = kRows - 1 - r;
        grid[r][c] = idx < column.length ? column[idx] : -1;
      }
    }
  }

  void _spawnExplosionParticles(Set<int> cells) {
    for (final idx in cells) {
      final row = idx ~/ kCols;
      final col = idx % kCols;
      final color = grid[row][col];
      if (color < 0) continue;
      final orbColor = orbColors[color];

      for (int i = 0; i < 8; i++) {
        final angle = (i / 8) * 2 * pi + _random.nextDouble() * 0.3;
        final speed = 80 + _random.nextDouble() * 120;
        particles.add(Particle(
          position: Offset(col.toDouble(), row.toDouble()),
          velocity: Offset(cos(angle) * speed, sin(angle) * speed),
          color: orbColor,
          life: 1.0,
          size: 2 + _random.nextDouble() * 3,
        ));
      }
    }
  }

  void _triggerShake() {
    shakeX = (_random.nextDouble() - 0.5) * 8;
    shakeY = (_random.nextDouble() - 0.5) * 8;
    Future.delayed(const Duration(milliseconds: 50), () {
      if (mounted) setState(() { shakeX = 0; shakeY = 0; });
    });
  }

  void _showCombo(int waves, int orbCount) {
    String text;
    if (orbCount >= 20) {
      text = 'MEGA CHAIN!';
    } else if (waves >= 5) {
      text = 'x$waves! INCREDIBLE!';
    } else if (waves >= 3) {
      text = 'x$waves! AMAZING!';
    } else if (waves >= 2) {
      text = 'x$waves!';
    } else if (orbCount >= 10) {
      text = 'NICE!';
    } else {
      return;
    }

    setState(() {
      comboText = text;
      comboOpacity = 1.0;
    });

    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() { comboOpacity = 0.0; });
    });
  }

  void _spawnConfetti() {
    for (int i = 0; i < 60; i++) {
      confetti.add(Particle(
        position: Offset(
          _random.nextDouble() * kCols,
          -_random.nextDouble() * 2,
        ),
        velocity: Offset(
          (_random.nextDouble() - 0.5) * 100,
          100 + _random.nextDouble() * 200,
        ),
        color: orbColors[_random.nextInt(orbColors.length)],
        life: 1.0,
        size: 3 + _random.nextDouble() * 4,
      ));
    }
  }

  void _updateParticles() {
    if (particles.isEmpty && confetti.isEmpty) return;
    setState(() {
      const dt = 0.016;
      particles.removeWhere((p) {
        p.position += p.velocity * dt;
        p.velocity = Offset(p.velocity.dx * 0.96, p.velocity.dy + 150 * dt);
        p.life -= dt * 1.5;
        return p.life <= 0;
      });
      confetti.removeWhere((p) {
        p.position += p.velocity * dt;
        p.velocity = Offset(p.velocity.dx * 0.98, p.velocity.dy + 50 * dt);
        p.life -= dt * 0.4;
        return p.life <= 0;
      });
    });
  }

  Future<void> _onTap(int row, int col) async {
    if (isCascading || isFusing || gameOver || roundOver) return;
    if (grid[row][col] < 0) return;

    // Fuse animation
    setState(() {
      isFusing = true;
      fusingCell = _cellIndex(row, col);
    });
    HapticFeedback.lightImpact();
    await Future.delayed(kFuseTime);

    if (!mounted) return;

    setState(() {
      isFusing = false;
      fusingCell = null;
      isCascading = true;
    });

    // Initial bomb explosion: flood fill from tapped orb
    final initialGroup = _floodFill(row, col);
    int totalDestroyed = 0;
    int waves = 0;

    if (initialGroup.isNotEmpty) {
      _spawnExplosionParticles(initialGroup);
      HapticFeedback.mediumImpact();
      setState(() { explodingCells = initialGroup; });
      await Future.delayed(const Duration(milliseconds: 200));
      if (!mounted) return;

      totalDestroyed += initialGroup.length;
      waves++;

      for (final idx in initialGroup) {
        grid[idx ~/ kCols][idx % kCols] = -1;
      }
      setState(() { explodingCells = {}; });

      _applyGravity();
      setState(() {});
      await Future.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;

      // Cascade: find and destroy groups of 3+
      while (true) {
        await Future.delayed(kCascadeDelay);
        if (!mounted) return;
        final groups = _findGroups();
        if (groups.isEmpty) break;

        waves++;
        _spawnExplosionParticles(groups);
        HapticFeedback.mediumImpact();

        if (groups.length > 10) _triggerShake();

        setState(() { explodingCells = groups; });
        await Future.delayed(const Duration(milliseconds: 200));
        if (!mounted) return;

        totalDestroyed += groups.length;

        for (final idx in groups) {
          grid[idx ~/ kCols][idx % kCols] = -1;
        }
        setState(() { explodingCells = {}; });

        _applyGravity();
        setState(() {});
        await Future.delayed(const Duration(milliseconds: 150));
        if (!mounted) return;
      }
    }

    // Score calculation
    if (totalDestroyed > 0) {
      final multiplier = max(1, waves);
      final score = totalDestroyed * multiplier * 10;
      roundScore += score;
      totalScore += score;

      _showCombo(multiplier, totalDestroyed);

      if (totalDestroyed > (kRows * kCols * 0.5)) {
        _spawnConfetti();
      }

      if (totalScore > highScore) {
        highScore = totalScore;
        _saveHighScore();
      }
    }

    // Check if board is empty
    bool hasOrbs = false;
    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        if (grid[r][c] >= 0) {
          hasOrbs = true;
          break;
        }
      }
      if (hasOrbs) break;
    }

    setState(() {
      isCascading = false;
      if (!hasOrbs) roundOver = true;
    });
  }

  void _nextRound() {
    if (currentRound >= kTotalRounds) {
      setState(() { gameOver = true; });
      return;
    }
    setState(() {
      currentRound++;
      _generateGrid();
    });
  }

  void _endRoundEarly() {
    setState(() { roundOver = true; });
  }

  void _restart() {
    setState(() {
      totalScore = 0;
      currentRound = 1;
      gameOver = false;
      _generateGrid();
    });
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    const gridPadding = 16.0;
    final gridWidth = screenWidth - gridPadding * 2;
    final cellSize = gridWidth / kCols;
    final gridHeight = cellSize * kRows;

    return Scaffold(
      body: SafeArea(
        child: Transform.translate(
          offset: Offset(shakeX, shakeY),
          child: Column(
            children: [
              _buildHeader(),
              const SizedBox(height: 8),
              _buildScoreBar(),
              const SizedBox(height: 12),
              Expanded(
                child: Center(
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: gridPadding),
                        child: SizedBox(
                          width: gridWidth,
                          height: gridHeight,
                          child: _buildGrid(cellSize),
                        ),
                      ),
                      if (particles.isNotEmpty || confetti.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: gridPadding),
                          child: SizedBox(
                            width: gridWidth,
                            height: gridHeight,
                            child: CustomPaint(
                              painter: ParticlePainter(
                                particles: particles,
                                confetti: confetti,
                                cellSize: cellSize,
                              ),
                            ),
                          ),
                        ),
                      if (comboOpacity > 0)
                        Positioned.fill(
                          child: Center(
                            child: AnimatedOpacity(
                              opacity: comboOpacity,
                              duration: const Duration(milliseconds: 300),
                              child: Text(
                                comboText,
                                style: TextStyle(
                                  fontSize: 48,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  shadows: [
                                    Shadow(
                                      color: orbColors[0].withAlpha(200),
                                      blurRadius: 20,
                                    ),
                                    Shadow(
                                      color: orbColors[3].withAlpha(200),
                                      blurRadius: 40,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _buildBottomBar(),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            'CHAIN BLAST',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
              color: Colors.white.withAlpha(230),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(20),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.emoji_events, color: orbColors[3], size: 16),
                const SizedBox(width: 4),
                Text(
                  '$highScore',
                  style: TextStyle(
                    color: orbColors[3],
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScoreBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _scoreChip('ROUND', '$currentRound/$kTotalRounds', orbColors[4]),
          _scoreChip('ROUND', '$roundScore', orbColors[1]),
          _scoreChip('TOTAL', '$totalScore', orbColors[0]),
        ],
      ),
    );
  }

  Widget _scoreChip(String label, String value, Color color) {
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: color.withAlpha(150),
            letterSpacing: 1,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildGrid(double cellSize) {
    return AnimatedBuilder(
      animation: _breatheController,
      builder: (context, child) {
        return Stack(
          children: [
            for (int r = 0; r < kRows; r++)
              for (int c = 0; c < kCols; c++)
                if (grid.isNotEmpty && r < grid.length && c < grid[r].length && grid[r][c] >= 0)
                  Positioned(
                    left: c * cellSize,
                    top: r * cellSize,
                    width: cellSize,
                    height: cellSize,
                    child: _buildOrb(r, c, cellSize),
                  ),
          ],
        );
      },
    );
  }

  Widget _buildOrb(int row, int col, double cellSize) {
    final colorIdx = grid[row][col];
    if (colorIdx < 0) return const SizedBox();

    final color = orbColors[colorIdx];
    final idx = _cellIndex(row, col);
    final isExploding = explodingCells.contains(idx);
    final isFuse = isFusing && fusingCell == idx;

    final breathe = _breatheController.value;
    final orbSize = cellSize * 0.78 + breathe * 2;
    final glowSpread = 4.0 + breathe * 3;

    if (isExploding) {
      return Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1.0, end: 0.0),
          duration: const Duration(milliseconds: 200),
          builder: (context, value, child) {
            return Transform.scale(
              scale: value,
              child: Container(
                width: orbSize,
                height: orbSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withAlpha((255 * value).toInt()),
                  boxShadow: [
                    BoxShadow(
                      color: color.withAlpha((200 * value).toInt()),
                      blurRadius: 20,
                      spreadRadius: 10,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    return GestureDetector(
      onTap: () => _onTap(row, col),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          width: isFuse ? orbSize * 1.2 : orbSize,
          height: isFuse ? orbSize * 1.2 : orbSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                isFuse ? const Color(0xFFFF8A80) : Color.lerp(color, Colors.white, 0.4)!,
                isFuse ? Colors.red : color,
                Color.lerp(color, Colors.black, 0.3)!,
              ],
              stops: const [0.0, 0.5, 1.0],
            ),
            boxShadow: [
              BoxShadow(
                color: (isFuse ? Colors.red : color).withAlpha(140),
                blurRadius: isFuse ? 20 : 8 + glowSpread,
                spreadRadius: isFuse ? 4 : 1,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    if (gameOver) {
      return Column(
        children: [
          Text(
            'GAME OVER',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              color: orbColors[0],
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Final Score: $totalScore',
            style: const TextStyle(fontSize: 20, color: Colors.white70),
          ),
          if (totalScore >= highScore && totalScore > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'NEW HIGH SCORE!',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: orbColors[3],
                ),
              ),
            ),
          const SizedBox(height: 16),
          _actionButton('PLAY AGAIN', orbColors[1], _restart),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (!roundOver && !isCascading && !isFusing)
          _actionButton('END ROUND', Colors.white24, _endRoundEarly),
        if (roundOver)
          _actionButton(
            currentRound >= kTotalRounds ? 'FINISH' : 'NEXT ROUND',
            orbColors[4],
            currentRound >= kTotalRounds
                ? () => setState(() => gameOver = true)
                : _nextRound,
          ),
      ],
    );
  }

  Widget _actionButton(String label, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
        decoration: BoxDecoration(
          color: color.withAlpha(50),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: color.withAlpha(100), width: 1.5),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: color == Colors.white24
                ? Colors.white.withAlpha(150)
                : color.withAlpha(230),
            letterSpacing: 2,
          ),
        ),
      ),
    );
  }
}

class ParticlePainter extends CustomPainter {
  final List<Particle> particles;
  final List<Particle> confetti;
  final double cellSize;

  ParticlePainter({
    required this.particles,
    required this.confetti,
    required this.cellSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();

    for (final p in particles) {
      paint.color = p.color.withAlpha((255 * p.life).clamp(0, 255).toInt());
      final x = (p.position.dx + 0.5) * cellSize;
      final y = (p.position.dy + 0.5) * cellSize;
      canvas.drawCircle(Offset(x, y), p.size * p.life, paint);
    }

    for (final p in confetti) {
      paint.color = p.color.withAlpha((255 * p.life).clamp(0, 255).toInt());
      final x = (p.position.dx + 0.5) * cellSize;
      final y = (p.position.dy + 0.5) * cellSize;
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(x, y),
          width: p.size,
          height: p.size * 0.6,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
