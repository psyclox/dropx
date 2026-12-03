import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_icons.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/transfer_service.dart';
import '../../core/services/network_check_service.dart';

class ReceiveScreen extends ConsumerStatefulWidget {
  const ReceiveScreen({super.key});

  @override
  ConsumerState<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends ConsumerState<ReceiveScreen>
    with TickerProviderStateMixin {
  bool _isListening = false;
  bool _isNetworkReady = false;
  late AnimationController _pulseController;
  late AnimationController _radarController;
  String? _myIp;
  StreamSubscription? _connectivitySub;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _isListening = ref.read(transferServiceProvider).isRunning;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _radarController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );

    if (_isListening) {
      _radarController.repeat();
    }

    _checkNetworkAndServer(initialCheck: true);

    _connectivitySub = Connectivity().onConnectivityChanged.listen((_) {
      _checkNetworkAndServer(initialCheck: false);
    });

    // Lightweight fallback check every 8 seconds (instead of aggressive 2s loop)
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      _checkNetworkAndServer(initialCheck: false);
    });
  }

  Future<void> _checkNetworkAndServer({bool initialCheck = false}) async {
    final status = await NetworkCheckService.getNetworkStatus();
    final ready = status.isReadyForSharing;
    final validIp = status.localIp ?? await NetworkCheckService.getValidLocalIp();

    if (mounted && (_isNetworkReady != ready || _myIp != validIp)) {
      setState(() {
        _isNetworkReady = ready;
        _myIp = validIp;
      });
    }

    if (ready && validIp != null) {
      // Always refresh server callbacks when ReceiveScreen is active (even if server is already running)
      _startServer();
    } else {
      if (_isListening) {
        _stopServer();
      }
      if (initialCheck && mounted) {
        // Prompt user to enable hotspot or connect to Wi-Fi
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isNetworkReady) {
            NetworkCheckService.showNetworkRequiredDialog(
              context,
              isSender: false,
              onRetry: () => _checkNetworkAndServer(),
            );
          }
        });
      }
    }
  }

  Future<void> _startServer() async {
    if (!_isNetworkReady || _myIp == null) {
      NetworkCheckService.showNetworkRequiredDialog(
        context,
        isSender: false,
        onRetry: () => _checkNetworkAndServer(),
      );
      return;
    }

    try {
      final transferService = ref.read(transferServiceProvider);
      final transfersNotifier = ref.read(activeTransfersProvider.notifier);
      final historyNotifier = ref.read(transferHistoryProvider.notifier);
      final profile = ref.read(userProfileProvider);
      await transferService.startServer(
        deviceName: profile.name,
        deviceId: profile.deviceId,
        onTransferStarted: (transfer) {
          transfersNotifier.add(transfer);
          try {
            if (mounted && context.mounted) {
              context.go('/home/transfer/${transfer.id}');
            }
          } catch (_) {}
        },
        onProgress: (id, bytes, total) {
          transfersNotifier.updateProgress(id, bytes, total);
        },
        onVerifying: (id) {
          transfersNotifier.setVerifying(id);
        },
        onComplete: (id, path) {
          final existing = transfersNotifier.getById(id);
          transfersNotifier.complete(id, path);
          historyNotifier.addEntry({
            'id': id,
            'fileName': existing?.fileName ?? path.split(Platform.pathSeparator).last,
            'fileSize': existing?.fileSize ?? 0,
            'direction': 'receiving',
            'status': 'completed',
            'deviceName': existing?.senderName ?? 'Unknown Device',
            'filePath': path,
            'speed': existing?.speed ?? 0.0,
            'timestamp': DateTime.now().toIso8601String(),
          });
        },
        onError: (id, err) {
          final existing = transfersNotifier.getById(id);
          transfersNotifier.fail(id, err);
          historyNotifier.addEntry({
            'id': id,
            'fileName': existing?.fileName ?? 'Transfer',
            'fileSize': existing?.fileSize ?? 0,
            'direction': 'receiving',
            'status': 'failed',
            'deviceName': existing?.senderName ?? 'Unknown Device',
            'filePath': existing?.filePath,
            'speed': 0.0,
            'errorMessage': err,
            'timestamp': DateTime.now().toIso8601String(),
          });
        },
        onBatchItemStatus: (id, idx, status) {
          transfersNotifier.updateBatchItemStatus(id, idx, status);
        },
        onCurrentFileChanged: (id, idx, fName, totalBytes) {
          transfersNotifier.updateCurrentFile(id, idx, fName, totalBytes);
        },
        onBatchCancelled: (id) {
          transfersNotifier.cancel(id);
        },
      );

      // Also start broadcasting device presence on UDP discovery so senders can immediately find this receiver
      await ref.read(discoveryServiceProvider).startBroadcasting(
        deviceName: profile.name,
        deviceId: profile.deviceId,
      );

      if (mounted) {
        setState(() => _isListening = true);
        if (!_radarController.isAnimating) {
          _radarController.repeat();
        }
      }
    } catch (_) {}
  }

  Future<void> _stopServer() async {
    final transferService = ref.read(transferServiceProvider);
    await transferService.stopServer();
    ref.read(discoveryServiceProvider).stopBroadcasting();
    if (mounted) {
      setState(() => _isListening = false);
      _radarController.stop();
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _radarController.dispose();
    _connectivitySub?.cancel();
    _pollTimer?.cancel();
    ref.read(discoveryServiceProvider).stopBroadcasting();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);

    return Scaffold(
      backgroundColor: context.baseColor,
      body: Stack(
        children: [
          // Animated radar background
          _buildRadarBackground(),

          SafeArea(
            child: Column(
              children: [
                _buildHeader(context),
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        if (!_isNetworkReady)
                          _buildOfflineWarningCard(context)
                        else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.accent.withOpacity(0.25)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.wifi_tethering_rounded, size: 16, color: AppColors.accent),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Receiver Mode: Ready to receive. Ask sender to scan your QR code.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: context.textPrimaryColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildStatusCard(context, profile),
                          const SizedBox(height: 24),
                          _buildQrSection(context, profile),
                        ],
                        const SizedBox(height: 24),
                        _buildInfoCard(context),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineWarningCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.warning.withOpacity(0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.warning.withOpacity(0.4)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warning.withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: AppColors.warning,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Hotspot or Wi-Fi Required',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.warning,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Turn on your Mobile Hotspot so nearby devices can connect to you, or join the same Wi-Fi router.',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.textSecondaryColor,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => NetworkCheckService.openNetworkSettings(hotspot: true),
                  icon: const Icon(Icons.wifi_tethering_rounded, size: 16),
                  label: const Text(
                    'Turn On Hotspot',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => NetworkCheckService.openNetworkSettings(hotspot: false),
                  icon: const Icon(Icons.wifi_rounded, size: 16),
                  label: const Text(
                    'Connect Wi-Fi',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.textPrimaryColor,
                    side: BorderSide(color: context.borderColor),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextButton.icon(
            onPressed: () => _checkNetworkAndServer(),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text(
              'Re-check Connection',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.05);
  }

  Widget _buildRadarBackground() {
    if (!_isListening) return const SizedBox.shrink();
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _radarController,
        builder: (_, __) {
          return CustomPaint(
            painter: _RadarPainter(_radarController.value, _isListening),
            size: MediaQuery.of(context).size,
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => context.go('/home'),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.borderColor),
              ),
              child: Center(
                child: SvgIconWidget(
                  svgPath: AppIcons.back,
                  size: 18,
                  color: context.textSecondaryColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Receive Files',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Ready to receive from nearby devices',
                  style: TextStyle(
                    fontSize: 12,
                    color: context.textMutedColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context, UserProfile profile) {
    return AnimatedBuilder(
      animation: _pulseController,
      builder: (_, __) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _isListening
                  ? AppColors.accent.withOpacity(0.4 + _pulseController.value * 0.2)
                  : context.borderColor,
            ),
            boxShadow: _isListening
                ? [
                    BoxShadow(
                      color: AppColors.accent.withOpacity(0.1 + _pulseController.value * 0.05),
                      blurRadius: 20,
                      spreadRadius: 2,
                    ),
                  ]
                : [],
          ),
          child: Column(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  if (_isListening)
                    Container(
                      width: 100 + _pulseController.value * 12,
                      height: 100 + _pulseController.value * 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.accent.withOpacity(
                            (1 - _pulseController.value) * 0.5,
                          ),
                          width: 2,
                        ),
                      ),
                    ),
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: _isListening
                          ? AppColors.receiveGradient
                          : LinearGradient(
                              colors: [context.borderColor, context.cardColor],
                            ),
                      border: Border.all(
                        color: _isListening ? AppColors.accent : context.borderColor,
                        width: 2,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'M',
                        style: const TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                profile.name,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _isListening ? 'Receiving service active' : 'Tap to start receiving',
                style: TextStyle(
                  fontSize: 13,
                  color: _isListening ? AppColors.accent : context.textMutedColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 24),
              GestureDetector(
                onTap: () {
                  if (_isListening) {
                    _stopServer();
                  } else {
                    _startServer();
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
                  decoration: BoxDecoration(
                    gradient: _isListening ? AppColors.receiveGradient : null,
                    color: _isListening ? null : context.baseColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _isListening ? Colors.transparent : context.borderColor,
                    ),
                    boxShadow: _isListening
                        ? [
                            BoxShadow(
                              color: AppColors.accent.withOpacity(0.3),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : [],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isListening ? Icons.stop_rounded : Icons.play_arrow_rounded,
                        color: _isListening ? Colors.white : context.textPrimaryColor,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _isListening ? 'Stop Receiving' : 'Start Receiving',
                        style: TextStyle(
                          color: _isListening ? Colors.white : context.textPrimaryColor,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ).animate().fadeIn(duration: 400.ms).scale(
      begin: const Offset(0.95, 0.95),
      curve: Curves.easeOutBack,
    );
  }

  Widget _buildQrSection(BuildContext context, UserProfile profile) {
    if (_myIp == null) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: context.borderColor),
        ),
        child: const Center(
          child: Column(
            children: [
              CircularProgressIndicator(strokeWidth: 2),
              SizedBox(height: 12),
              Text(
                'Detecting local IP address...',
                style: TextStyle(fontSize: 13, color: Colors.grey),
              ),
            ],
          ),
        ),
      );
    }

    final qrData = 'dropx://$_myIp:49152?name=${Uri.encodeComponent(profile.name)}&id=${profile.deviceId}';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Text(
                'Scan to Connect',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                ),
              ),
              const Spacer(),
              if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux)
                GestureDetector(
                  onTap: () => _showSenderQrScanner(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.primary.withOpacity(0.3)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.qr_code_scanner_rounded, size: 15, color: AppColors.primary),
                        SizedBox(width: 5),
                        Text(
                          'Scan Sender QR',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Icon(Icons.qr_code_2_rounded, size: 22, color: context.textMutedColor),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: QrImageView(
              data: qrData,
              version: QrVersions.auto,
              size: 180,
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.circle,
                color: Color(0xFF0A0A0F),
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.circle,
                color: Color(0xFF0A0A0F),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Device: ${profile.name}',
            style: TextStyle(
              color: context.textSecondaryColor,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          SelectableText(
            'IP: $_myIp',
            style: TextStyle(
              color: context.textMutedColor,
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: 'http://$_myIp:$kTransferPort'));
              HapticFeedback.lightImpact();
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('PC link copied: http://$_myIp:$kTransferPort'),
                  duration: const Duration(seconds: 2),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withOpacity(0.25)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.laptop_chromebook_rounded, size: 18, color: AppColors.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'PC Browser Web Share',
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'http://$_myIp:$kTransferPort',
                          style: TextStyle(
                            color: context.textPrimaryColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.copy_rounded, size: 15, color: AppColors.primary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.1);
  }

  Widget _buildInfoCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.primary.withOpacity(0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primary.withOpacity(0.15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
              SizedBox(width: 8),
              Text(
                'How to receive files',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...[
            '1. Ensure Wi-Fi or Hotspot is turned on',
            '2. Ask the sender to scan your QR code or browse nearby devices',
            '3. Accept incoming transfer requests',
            '4. Files will automatically save to your Downloads/DropX folder',
          ].map(
            (step) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(top: 6, right: 8),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      step,
                      style: TextStyle(
                        color: context.textSecondaryColor,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showSenderQrScanner(BuildContext context) {
    final controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        bool handled = false;
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.72,
            child: Stack(
              children: [
                MobileScanner(
                  controller: controller,
                  onDetect: (capture) {
                    if (handled) return;
                    for (final barcode in capture.barcodes) {
                      final val = barcode.rawValue;
                      if (val != null && val.startsWith('dropx://')) {
                        handled = true;
                        controller.dispose();
                        Navigator.pop(ctx);
                        _pairWithSenderQr(val);
                        break;
                      }
                    }
                  },
                ),
                Center(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.accent, width: 3),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.65),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Scan PC / Sender QR Code',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () {
                          controller.dispose();
                          Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.65),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pairWithSenderQr(String qrData) async {
    try {
      final uri = Uri.parse(qrData);
      final senderIp = uri.host;
      final senderPort = uri.hasPort ? uri.port : kTransferPort;
      final senderName = Uri.decodeComponent(uri.queryParameters['name'] ?? 'DropX Sender');

      if (!_isListening) {
        await _startServer();
      }
      final myIp = _myIp ?? await NetworkCheckService.getValidLocalIp();
      if (myIp == null || myIp.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cannot detect local IP. Ensure Wi-Fi or Hotspot is active.'),
            backgroundColor: AppColors.error,
          ),
        );
        return;
      }

      final profile = ref.read(userProfileProvider);
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await client.post(senderIp, senderPort, '/announce');
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode({
          'deviceId': profile.deviceId,
          'deviceName': profile.name,
          'ip': myIp,
          'platform': Platform.operatingSystem,
          'port': kTransferPort,
        }));
        await req.close();
      } finally {
        client.close();
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Paired with $senderName! Ready to receive files.'),
          backgroundColor: AppColors.accent,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not pair with sender: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }
}

class _RadarPainter extends CustomPainter {
  final double animationValue;
  final bool isListening;

  _RadarPainter(this.animationValue, this.isListening);

  @override
  void paint(Canvas canvas, Size size) {
    if (!isListening) return;

    final center = Offset(size.width / 2, size.height * 0.28);
    final maxRadius = size.width * 0.7;

    for (int i = 0; i < 3; i++) {
      final radius = ((animationValue + (i / 3.0)) % 1.0) * maxRadius;
      final opacity = (1.0 - (radius / maxRadius)).clamp(0.0, 1.0) * 0.15;

      final paint = Paint()
        ..color = AppColors.accent.withOpacity(opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0;

      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) {
    return oldDelegate.animationValue != animationValue ||
        oldDelegate.isListening != isListening;
  }
}
