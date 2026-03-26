import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const MergeNovaApp());
}

// ── Tier Definitions ──────────────────────────────────────────────────────────

enum CelestialTier {
  asteroid(1, 'Asteroid', Color(0xFF888888), 20, 1),
  moon(2, 'Moon', Color(0xFFC0C0C0), 28, 5),
  planet(3, 'Planet', Color(0xFF4A90D9), 36, 25),
  gasGiant(4, 'Gas Giant', Color(0xFFE8744F), 44, 125),
  star(5, 'Star', Color(0xFFFFD700), 52, 625),
  supernova(6, 'Supernova', Color(0xFFFFFFFF), 60, 3125);

  final int tier;
  final String label;
  final Color color;
  final double size;
  final int score;

  const CelestialTier(this.tier, this.label, this.color, this.size, this.score);

  CelestialTier? get next {
    final idx = CelestialTier.values.indexWhere((e) => e == this);
    if (idx < CelestialTier.values.length - 1) {
      return CelestialTier.values[idx + 1];
    }
    return null;
  }
}

// ── Cell Body ─────────────────────────────────────────────────────────────────

class CelestialBody {
  CelestialTier tier;
  double animPhase;

  CelestialBody(this.tier) : animPhase = Random().nextDouble() * 2 * pi;
}

// ── Particle ──────────────────────────────────────────────────────────────────

class _Particle {
  Offset position;
  Offset velocity;
  double life;
  double maxLife;
  Color color;
  double size;

  _Particle({
    required this.position,
    required this.velocity,
    required this.life,
    required this.color,
    required this.size,
  }) : maxLife = life;
}

// ── App ───────────────────────────────────────────────────────────────────────

class MergeNovaApp extends StatelessWidget {
  const MergeNovaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Merge Nova',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0A1A),
      ),
      home: const GameScreen(),
    );
  }
}

