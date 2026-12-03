import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_icons.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../shared/widgets/dropx_logo.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/transfer_service.dart';
import '../../core/services/network_check_service.dart';
import '../../core/models/transfer_model.dart';
import '../../core/models/device_model.dart';

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});

  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen>
    with TickerProviderStateMixin {
  late AnimationController _scanController;
  late AnimationController _pulseController;
  bool _isScanning = false;
  bool _isNetworkReady = false;
  StreamSubscription? _connectivitySub;
  StreamSubscription? _discoverySub;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat();
    
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    
    _checkNetworkAndScan();

    _connectivitySub = Connectivity().onConnectivityChanged.listen((_) {
      _checkNetworkAndScan();
    });

    // Fallback poll every 8 seconds instead of aggressive 2s loop
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      _checkNetworkAndScan();
    });
  }

  @override
  void dispose() {
    _scanController.dispose();
    _pulseController.dispose();
    _connectivitySub?.cancel();
    _discoverySub?.cancel();
    _pollTimer?.cancel();
    ref.read(discoveryServiceProvider).stopBroadcasting();
    super.dispose();
  }

  Future<void> _checkNetworkAndScan() async {
    final status = await NetworkCheckService.getNetworkStatus();
    final ready = status.isReadyForSharing;

    if (mounted && _isNetworkReady != ready) {
      setState(() {
        _isNetworkReady = ready;
      });
    }

    if (ready) {
      if (!_isScanning) {
        _startScanning();
      }
    } else {
      if (_isScanning) {
        if (mounted) setState(() => _isScanning = false);
        _scanController.stop();
        ref.read(discoveryServiceProvider).stopBroadcasting();
      }
    }
  }

  Future<void> _startScanning() async {
    if (mounted) setState(() => _isScanning = true);
    if (!_scanController.isAnimating) {
      _scanController.repeat();
    }
    
    final profile = ref.read(userProfileProvider);
    final discovery = ref.read(discoveryServiceProvider);
    
    await discovery.startBroadcasting(
      deviceName: profile.name,
      deviceId: profile.deviceId,
    );
    
    _discoverySub?.cancel();
    _discoverySub = discovery.discoveredDevices.listen((device) {
      ref.read(discoveredDevicesProvider.notifier).addOrUpdate(device);
    });
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(discoveredDevicesProvider);
    
    return Scaffold(
      backgroundColor: context.baseColor,
      body: Stack(
        children: [
          // Scanning animation background
          _buildScanBackground(),
          
          SafeArea(
            child: Column(
              children: [
                _buildHeader(context),
                _buildConnectionOptions(context),
                const SizedBox(height: 8),
                _buildDeviceCountBadge(devices.length),
                Expanded(
                  child: devices.isEmpty
                      ? _buildScanningState()
                      : _buildDeviceList(devices, context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanBackground() {
    if (!_isScanning) return const SizedBox.shrink();
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _scanController,
        builder: (_, __) {
          return CustomPaint(
            painter: _ScanPainter(_scanController.value),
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
                child: SvgIconWidget(svgPath: AppIcons.back, size: 18, color: context.textSecondaryColor),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Connect',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  'Find nearby devices to share',
                  style: TextStyle(fontSize: 12, color: context.textMutedColor),
                ),
              ],
            ),
          ),
          
          // Show QR button (available on both Windows & Mobile)
          GestureDetector(
            onTap: () => _showMyQrSheet(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.borderColor),
              ),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_2_rounded, size: 16, color: AppColors.accent),
                  SizedBox(width: 5),
                  Text(
                    'Show QR',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) ...[
            const SizedBox(width: 8),
            // Scan QR button (Mobile)
            GestureDetector(
              onTap: () => _showQrScanner(context),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  children: [
                    SvgIconWidget(svgPath: AppIcons.scan, size: 16, color: AppColors.primary),
                    const SizedBox(width: 5),
                    const Text(
                      'Scan QR',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConnectionOptions(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          // Connection roles guide banner
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primary.withOpacity(0.25)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Offline Guide: Receiver turns ON Hotspot • Sender joins it via Wi-Fi',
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
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
                    ? _ConnectionOptionCard(
                        icon: AppIcons.scan,
                        label: 'Show My QR',
                        subtitle: 'Scan from phone',
                        color: AppColors.primary,
                        onTap: () => _showMyQrSheet(context),
                      )
                    : _ConnectionOptionCard(
                        icon: AppIcons.scan,
                        label: 'Scan QR Code',
                        subtitle: 'Instant connect',
                        color: AppColors.primary,
                        onTap: () => _showQrScanner(context),
                      ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ConnectionOptionCard(
                  icon: AppIcons.wifi,
                  label: 'Join Hotspot',
                  subtitle: 'Receiver Wi-Fi',
                  color: AppColors.accent,
                  onTap: () => _showJoinDialog(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ConnectionOptionCard(
                  icon: AppIcons.hotspot,
                  label: 'Manual IP',
                  subtitle: 'Enter address',
                  color: AppColors.secondary,
                  onTap: () => _showManualIPDialog(context),
                ),
              ),
            ],
          ),
        ],
      ).animate().fadeIn(delay: 200.ms).slideY(begin: 0.2),
    );
  }

  Widget _buildDeviceCountBadge(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _pulseController,
            builder: (_, __) {
              return Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: !_isNetworkReady
                      ? AppColors.warning
                      : (_isScanning
                          ? AppColors.success.withOpacity(0.6 + _pulseController.value * 0.4)
                          : AppColors.textMuted),
                  boxShadow: _isScanning && _isNetworkReady
                      ? [
                          BoxShadow(
                            color: AppColors.success.withOpacity(0.4),
                            blurRadius: 4,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          Text(
            !_isNetworkReady
                ? 'Offline • Connect to Wi-Fi or Hotspot'
                : (_isScanning ? 'Scanning for nearby devices...' : 'Scan stopped'),
            style: TextStyle(
              color: !_isNetworkReady ? AppColors.warning : AppColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          if (count > 0 && _isNetworkReady)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.primary.withOpacity(0.3)),
              ),
              child: Text(
                '$count device${count != 1 ? 's' : ''} found',
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              ref.read(discoveredDevicesProvider.notifier).clear();
              _checkNetworkAndScan();
            },
            child: SvgIconWidget(svgPath: AppIcons.refresh, size: 18, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildScanningState() {
    if (!_isNetworkReady) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.warning.withOpacity(0.4), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.06),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: AppColors.warning.withOpacity(0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Icon(Icons.wifi_off_rounded, color: AppColors.warning, size: 36),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Wi-Fi is Turned Off',
                  style: TextStyle(
                    color: context.textPrimaryColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'DropX requires Wi-Fi to discover devices and send files directly.\n\nConnect to the Receiver\'s Hotspot or join your local Wi-Fi router.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.textMutedColor,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => NetworkCheckService.openNetworkSettings(),
                  icon: const Icon(Icons.wifi_rounded, size: 18),
                  label: const Text('Turn On Wi-Fi'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _showJoinDialog(context),
                  icon: const Icon(Icons.wifi_tethering_rounded, size: 18),
                  label: const Text('Connect to Receiver\'s Hotspot'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    side: const BorderSide(color: AppColors.primary),
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () => _showQrScanner(context),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                  label: const Text('Or Scan Receiver QR Code Directly'),
                  style: TextButton.styleFrom(
                    foregroundColor: context.textSecondaryColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedBuilder(
            animation: _scanController,
            builder: (_, __) {
              return SizedBox(
                width: 120,
                height: 120,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer ring
                    Transform.rotate(
                      angle: _scanController.value * 2 * pi,
                      child: Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: SweepGradient(
                            colors: [
                              AppColors.primary.withOpacity(0),
                              AppColors.primary.withOpacity(0.5),
                              AppColors.primary.withOpacity(0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: context.cardColor,
                        border: Border.all(color: context.borderColor, width: 2),
                      ),
                      child: const Center(
                        child: DropXLogo(
                          size: 52,
                          borderRadius: 12,
                          showGlow: false,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 24),
          Text(
            'Searching for devices...',
            style: TextStyle(
              color: context.textSecondaryColor,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Make sure the other device has\nDropX open and is nearby',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: context.textMutedColor,
              fontSize: 13,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceList(List<dynamic> devices, BuildContext context) {
    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      itemCount: devices.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final device = devices[index];
        return _DeviceCard(
          device: device,
          onConnect: () => _connectToDevice(device),
        ).animate().fadeIn(delay: Duration(milliseconds: index * 80)).slideX(begin: 0.3);
      },
    );
  }

  void _connectToDevice(dynamic device) async {
    final selectedPaths = ref.read(selectedFilesProvider);
    final profile = ref.read(userProfileProvider);
    final targetIp = device is DeviceModel ? device.ip : (device is String ? device : '');
    final deviceName = device is DeviceModel ? device.name : 'Target Device';

    if (selectedPaths.isNotEmpty && targetIp.isNotEmpty) {
      final transferId = const Uuid().v4();
      final firstFile = File(selectedPaths.first);
      final fileName = p.basename(selectedPaths.first);
      final fileSize = await firstFile.exists() ? await firstFile.length() : 0;

      final List<TransferQueueItem> queueItems = [];
      int totalBatchBytes = 0;
      for (int i = 0; i < selectedPaths.length; i++) {
        final fp = selectedPaths[i];
        final f = File(fp);
        final sz = await f.exists() ? await f.length() : 0;
        totalBatchBytes += sz;
        queueItems.add(TransferQueueItem(
          index: i,
          fileName: p.basename(fp),
          fileSize: sz,
          filePath: fp,
          status: i == 0 ? TransferStatus.inProgress : TransferStatus.pending,
        ));
      }

      final model = TransferModel(
        id: transferId,
        fileName: fileName,
        fileSize: totalBatchBytes > 0 ? totalBatchBytes : fileSize,
        mimeType: 'application/octet-stream',
        senderName: profile.name,
        receiverName: deviceName,
        status: TransferStatus.inProgress,
        createdAt: DateTime.now(),
        direction: TransferDirection.sending,
        filePath: selectedPaths.first,
        batchId: transferId,
        batchItems: queueItems,
      );

      final transfersNotifier = ref.read(activeTransfersProvider.notifier);
      final historyNotifier = ref.read(transferHistoryProvider.notifier);
      transfersNotifier.add(model);
      // Remember target device for continuous sharing without re-discovering
      ref.read(connectionStateProvider.notifier).setClientMode(targetIp, deviceName);

      final Map<String, String> pathByName = {
        for (final fp in selectedPaths) p.basename(fp): fp,
      };
      final Map<String, int> sizeByName = {
        for (final item in queueItems) item.fileName: item.fileSize,
      };

      // Start background send
      bool transferFailed = false;
      ref.read(transferServiceProvider).sendFiles(
        filePaths: selectedPaths,
        targetIp: targetIp,
        senderName: profile.name,
        batchId: transferId,
        onCurrentFileChanged: (idx, fName, totalBytes) {
          transfersNotifier.updateCurrentFile(transferId, idx, fName, totalBytes);
        },
        onBatchItemStatus: (idx, status) {
          transfersNotifier.updateBatchItemStatus(transferId, idx, status);
        },
        onBatchCancelled: () {
          transfersNotifier.cancel(transferId);
        },
        onFileProgress: (fName, sent, total) {
          transfersNotifier.updateProgress(
            transferId,
            sent,
            total,
          );
        },
        onFileVerifying: (fName) {
          transfersNotifier.setVerifying(transferId);
        },
        onFileComplete: (fName) {
          final currentSpeed = transfersNotifier.getById(transferId)?.speed ?? 0.0;
          historyNotifier.addEntry({
            'id': '${transferId}_$fName',
            'fileName': fName,
            'fileSize': sizeByName[fName] ?? fileSize,
            'direction': 'sending',
            'status': 'completed',
            'deviceName': deviceName,
            'filePath': pathByName[fName] ?? selectedPaths.first,
            'speed': currentSpeed,
            'timestamp': DateTime.now().toIso8601String(),
          });
        },
        onFileError: (fName, err) {
          transferFailed = true;
          transfersNotifier.fail(transferId, '$fName: $err');
          historyNotifier.addEntry({
            'id': '${transferId}_$fName',
            'fileName': fName,
            'fileSize': sizeByName[fName] ?? fileSize,
            'direction': 'sending',
            'status': 'failed',
            'deviceName': deviceName,
            'filePath': pathByName[fName] ?? selectedPaths.first,
            'speed': 0.0,
            'errorMessage': err,
            'timestamp': DateTime.now().toIso8601String(),
          });
        },
        onAllComplete: () {
          if (!transferFailed) {
            transfersNotifier.complete(transferId, selectedPaths.first);
          }
        },
      );

      if (!mounted) return;
      context.go('/home/transfer/$transferId');
    } else {
      if (!mounted) return;
      context.go('/home/transfer/new', extra: device);
    }
  }

  void _showJoinDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _JoinHotspotSheet(),
    );
  }

  void _showManualIPDialog(BuildContext context) {
    final controller = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: context.cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          24, 24, 24, 24 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter Device IP / Connect',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.textPrimaryColor,
              ),
            ),
            const SizedBox(height: 12),
            // Quick preset shortcut buttons
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.phone_android_rounded, size: 16, color: AppColors.primary),
                  label: const Text('Android Hotspot (192.168.43.1)', style: TextStyle(fontSize: 11)),
                  onPressed: () {
                    controller.text = '192.168.43.1';
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.router_rounded, size: 16, color: AppColors.accent),
                  label: const Text('Default Gateway', style: TextStyle(fontSize: 11)),
                  onPressed: () async {
                    final gw = await NetworkCheckService.getGatewayIp();
                    if (gw != null) controller.text = gw;
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              style: TextStyle(color: context.textPrimaryColor),
              decoration: InputDecoration(
                hintText: '192.168.x.x',
                hintStyle: TextStyle(color: context.textMutedColor),
                prefixIcon: Icon(Icons.dns_outlined, color: context.textMutedColor),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: GestureDetector(
                onTap: () {
                  final ip = controller.text.trim();
                  Navigator.pop(ctx);
                  if (ip.isNotEmpty) {
                    _connectToDevice(
                      DeviceModel(
                        id: ip,
                        name: 'Device $ip',
                        ip: ip,
                        platform: 'Network',
                        lastSeen: DateTime.now(),
                      ),
                    );
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Center(
                    child: Text(
                      'Connect & Send',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showQrScanner(BuildContext context) {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      _showManualIPDialog(context);
      return;
    }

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
            height: MediaQuery.of(ctx).size.height * 0.75,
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
                        Navigator.pop(ctx);
                        _handleScannedQr(val);
                        break;
                      }
                    }
                  },
                ),
                // Overlay viewfinder frame
                Center(
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.primary, width: 3),
                      borderRadius: BorderRadius.circular(24),
                    ),
                  ),
                ),
                // Header & close
                Positioned(
                  top: 16,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Scan Receiver QR Code',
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
                            color: Colors.black.withOpacity(0.6),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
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

  void _handleScannedQr(String qrData) {
    try {
      final uri = Uri.parse(qrData);
      final ip = uri.host;
      final name = Uri.decodeComponent(uri.queryParameters['name'] ?? 'DropX Receiver');
      final id = uri.queryParameters['id'] ?? ip;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Connected to $name ($ip)'),
          backgroundColor: AppColors.primary,
        ),
      );

      _connectToDevice(
        DeviceModel(
          id: id,
          name: name,
          ip: ip,
          platform: 'Receiver',
          lastSeen: DateTime.now(),
        ),
      );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Invalid QR code: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  void _showMyQrSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _SenderQrSheet(
        onPaired: (device) {
          if (Navigator.canPop(ctx)) Navigator.pop(ctx);
          ref.read(discoveredDevicesProvider.notifier).addOrUpdate(device);
          _connectToDevice(device);
        },
      ),
    );
  }
}

// ─── Connection Option Card ───────────────────────────────────────────────────

class _ConnectionOptionCard extends StatefulWidget {
  final String icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ConnectionOptionCard({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  State<_ConnectionOptionCard> createState() => _ConnectionOptionCardState();
}

class _ConnectionOptionCardState extends State<_ConnectionOptionCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: widget.color.withOpacity(0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: widget.color.withOpacity(0.2)),
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: widget.color.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: SvgIconWidget(svgPath: widget.icon, size: 20, color: widget.color),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: widget.color,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                widget.subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Device Card ──────────────────────────────────────────────────────────────

class _DeviceCard extends StatefulWidget {
  final dynamic device;
  final VoidCallback onConnect;

  const _DeviceCard({required this.device, required this.onConnect});

  @override
  State<_DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<_DeviceCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final name = widget.device.name as String? ?? 'Unknown';
    final platform = widget.device.platform as String? ?? 'Unknown';
    final ip = widget.device.ip as String? ?? '';
    
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onConnect();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              // Device avatar
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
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
                      name,
                      style: TextStyle(
                        color: context.textPrimaryColor,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        SvgIconWidget(
                          svgPath: platform.toLowerCase() == 'android'
                              ? AppIcons.phone : AppIcons.laptop,
                          size: 12,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          platform,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          width: 4,
                          height: 4,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          ip,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              
              // Connect button
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Text(
                  'Connect',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JoinHotspotSheet extends StatefulWidget {
  @override
  State<_JoinHotspotSheet> createState() => _JoinHotspotSheetState();
}

class _JoinHotspotSheetState extends State<_JoinHotspotSheet> {
  List<Map<String, dynamic>> _networks = [];
  bool _scanning = true;

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      _scanning = false;
    } else {
      _scan();
    }
  }

  Future<void> _scan() async {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      setState(() => _scanning = false);
      return;
    }
    setState(() => _scanning = true);
    final results = await NetworkCheckService.scanNearbyWifi();
    if (mounted) {
      setState(() {
        _networks = results;
        _scanning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.wifi_find_rounded, color: AppColors.accent, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isDesktop ? 'Offline PC / Hotspot Setup' : 'Nearby Hotspots & Wi-Fi',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                  ),
                ),
              ),
              if (!isDesktop)
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  onPressed: _scan,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isDesktop
                ? 'For Laptop-to-Laptop offline sharing (no internet needed):\n1. Turn ON Mobile Hotspot on one laptop.\n2. Join that Wi-Fi from the other laptop.'
                : 'Select the receiver\'s hotspot to connect for offline sharing:',
            style: TextStyle(color: context.textSecondaryColor, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 16),
          if (isDesktop) ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      NetworkCheckService.openNetworkSettings(hotspot: true);
                    },
                    icon: const Icon(Icons.wifi_tethering_rounded, size: 17),
                    label: const Text('Mobile Hotspot'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.accent,
                      side: const BorderSide(color: AppColors.accent),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      NetworkCheckService.openNetworkSettings(hotspot: false);
                    },
                    icon: const Icon(Icons.wifi_rounded, size: 17),
                    label: const Text('Wi-Fi Settings'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ] else if (_scanning)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
              ),
            )
          else if (_networks.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline, size: 20, color: Colors.grey),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'No hotspots detected yet. Ensure the other phone has Hotspot turned ON.',
                      style: TextStyle(color: context.textMutedColor, fontSize: 12),
                    ),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _networks.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (ctx, i) {
                  final net = _networks[i];
                  final ssid = net['ssid'] as String? ?? 'Unknown';
                  final level = net['level'] as int? ?? -70;
                  final isDropX = ssid.toLowerCase().contains('dropx');
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                    tileColor: isDropX ? AppColors.primary.withOpacity(0.12) : context.cardColor,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isDropX ? AppColors.primary : context.borderColor,
                      ),
                    ),
                    leading: Icon(
                      Icons.wifi_rounded,
                      color: isDropX ? AppColors.primary : context.textPrimaryColor,
                      size: 20,
                    ),
                    title: Text(
                      ssid,
                      style: TextStyle(
                        fontWeight: isDropX ? FontWeight.w700 : FontWeight.w600,
                        fontSize: 13,
                        color: isDropX ? AppColors.primary : context.textPrimaryColor,
                      ),
                    ),
                    subtitle: Text(
                      'Signal: ${level > -60 ? "Strong" : "Good"}',
                      style: TextStyle(color: context.textMutedColor, fontSize: 11),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                    onTap: () {
                      Navigator.pop(context);
                      NetworkCheckService.openNetworkSettings(hotspot: false);
                    },
                  );
                },
              ),
            ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                Navigator.pop(context);
                NetworkCheckService.openNetworkSettings(hotspot: false);
              },
              icon: const Icon(Icons.settings_rounded, size: 18),
              label: const Text('Open Wi-Fi Settings'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Scan Background Painter ──────────────────────────────────────────────────

class _ScanPainter extends CustomPainter {
  final double progress;
  _ScanPainter(this.progress);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.55);
    
    for (int i = 0; i < 4; i++) {
      final wave = (progress + i * 0.25) % 1.0;
      final radius = wave * size.width * 0.6;
      final opacity = (1 - wave) * 0.04;
      
      final paint = Paint()
        ..color = AppColors.primary.withOpacity(opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(_ScanPainter old) => old.progress != progress;
}

// ─── Sender QR Pairing Sheet (for Windows & Mobile) ───────────────────────────

class _SenderQrSheet extends ConsumerStatefulWidget {
  final void Function(DeviceModel) onPaired;

  const _SenderQrSheet({required this.onPaired});

  @override
  ConsumerState<_SenderQrSheet> createState() => _SenderQrSheetState();
}

class _SenderQrSheetState extends ConsumerState<_SenderQrSheet> {
  String? _localIp;
  StreamSubscription<DeviceModel>? _pairSub;

  @override
  void initState() {
    super.initState();
    _initPairing();
  }

  Future<void> _initPairing() async {
    final profile = ref.read(userProfileProvider);
    final transferService = ref.read(transferServiceProvider);

    // Ensure local HTTP server is running so Mobile can POST /announce after scanning
    await transferService.startServer(
      deviceName: profile.name,
      deviceId: profile.deviceId,
      onTransferStarted: (_) {},
      onProgress: (_, __, ___) {},
      onComplete: (_, __) {},
      onError: (_, __) {},
    );

    _pairSub = transferService.pairedDevices.listen((device) {
      if (mounted) {
        widget.onPaired(device);
      }
    });

    final ip = await NetworkCheckService.getValidLocalIp();
    if (mounted) {
      setState(() => _localIp = ip);
    }
  }

  @override
  void dispose() {
    _pairSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    final qrData = _localIp != null
        ? 'dropx://$_localIp:$kTransferPort?name=${Uri.encodeComponent(profile.name)}&id=${profile.deviceId}&role=sender'
        : null;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.qr_code_2_rounded, color: AppColors.accent, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Scan from Mobile Receiver',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'On your phone, open Receive → tap "Scan Sender QR" to pair and start transferring immediately.',
            style: TextStyle(fontSize: 12, color: context.textSecondaryColor, height: 1.4),
          ),
          const SizedBox(height: 20),
          if (qrData == null)
            const Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
            )
          else ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: QrImageView(
                data: qrData,
                version: QrVersions.auto,
                size: 200,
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
            const SizedBox(height: 14),
            Text(
              '${profile.name} • $_localIp',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.textPrimaryColor,
                fontFamily: 'monospace',
              ),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}
