import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/services/network_check_service.dart';
import '../../shared/widgets/dropx_logo.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late AnimationController _orbitController;
  late AnimationController _sweepController;
  Timer? _statusTimer;
  int _statusIdx = 0;
  String? _localIp;

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  List<String> get _statusSteps => _isDesktop
      ? const [
          'Initializing peer-to-peer Wi-Fi service...',
          'Binding local discovery port 49152...',
          'Scanning nearby DropX devices...',
        ]
      : const [
          'Preparing transfer pool...',
          'Checking local Wi-Fi Direct...',
          'Ready to discover nearby devices',
        ];

  @override
  void initState() {
    super.initState();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat();

    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();

    _sweepController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();

    _detectNodeIp();

    _statusTimer = Timer.periodic(const Duration(milliseconds: 900), (_) {
      if (mounted) {
        setState(() {
          _statusIdx = (_statusIdx + 1) % _statusSteps.length;
        });
      }
    });

    Future.delayed(const Duration(milliseconds: 2600), () {
      if (mounted) context.go('/home');
    });
  }

  Future<void> _detectNodeIp() async {
    final ip = await NetworkCheckService.getValidLocalIp();
    if (mounted) {
      setState(() => _localIp = ip);
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _orbitController.dispose();
    _sweepController.dispose();
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    final secondaryColor = isDark ? AppColors.accent : AppColors.secondary;

    return Scaffold(
      backgroundColor: context.baseColor,
      body: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: double.infinity,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: _isDesktop ? 32 : 20,
              vertical: _isDesktop ? 28 : 28,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
              // Top System Status Bar (Desktop) or Spacer (Mobile)
              if (_isDesktop)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1024),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: context.surfaceColor,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: context.borderColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.wifi_tethering_rounded,
                              size: 16,
                              color: secondaryColor,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'LOCAL NODE · ${_localIp ?? 'OFFLINE READY'}',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                letterSpacing: 0.2,
                                color: context.textSecondaryColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'v$kAppVersion',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: context.textMutedColor,
                        ),
                      ),
                    ],
                  ).animate().fadeIn(duration: 350.ms),
                )
              else
                const SizedBox(height: 24),

              // Centered Animated Brand & Loader
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildDiscoveryEmblem(context, secondaryColor),
                  SizedBox(height: _isDesktop ? 28 : 24),

                  // Brand Title & Tagline
                  Text(
                    'DropX',
                    style: TextStyle(
                      fontSize: _isDesktop ? 38 : 30,
                      fontWeight: FontWeight.w800,
                      color: context.textPrimaryColor,
                      letterSpacing: -0.5,
                    ),
                  ).animate().fadeIn(delay: 150.ms, duration: 400.ms),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: _isDesktop ? 32 : 24,
                        height: 1,
                        color: context.borderColor,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'SHARE WITHOUT LIMITS',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 2.0,
                          color: context.textSecondaryColor,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: _isDesktop ? 32 : 24,
                        height: 1,
                        color: context.borderColor,
                      ),
                    ],
                  ).animate().fadeIn(delay: 250.ms, duration: 400.ms),

                  SizedBox(height: _isDesktop ? 32 : 28),

                  // Animated Progress Track & Live Status
                  SizedBox(
                    width: _isDesktop ? 320 : 256,
                    child: Column(
                      children: [
                        Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: isDark
                                ? AppColors.bgCardHover
                                : const Color(0xFFE7E7F8),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          clipBehavior: Clip.hardEdge,
                          child: AnimatedBuilder(
                            animation: _sweepController,
                            builder: (_, __) {
                              return LayoutBuilder(
                                builder: (ctx, constraints) {
                                  final w = constraints.maxWidth;
                                  final barW = w * 0.45;
                                  final t = Curves.easeInOut
                                      .transform(_sweepController.value);
                                  final dx = -barW + (w + barW) * t;
                                  return Stack(
                                    children: [
                                      Transform.translate(
                                        offset: Offset(dx, 0),
                                        child: Container(
                                          width: barW,
                                          height: 6,
                                          decoration: BoxDecoration(
                                            color: AppColors.primary,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: secondaryColor,
                              ),
                            ),
                            const SizedBox(width: 6),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Text(
                                _statusSteps[_statusIdx],
                                key: ValueKey(_statusIdx),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: context.textSecondaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ).animate().fadeIn(delay: 300.ms, duration: 350.ms),
                ],
              ),

              // Bottom Hint (Desktop) or Build Version Footer (Mobile)
              if (_isDesktop)
                Text(
                  'Zero cloud dependencies · Direct local network transfer',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.textMutedColor,
                  ),
                ).animate().fadeIn(delay: 350.ms, duration: 350.ms)
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'v$kAppVersion',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: context.textMutedColor,
                    ),
                  ).animate().fadeIn(delay: 350.ms, duration: 350.ms),
                ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildDiscoveryEmblem(BuildContext context, Color secondaryColor) {
    final outerSize = _isDesktop ? 176.0 : 160.0;
    final orbitSize = _isDesktop ? 160.0 : 144.0;

    return SizedBox(
      width: outerSize,
      height: outerSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Concentric pulse ring 1
          _buildPulseRing(outerSize, AppColors.primary, 0.0),
          // Concentric pulse ring 2 (staggered 0.5)
          _buildPulseRing(outerSize, secondaryColor, 0.5),

          // Rotating dashed orbital arc
          AnimatedBuilder(
            animation: _orbitController,
            builder: (_, __) {
              return Transform.rotate(
                angle: _orbitController.value * 2 * pi,
                child: CustomPaint(
                  size: Size(orbitSize, orbitSize),
                  painter: _OrbitalArcPainter(color: secondaryColor),
                ),
              );
            },
          ),

          // Inner circular emblem container (no glow, slightly larger icon)
          Container(
            width: 122,
            height: 122,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.surfaceColor,
              border: Border.all(color: context.borderColor, width: 1),
            ),
            child: const Center(
              child: DropXLogo(
                size: 92,
                borderRadius: 18,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ],
      ),
    )
        .animate()
        .scale(
          begin: const Offset(0.82, 0.82),
          end: const Offset(1.0, 1.0),
          duration: 500.ms,
          curve: Curves.easeOutBack,
        )
        .fadeIn(duration: 350.ms);
  }

  Widget _buildPulseRing(double size, Color color, double phaseOffset) {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (_, __) {
        final t = (_pulseController.value + phaseOffset) % 1.0;
        final scale = 0.88 + (0.34 * Curves.easeOut.transform(t));
        final opacity = t < 0.7 ? (1.0 - (t / 0.7)) * 0.5 : 0.0;
        return Transform.scale(
          scale: scale,
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: color.withOpacity(opacity),
                width: 1.2,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OrbitalArcPainter extends CustomPainter {
  final Color color;

  _OrbitalArcPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (size.width / 2) - 6;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    // Two opposing orbital arcs matching stroke-dasharray="48 180"
    canvas.drawArc(rect, 0, 0.65, false, paint);
    canvas.drawArc(rect, pi, 0.65, false, paint);
  }

  @override
  bool shouldRepaint(_OrbitalArcPainter oldDelegate) =>
      oldDelegate.color != color;
}