// ── Game Screen ───────────────────────────────────────────────────────────────

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with TickerProviderStateMixin {
  static const int gridSize = 5;
  static const double spawnInterval = 2.0;

  late List<List<CelestialBody?>> grid;
  int score = 0;
  int highScore = 0;
  bool gameOver = false;
  double spawnTimer = spawnInterval;
  bool isPlaying = false;

  // Drag state
  int? dragFromRow;
  int? dragFromCol;
  int? dragToRow;
  int? dragToCol;

  // Animation
  late AnimationController _tickController;
  late AnimationController _mergeAnimController;
  final List<_Particle> _particles = [];
  final Random _rng = Random();

  // Screen flash for supernova
  double _screenFlash = 0;
  double _cameraShake = 0;

  // Star field
  late List<_Star> _stars;

  // Merge animation state
  bool _isMerging = false;
  Offset? _mergeFrom;
  Offset? _mergeTo;
  CelestialTier? _mergeTier;
  double _mergeProgress = 0;

  // Spawn warning
  double _spawnWarningOpacity = 0;

  @override
  void initState() {
    super.initState();
    _stars = List.generate(120, (_) => _Star(_rng));
    _loadHighScore();

    _tickController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..addListener(_onTick);
    _tickController.repeat();

    _mergeAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _startNewGame();
  }

  DateTime _lastTick = DateTime.now();

  void _onTick() {
    final now = DateTime.now();
    final dt = (now.difference(_lastTick).inMicroseconds / 1000000).clamp(0.0, 0.1);
    _lastTick = now;

    if (!isPlaying || gameOver || _isMerging) return;

    setState(() {
      // Update spawn timer
      spawnTimer -= dt;
      _spawnWarningOpacity = spawnTimer < 0.5 ? (1.0 - spawnTimer / 0.5) : 0;

      if (spawnTimer <= 0) {
        _spawnAsteroid();
        spawnTimer = spawnInterval;
      }

      // Update particles
      _updateParticles(dt);

      // Screen flash decay
      if (_screenFlash > 0) _screenFlash = (_screenFlash - dt * 4).clamp(0.0, 1.0);
      if (_cameraShake > 0) _cameraShake = (_cameraShake - dt * 8).clamp(0.0, 1.0);

      // Star rotation
      for (final s in _stars) {
        s.angle += s.speed * dt * 0.02;
      }
    });
  }

  void _updateParticles(double dt) {
    for (final p in _particles) {
      p.position += p.velocity * dt;
      p.life -= dt;
      p.velocity *= 0.97;
    }
    _particles.removeWhere((p) => p.life <= 0);
  }

  Future<void> _loadHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      highScore = prefs.getInt('merge_nova_high_score') ?? 0;
    });
  }

  Future<void> _saveHighScore() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('merge_nova_high_score', highScore);
  }

  void _startNewGame() {
    grid = List.generate(gridSize, (_) => List.filled(gridSize, null));
    score = 0;
    gameOver = false;
    spawnTimer = spawnInterval;
    isPlaying = true;
    _particles.clear();
    _screenFlash = 0;
    _cameraShake = 0;
    _lastTick = DateTime.now();

    // Place 3 random asteroids
    final positions = <Point<int>>[];
    while (positions.length < 3) {
      final r = _rng.nextInt(gridSize);
      final c = _rng.nextInt(gridSize);
      final p = Point(r, c);
      if (!positions.contains(p)) {
        positions.add(p);
        grid[r][c] = CelestialBody(CelestialTier.asteroid);
      }
    }
  }

  void _spawnAsteroid() {
    final empties = <Point<int>>[];
    for (int r = 0; r < gridSize; r++) {
      for (int c = 0; c < gridSize; c++) {
        if (grid[r][c] == null) empties.add(Point(r, c));
      }
    }
    if (empties.isEmpty) {
      _checkGameOver();
      return;
    }
    final p = empties[_rng.nextInt(empties.length)];
    grid[p.x][p.y] = CelestialBody(CelestialTier.asteroid);

    // Check if grid full after spawn
    if (empties.length == 1) {
      _checkGameOver();
    }
  }

  void _checkGameOver() {
    // Check if any adjacent same-tier pairs exist
    for (int r = 0; r < gridSize; r++) {
      for (int c = 0; c < gridSize; c++) {
        if (grid[r][c] == null) return; // Empty cell exists
        final tier = grid[r][c]!.tier;
        if (r > 0 && grid[r - 1][c]?.tier == tier) return;
        if (r < gridSize - 1 && grid[r + 1][c]?.tier == tier) return;
        if (c > 0 && grid[r][c - 1]?.tier == tier) return;
        if (c < gridSize - 1 && grid[r][c + 1]?.tier == tier) return;
      }
    }
    gameOver = true;
    isPlaying = false;
    if (score > highScore) {
      highScore = score;
      _saveHighScore();
    }
  }

  void _performMerge(int fromRow, int fromCol, int toRow, int toCol) {
    final fromBody = grid[fromRow][fromCol];
    final toBody = grid[toRow][toCol];
    if (fromBody == null || toBody == null) return;
    if (fromBody.tier != toBody.tier) return;

    // Check adjacency
    final dr = (fromRow - toRow).abs();
    final dc = (fromCol - toCol).abs();
    if (dr + dc != 1) return;

    final tier = fromBody.tier;
    final nextTier = tier.next;

    HapticFeedback.mediumImpact();

    // Clear source
    grid[fromRow][fromCol] = null;

    if (tier == CelestialTier.supernova) {
      // Supernova merge: clear surrounding cells
      _supernovaExplosion(toRow, toCol);
    } else if (nextTier != null) {
      // Normal merge
      grid[toRow][toCol] = CelestialBody(nextTier);
      score += nextTier.score;
      _spawnMergeParticles(toRow, toCol, nextTier.color);

      // Check chain merges
      _checkChainMerge(toRow, toCol);
    }
  }

  void _supernovaExplosion(int row, int col) {
    HapticFeedback.heavyImpact();
    int bonus = 0;

    for (int r = row - 1; r <= row + 1; r++) {
      for (int c = col - 1; c <= col + 1; c++) {
        if (r >= 0 && r < gridSize && c >= 0 && c < gridSize) {
          if (grid[r][c] != null) {
            bonus += grid[r][c]!.tier.score;
          }
          grid[r][c] = null;
        }
      }
    }

    score += CelestialTier.supernova.score + bonus;
    _screenFlash = 1.0;
    _cameraShake = 1.0;

    // Spawn explosion particles
    _spawnExplosionParticles(row, col);
  }

  void _checkChainMerge(int row, int col) {
    final body = grid[row][col];
    if (body == null) return;

    final tier = body.tier;
    final directions = [
      [-1, 0],
      [1, 0],
      [0, -1],
      [0, 1],
    ];

    for (final d in directions) {
      final nr = row + d[0];
      final nc = col + d[1];
      if (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
        if (grid[nr][nc]?.tier == tier) {
          // Chain merge!
          _spawnNebulaParticles(row, col);
          Future.delayed(const Duration(milliseconds: 150), () {
            if (mounted) {
              setState(() {
                _performMerge(nr, nc, row, col);
              });
            }
          });
          return;
        }
      }
    }
  }

  void _spawnMergeParticles(int row, int col, Color color) {
    for (int i = 0; i < 12; i++) {
      final angle = _rng.nextDouble() * 2 * pi;
      final speed = 40 + _rng.nextDouble() * 80;
      _particles.add(_Particle(
        position: Offset.zero, // Will be positioned during paint
        velocity: Offset(cos(angle) * speed, sin(angle) * speed),
        life: 0.4 + _rng.nextDouble() * 0.4,
        color: color.withValues(alpha: 0.8),
        size: 2 + _rng.nextDouble() * 3,
      ));
      // Store grid position in the particle position for now
      _particles.last.position = Offset(col.toDouble(), row.toDouble());
    }
  }

  void _spawnExplosionParticles(int row, int col) {
    for (int i = 0; i < 40; i++) {
      final angle = _rng.nextDouble() * 2 * pi;
      final speed = 80 + _rng.nextDouble() * 200;
      _particles.add(_Particle(
        position: Offset(col.toDouble(), row.toDouble()),
        velocity: Offset(cos(angle) * speed, sin(angle) * speed),
        life: 0.6 + _rng.nextDouble() * 0.6,
        color: Color.lerp(Colors.white, Colors.orange, _rng.nextDouble())!
            .withValues(alpha: 0.9),
        size: 3 + _rng.nextDouble() * 5,
      ));
    }
  }

  void _spawnNebulaParticles(int row, int col) {
    for (int i = 0; i < 20; i++) {
      final angle = _rng.nextDouble() * 2 * pi;
      final speed = 30 + _rng.nextDouble() * 60;
      _particles.add(_Particle(
        position: Offset(col.toDouble(), row.toDouble()),
        velocity: Offset(cos(angle) * speed, sin(angle) * speed),
        life: 0.5 + _rng.nextDouble() * 0.5,
        color: Color.lerp(
            Colors.purpleAccent, Colors.cyanAccent, _rng.nextDouble())!
            .withValues(alpha: 0.6),
        size: 2 + _rng.nextDouble() * 4,
      ));
    }
  }

  @override
  void dispose() {
    _tickController.dispose();
    _mergeAnimController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final gridPadding = 16.0;
    final gridWidth = screenWidth - gridPadding * 2;
    final cellSize = gridWidth / gridSize;

    return Scaffold(
      body: Stack(
        children: [
          // Star field background
          Positioned.fill(
            child: CustomPaint(
              painter: _StarFieldPainter(_stars, DateTime.now().millisecondsSinceEpoch / 1000.0),
            ),
          ),

          // Camera shake wrapper
          Transform.translate(
            offset: _cameraShake > 0
                ? Offset(
                    (_rng.nextDouble() - 0.5) * _cameraShake * 12,
                    (_rng.nextDouble() - 0.5) * _cameraShake * 12,
                  )
                : Offset.zero,
            child: SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  // Title
                  const Text(
                    'MERGE NOVA',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 6,
                      color: Colors.white,
                      shadows: [
                        Shadow(color: Color(0xFF4A90D9), blurRadius: 20),
                        Shadow(color: Color(0xFF4A90D9), blurRadius: 40),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Score row
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gridPadding),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _ScoreBox(label: 'SCORE', value: score),
                        _TimerIndicator(
                          progress: spawnTimer / spawnInterval,
                          warning: _spawnWarningOpacity,
                        ),
                        _ScoreBox(label: 'HIGH', value: highScore),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Tier legend
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gridPadding),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: CelestialTier.values.map((t) {
                        return Column(
                          children: [
                            Container(
                              width: t.size * 0.45,
                              height: t.size * 0.45,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: t.color,
                                boxShadow: [
                                  BoxShadow(
                                    color: t.color.withValues(alpha: 0.5),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              t.label,
                              style: TextStyle(
                                fontSize: 8,
                                color: Colors.white.withValues(alpha: 0.5),
                              ),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Game grid
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: gridPadding),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: _buildGrid(cellSize),
                    ),
                  ),
                  const Spacer(),
                  if (gameOver) ...[
                    const Text(
                      'GAME OVER',
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                        color: Colors.redAccent,
                        letterSpacing: 4,
                        shadows: [
                          Shadow(color: Colors.red, blurRadius: 30),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: () => setState(() => _startNewGame()),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4A90D9),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 40, vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                      ),
                      child: const Text(
                        'PLAY AGAIN',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),

          // Screen flash overlay
          if (_screenFlash > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Colors.white.withValues(alpha: _screenFlash * 0.6),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGrid(double cellSize) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.1),
          width: 1,
        ),
        color: Colors.white.withValues(alpha: 0.03),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: [
            // Grid cells
            GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: gridSize,
              ),
              itemCount: gridSize * gridSize,
              itemBuilder: (context, index) {
                final row = index ~/ gridSize;
                final col = index % gridSize;
                return _buildCell(row, col, cellSize);
              },
            ),
            // Particle overlay
            Positioned.fill(
              child: CustomPaint(
                painter: _ParticlePainter(
                  particles: _particles,
                  cellSize: cellSize,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCell(int row, int col, double cellSize) {
    final body = grid[row][col];
    final isDragSource = dragFromRow == row && dragFromCol == col;
    final isDragTarget = dragToRow == row && dragToCol == col;

    // Spawn warning: highlight empty cells with red border
    final showSpawnWarning = body == null && _spawnWarningOpacity > 0;

    return DragTarget<_DragData>(
      onWillAcceptWithDetails: (details) {
        final data = details.data;
        // Check adjacency
        final dr = (data.row - row).abs();
        final dc = (data.col - col).abs();
        if (dr + dc != 1) return false;
        // Check same tier
        final target = grid[row][col];
        if (target == null) return false;
        final source = grid[data.row][data.col];
        if (source == null) return false;
        return source.tier == target.tier;
      },
      onAcceptWithDetails: (details) {
        final data = details.data;
        setState(() {
          _performMerge(data.row, data.col, row, col);
          dragFromRow = null;
          dragFromCol = null;
          dragToRow = null;
          dragToCol = null;
        });
      },
      onMove: (details) {
        setState(() {
          dragToRow = row;
          dragToCol = col;
        });
      },
      onLeave: (_) {
        setState(() {
          dragToRow = null;
          dragToCol = null;
        });
      },
      builder: (context, candidateData, rejectedData) {
        final isValidTarget = candidateData.isNotEmpty;

        return Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: isValidTarget
                  ? Colors.white.withValues(alpha: 0.5)
                  : showSpawnWarning
                      ? Colors.redAccent.withValues(alpha: _spawnWarningOpacity * 0.6)
                      : Colors.white.withValues(alpha: 0.06),
              width: isValidTarget ? 2 : 0.5,
            ),
            color: isValidTarget
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.transparent,
          ),
          child: body != null && !isDragSource
              ? Draggable<_DragData>(
                  data: _DragData(row, col),
                  onDragStarted: () {
                    setState(() {
                      dragFromRow = row;
                      dragFromCol = col;
                    });
                  },
                  onDragEnd: (_) {
                    setState(() {
                      dragFromRow = null;
                      dragFromCol = null;
                      dragToRow = null;
                      dragToCol = null;
                    });
                  },
                  feedback: SizedBox(
                    width: cellSize,
                    height: cellSize,
                    child: Center(
                      child: _CelestialBodyWidget(
                        tier: body.tier,
                        phase: body.animPhase,
                        ghost: true,
                      ),
                    ),
                  ),
                  childWhenDragging: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: body.tier.color.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                  ),
                  child: Center(
                    child: _CelestialBodyWidget(
                      tier: body.tier,
                      phase: body.animPhase,
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }
}

// ── Drag Data ─────────────────────────────────────────────────────────────────

class _DragData {
  final int row;
  final int col;
  _DragData(this.row, this.col);
}

// ── Score Box ─────────────────────────────────────────────────────────────────

class _ScoreBox extends StatelessWidget {
  final String label;
  final int value;

  const _ScoreBox({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: Colors.white.withValues(alpha: 0.07),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: Colors.white.withValues(alpha: 0.5),
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$value',
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Timer Indicator ───────────────────────────────────────────────────────────

class _TimerIndicator extends StatelessWidget {
  final double progress;
  final double warning;

  const _TimerIndicator({required this.progress, required this.warning});

  @override
  Widget build(BuildContext context) {
    final color = Color.lerp(Colors.redAccent, const Color(0xFF4A90D9), progress)!;
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(
            value: progress,
            backgroundColor: Colors.white.withValues(alpha: 0.1),
            color: color,
            strokeWidth: 3,
          ),
          Icon(
            Icons.auto_awesome,
            color: color,
            size: 18,
          ),
        ],
      ),
    );
  }
}

// ── Celestial Body Widget ─────────────────────────────────────────────────────

class _CelestialBodyWidget extends StatefulWidget {
  final CelestialTier tier;
  final double phase;
  final bool ghost;

  const _CelestialBodyWidget({
    required this.tier,
    required this.phase,
    this.ghost = false,
  });

  @override
  State<_CelestialBodyWidget> createState() => _CelestialBodyWidgetState();
}

class _CelestialBodyWidgetState extends State<_CelestialBodyWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value * 2 * pi + widget.phase;
        return CustomPaint(
          size: Size(widget.tier.size, widget.tier.size),
          painter: _CelestialBodyPainter(
            tier: widget.tier,
            time: t,
            ghost: widget.ghost,
          ),
        );
      },
    );
  }
}

// ── Celestial Body Painter ────────────────────────────────────────────────────

class _CelestialBodyPainter extends CustomPainter {
  final CelestialTier tier;
  final double time;
  final bool ghost;

  _CelestialBodyPainter({
    required this.tier,
    required this.time,
    this.ghost = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final alpha = ghost ? 0.7 : 1.0;

    // Glow
    if (tier.tier >= 4) {
      final glowRadius = radius * (1.3 + 0.1 * sin(time * 2));
      final glowPaint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          glowRadius,
          [
            tier.color.withValues(alpha: 0.4 * alpha),
            tier.color.withValues(alpha: 0),
          ],
        );
      canvas.drawCircle(center, glowRadius, glowPaint);
    }

    // Main body
    final bodyPaint = Paint()
      ..shader = ui.Gradient.radial(
        center + Offset(-radius * 0.2, -radius * 0.2),
        radius * 1.2,
        [
          Color.lerp(tier.color, Colors.white, 0.3)!.withValues(alpha: alpha),
          tier.color.withValues(alpha: alpha),
          Color.lerp(tier.color, Colors.black, 0.4)!.withValues(alpha: alpha),
        ],
        [0.0, 0.5, 1.0],
      );
    canvas.drawCircle(center, radius * 0.8, bodyPaint);

    // Gas Giant ring
    if (tier == CelestialTier.gasGiant) {
      final ringPaint = Paint()
        ..color = const Color(0xFFE8A060).withValues(alpha: 0.6 * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.scale(1.0, 0.35);
      canvas.drawCircle(Offset.zero, radius * 1.1, ringPaint);
      canvas.restore();
    }

    // Star pulse
    if (tier == CelestialTier.star) {
      final pulseRadius = radius * (0.85 + 0.08 * sin(time * 3));
      final pulsePaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.3 * alpha);
      canvas.drawCircle(center, pulseRadius, pulsePaint);
    }

    // Supernova pulse animation
    if (tier == CelestialTier.supernova) {
      final pulseRadius = radius * (0.9 + 0.15 * sin(time * 4));
      final pulsePaint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          pulseRadius,
          [
            Colors.white.withValues(alpha: 0.6 * alpha),
            Colors.white.withValues(alpha: 0),
          ],
        );
      canvas.drawCircle(center, pulseRadius * 1.5, pulsePaint);

      // Rays
      final rayPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.2 * alpha)
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      for (int i = 0; i < 8; i++) {
        final angle = time * 0.5 + i * pi / 4;
        final inner = radius * 0.9;
        final outer = radius * (1.4 + 0.2 * sin(time * 2 + i));
        canvas.drawLine(
          center + Offset(cos(angle) * inner, sin(angle) * inner),
          center + Offset(cos(angle) * outer, sin(angle) * outer),
          rayPaint,
        );
      }
    }

    // Asteroid tumble detail
    if (tier == CelestialTier.asteroid) {
      final detailPaint = Paint()
        ..color = Colors.grey.shade600.withValues(alpha: alpha)
        ..style = PaintingStyle.fill;
      final angle = time * 0.5;
      canvas.drawCircle(
        center + Offset(cos(angle) * radius * 0.3, sin(angle) * radius * 0.3),
        radius * 0.2,
        detailPaint,
      );
    }

    // Highlight
    final highlightPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3 * alpha);
    canvas.drawCircle(
      center + Offset(-radius * 0.25, -radius * 0.25),
      radius * 0.2,
      highlightPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CelestialBodyPainter oldDelegate) => true;
}

// ── Star Field ────────────────────────────────────────────────────────────────

class _Star {
  double x, y;
  double size;
  double brightness;
  double speed;
  double angle;
  double distance;

  _Star(Random rng)
      : x = rng.nextDouble(),
        y = rng.nextDouble(),
        size = 0.5 + rng.nextDouble() * 2,
        brightness = 0.2 + rng.nextDouble() * 0.8,
        speed = 0.2 + rng.nextDouble() * 0.8,
        angle = rng.nextDouble() * 2 * pi,
        distance = 0.1 + rng.nextDouble() * 0.5;
}

class _StarFieldPainter extends CustomPainter {
  final List<_Star> stars;
  final double time;

  _StarFieldPainter(this.stars, this.time);

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final centerY = size.height / 2;

    for (final star in stars) {
      final twinkle = 0.5 + 0.5 * sin(time * star.speed * 2 + star.angle);
      final alpha = star.brightness * twinkle;

      // Slow rotation around center
      final rotAngle = star.angle + time * 0.01 * star.speed;
      final dx = cos(rotAngle) * star.distance * size.width;
      final dy = sin(rotAngle) * star.distance * size.height;

      final px = centerX + dx;
      final py = centerY + dy;

      if (px < 0 || px > size.width || py < 0 || py > size.height) continue;

      final paint = Paint()
        ..color = Colors.white.withValues(alpha: alpha.clamp(0.0, 1.0));
      canvas.drawCircle(Offset(px, py), star.size, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarFieldPainter oldDelegate) => true;
}

// ── Particle Painter ──────────────────────────────────────────────────────────

class _ParticlePainter extends CustomPainter {
  final List<_Particle> particles;
  final double cellSize;

  _ParticlePainter({required this.particles, required this.cellSize});

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in particles) {
      final lifeRatio = (p.life / p.maxLife).clamp(0.0, 1.0);
      final centerX = (p.position.dx + 0.5) * cellSize;
      final centerY = (p.position.dy + 0.5) * cellSize;

      final paint = Paint()
        ..color = p.color.withValues(alpha: lifeRatio * (p.color.a));
      canvas.drawCircle(
        Offset(centerX + p.velocity.dx * (1 - lifeRatio) * 0.5,
            centerY + p.velocity.dy * (1 - lifeRatio) * 0.5),
        p.size * lifeRatio,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter oldDelegate) => true;
}
