import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:path/path.dart' as p;
import '../models/transfer_model.dart';
import '../models/device_model.dart';
import 'storage_service.dart';
import 'network_check_service.dart';

const int kTransferPort = 49152;
const int kDiscoveryPort = 49153;
const String kAppId = 'DROPX_V1';

// ─── Providers ─────────────────────────────────────────────────────────────

final transferServiceProvider = Provider<TransferService>((ref) {
  final service = TransferService();
  ref.onDispose(() => service.dispose());
  return service;
});

final discoveryServiceProvider = Provider<DiscoveryService>((ref) {
  final service = DiscoveryService();
  ref.onDispose(() => service.dispose());
  return service;
});

final activeTransfersProvider = StateNotifierProvider<ActiveTransfersNotifier, List<TransferModel>>((ref) {
  return ActiveTransfersNotifier();
});

final discoveredDevicesProvider = StateNotifierProvider<DiscoveredDevicesNotifier, List<DeviceModel>>((ref) {
  return DiscoveredDevicesNotifier();
});

// ─── Transfer Service ───────────────────────────────────────────────────────

class TransferService {
  HttpServer? _server;
  final _uuid = const Uuid();
  String _serverDeviceName = 'DropX Device';
  String _serverDeviceId = const Uuid().v4();
  
  Function(TransferModel)? _onTransferStarted;
  Function(String, int, int)? _onProgress;
  Function(String)? _onVerifying;
  Function(String, String)? _onComplete;
  Function(String, String)? _onError;

  bool get isRunning => _server != null;
  
  final StreamController<TransferEvent> _eventController = 
      StreamController<TransferEvent>.broadcast();
  
  Stream<TransferEvent> get events => _eventController.stream;

  /// Start HTTP server to receive files (or update listener callbacks if already running)
  Future<void> startServer({
    String? deviceName,
    String? deviceId,
    required Function(TransferModel) onTransferStarted,
    required Function(String, int, int) onProgress,
    Function(String)? onVerifying,
    required Function(String, String) onComplete,
    required Function(String, String) onError,
  }) async {
    if (deviceName != null) _serverDeviceName = deviceName;
    if (deviceId != null) _serverDeviceId = deviceId;
    _onTransferStarted = onTransferStarted;
    _onProgress = onProgress;
    _onVerifying = onVerifying;
    _onComplete = onComplete;
    _onError = onError;

    // If server is already running, avoid port collisions and keep socket open
    if (_server != null) return;

    final router = Router();
    
    // Handshake endpoint
    router.get('/ping', (Request req) {
      return Response.ok(
        jsonEncode({
          'status': 'ok',
          'app': kAppId,
          'deviceId': _serverDeviceId,
          'deviceName': _serverDeviceName,
          'platform': Platform.operatingSystem,
          'port': kTransferPort,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    });

    // Client registration endpoint
    router.post('/announce', (Request req) async {
      try {
        final body = await req.readAsString();
        jsonDecode(body);
        return Response.ok(jsonEncode({'status': 'acknowledged'}));
      } catch (_) {
        return Response.ok('{}');
      }
    });

    // Web-share endpoint for browser transfer from PC or other phones
    router.get('/', (Request req) => Response.movedPermanently('/web'));
    router.get('/web', (Request req) {
      final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>DropX Web Share</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #0A0A0F; color: #fff; display: flex; flex-direction: column; align-items: center; justify-content: center; min-height: 100vh; margin: 0; padding: 20px; box-sizing: border-box; }
    .card { background: #13141C; border: 1px solid #232538; border-radius: 20px; padding: 32px; max-width: 480px; width: 100%; text-align: center; box-shadow: 0 10px 30px rgba(0,0,0,0.5); }
    h1 { margin: 0 0 8px; font-size: 24px; color: #fff; }
    p { color: #8A8FAD; font-size: 14px; margin: 0 0 24px; }
    .dropzone { border: 2px dashed #4F46E5; border-radius: 14px; padding: 32px 16px; margin-bottom: 20px; background: rgba(79, 70, 229, 0.05); cursor: pointer; transition: 0.2s; }
    .dropzone:hover { background: rgba(79, 70, 229, 0.12); }
    .btn { background: #4F46E5; color: #fff; border: none; padding: 12px 24px; border-radius: 12px; font-weight: 600; font-size: 14px; cursor: pointer; width: 100%; transition: 0.2s; }
    .btn:hover { background: #4338CA; }
    #status { margin-top: 16px; font-size: 13px; color: #10B981; min-height: 20px; }
  </style>
</head>
<body>
  <div class="card">
    <h1>DropX Direct Share</h1>
    <p>Connected to <strong>$_serverDeviceName</strong></p>
    <div class="dropzone" id="dz" onclick="document.getElementById('fi').click()">
      <div style="font-size: 36px; margin-bottom: 8px;">📁</div>
      <div style="font-weight: 600; font-size: 15px;">Click or Drop Files Here</div>
      <div style="color: #6B7280; font-size: 12px; margin-top: 4px;">Send directly from your PC or browser</div>
      <input type="file" id="fi" multiple style="display:none" onchange="uploadFiles(this.files)">
    </div>
    <div id="status"></div>
  </div>
  <script>
    async function uploadFiles(files) {
      const st = document.getElementById('status');
      if (!files.length) return;
      for (const f of files) {
        st.innerText = 'Sending ' + f.name + '...';
        try {
          const initRes = await fetch('/transfer/init', {
            method: 'POST',
            body: JSON.stringify({ fileName: f.name, fileSize: f.size, mimeType: f.type, senderName: 'Web Browser' })
          });
          const initData = await initRes.json();
          await fetch('/transfer/' + initData.transferId + '/upload', {
            method: 'POST',
            headers: { 'x-file-name': f.name, 'x-file-size': f.size },
            body: f
          });
          st.innerText = '✓ Sent ' + f.name + ' successfully!';
        } catch (e) {
          st.innerText = 'Failed: ' + e;
        }
      }
    }
  </script>
</body>
</html>
''';
      return Response.ok(html, headers: {'Content-Type': 'text/html; charset=utf-8'});
    });
    
    // File info endpoint (metadata)
    router.post('/transfer/init', (Request req) async {
      try {
        final body = await req.readAsString();
        final data = jsonDecode(body) as Map<String, dynamic>;
        
        final transferId = _uuid.v4();
        final model = TransferModel(
          id: transferId,
          fileName: data['fileName'] as String,
          fileSize: data['fileSize'] as int,
          mimeType: data['mimeType'] as String? ?? 'application/octet-stream',
          checksum: data['checksum'] as String?,
          senderName: data['senderName'] as String? ?? 'Unknown',
          status: TransferStatus.pending,
          createdAt: DateTime.now(),
          direction: TransferDirection.receiving,
        );
        
        _onTransferStarted?.call(model);
        
        return Response.ok(
          jsonEncode({'transferId': transferId, 'accepted': true}),
          headers: {'Content-Type': 'application/json'},
        );
      } catch (e) {
        return Response.internalServerError(body: e.toString());
      }
    });
    
    // File upload endpoint
    router.post('/transfer/<transferId>/upload', (Request req, String transferId) async {
      try {
        final downloadsDir = await _getDownloadPath();
        final fileName = req.headers['x-file-name'] ?? 'received_file';
        final fileSize = int.tryParse(req.headers['x-file-size'] ?? '0') ?? 0;
        final checksum = req.headers['x-checksum'];
        
        final filePath = p.join(downloadsDir, fileName);
        final file = File(filePath);
        await file.parent.create(recursive: true);
        
        final sink = file.openWrite();
        int bytesReceived = 0;
        
        await for (final chunk in req.read()) {
          sink.add(chunk);
          bytesReceived += chunk.length;
          _onProgress?.call(transferId, bytesReceived, fileSize);
        }
        
        await sink.close();

        // 1. Enter verifying phase
        _onVerifying?.call(transferId);
        
        // 2. Verify checksum if provided
        if (checksum != null && checksum.isNotEmpty) {
          final calculatedHash = (await sha256.bind(file.openRead()).first).toString();
          if (calculatedHash != checksum) {
            await file.delete();
            _onError?.call(transferId, 'Checksum mismatch - file corrupted');
            return Response.internalServerError(body: 'Checksum mismatch');
          }
        }
        
        // Smooth verification transition so user sees integrity verified
        await Future.delayed(const Duration(milliseconds: 300));
        await NetworkCheckService.scanMediaFile(filePath);
        _onComplete?.call(transferId, filePath);
        return Response.ok(jsonEncode({'success': true, 'savedPath': filePath}));
      } catch (e) {
        _onError?.call(transferId, e.toString());
        return Response.internalServerError(body: e.toString());
      }
    });

    final handler = Pipeline()
        .addMiddleware(logRequests())
        .addHandler(router.call);

    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, kTransferPort);
  }

  /// Send a file to target device
  Future<void> sendFile({
    required String filePath,
    required String targetIp,
    required String senderName,
    required TransferModel model,
    required Function(int, int) onProgress,
    Function()? onVerifying,
    required Function(String) onComplete,
    required Function(String) onError,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      onError('File not found: $filePath');
      return;
    }

    if (targetIp.trim().isEmpty || targetIp == 'My Device' || targetIp == 'Target Device') {
      onError('Target device IP is invalid. Please select or scan a receiver.');
      return;
    }
    
    final fileSize = await file.length();
    // For files under 50MB, precalculate checksum for end-to-end verification
    String checksum = '';
    if (fileSize > 0 && fileSize < 50 * 1024 * 1024) {
      try {
        final digest = await sha256.bind(file.openRead()).first;
        checksum = digest.toString();
      } catch (_) {}
    }
    final fileName = p.basename(filePath);
    
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    
    try {
      // 1. Handshake & Transfer Init
      final initReq = await client.post(targetIp, kTransferPort, '/transfer/init');
      initReq.headers.contentType = ContentType.json;
      initReq.write(jsonEncode({
        'fileName': fileName,
        'fileSize': fileSize,
        'mimeType': _getMimeType(fileName),
        'checksum': checksum,
        'senderName': senderName,
      }));
      
      final initRes = await initReq.close();
      final initBody = await initRes.transform(utf8.decoder).join();
      final initData = jsonDecode(initBody) as Map<String, dynamic>;
      
      if (initData['accepted'] != true) {
        onError('Transfer rejected by receiver');
        return;
      }
      
      final transferId = initData['transferId'] as String;
      
      // 2. Upload file directly via Stream (zero memory buffering)
      final uploadReq = await client.post(targetIp, kTransferPort, '/transfer/$transferId/upload');
      uploadReq.headers.set('x-file-name', fileName);
      uploadReq.headers.set('x-file-size', fileSize.toString());
      uploadReq.headers.set('x-checksum', checksum);
      uploadReq.headers.contentType = ContentType.binary;
      uploadReq.contentLength = fileSize;
      
      int bytesSent = 0;
      await for (final chunk in file.openRead()) {
        uploadReq.add(chunk);
        bytesSent += chunk.length;
        onProgress(bytesSent, fileSize);
      }
      
      final uploadRes = await uploadReq.close();
      if (uploadRes.statusCode == 200) {
        // 3. Verifying phase
        onVerifying?.call();
        await Future.delayed(const Duration(milliseconds: 300));
        onComplete(transferId);
      } else {
        onError('Upload rejected by receiver (HTTP ${uploadRes.statusCode})');
      }
    } catch (e) {
      if (e is SocketException) {
        onError('Cannot connect to receiver at $targetIp:$kTransferPort. Ensure both devices are on the same Wi-Fi or Hotspot and the receiver is on the Receive screen.');
      } else {
        onError('Transfer failed: $e');
      }
    } finally {
      client.close();
    }
  }
  
  /// Send multiple files with aggregate batch progress
  Future<void> sendFiles({
    required List<String> filePaths,
    required String targetIp,
    required String senderName,
    required Function(String, int, int) onFileProgress,
    Function(String)? onFileVerifying,
    required Function(String) onFileComplete,
    required Function(String, String) onFileError,
    required Function() onAllComplete,
  }) async {
    int totalBatchBytes = 0;
    for (final fp in filePaths) {
      final f = File(fp);
      if (await f.exists()) {
        totalBatchBytes += await f.length();
      }
    }

    int accumulatedBytes = 0;
    bool hasFailed = false;

    for (int i = 0; i < filePaths.length; i++) {
      final filePath = filePaths[i];
      final fileName = p.basename(filePath);
      final file = File(filePath);
      final fileSize = await file.exists() ? await file.length() : 0;
      
      final model = TransferModel(
        id: const Uuid().v4(),
        fileName: fileName,
        fileSize: fileSize,
        mimeType: _getMimeType(fileName),
        senderName: senderName,
        status: TransferStatus.inProgress,
        createdAt: DateTime.now(),
        direction: TransferDirection.sending,
        filePath: filePath,
      );
      
      await sendFile(
        filePath: filePath,
        targetIp: targetIp,
        senderName: senderName,
        model: model,
        onProgress: (sent, total) {
          final currentBatchSent = accumulatedBytes + sent;
          onFileProgress(fileName, currentBatchSent, totalBatchBytes > 0 ? totalBatchBytes : total);
        },
        onVerifying: () => onFileVerifying?.call(fileName),
        onComplete: (id) {
          accumulatedBytes += fileSize;
          onFileComplete(fileName);
        },
        onError: (err) {
          hasFailed = true;
          onFileError(fileName, err);
        },
      );

      if (hasFailed) break;
    }

    if (!hasFailed) {
      onAllComplete();
    }
  }

  Future<String> _getDownloadPath() async {
    return StorageService.getDropXDirectoryPath();
  }

  String _getMimeType(String fileName) {
    final ext = p.extension(fileName).toLowerCase();
    const mimeMap = {
      '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg',
      '.png': 'image/png', '.gif': 'image/gif',
      '.webp': 'image/webp', '.heic': 'image/heic',
      '.mp4': 'video/mp4', '.mkv': 'video/x-matroska',
      '.avi': 'video/x-msvideo', '.mov': 'video/quicktime',
      '.mp3': 'audio/mpeg', '.wav': 'audio/wav',
      '.flac': 'audio/flac', '.aac': 'audio/aac',
      '.pdf': 'application/pdf',
      '.doc': 'application/msword',
      '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      '.zip': 'application/zip', '.rar': 'application/x-rar-compressed',
      '.apk': 'application/vnd.android.package-archive',
      '.exe': 'application/x-msdownload',
    };
    return mimeMap[ext] ?? 'application/octet-stream';
  }

  Future<void> stopServer() async {
    await _server?.close(force: true);
    _server = null;
  }

  void dispose() {
    stopServer();
    _eventController.close();
  }
}

// ─── Discovery Service ──────────────────────────────────────────────────────

class DiscoveryService {
  RawDatagramSocket? _socket;
  Timer? _broadcastTimer;
  Timer? _probeTimer;
  final StreamController<DeviceModel> _deviceController = 
      StreamController<DeviceModel>.broadcast();
  
  Stream<DeviceModel> get discoveredDevices => _deviceController.stream;
  
  String _deviceName = 'Unknown Device';
  String _deviceId = const Uuid().v4();

  Future<void> startBroadcasting({
    required String deviceName,
    required String deviceId,
  }) async {
    _deviceName = deviceName;
    _deviceId = deviceId;

    // Acquire Android MulticastLock so WiFi chip does not drop incoming UDP
    await NetworkCheckService.acquireMulticastLock();
    
    try {
      _socket ??= await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        kDiscoveryPort,
        reuseAddress: true,
        reusePort: true,
      );
      _socket!.broadcastEnabled = true;
    } catch (e) {
      // Fallback without reusePort if OS does not support it
      try {
        _socket ??= await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          kDiscoveryPort,
          reuseAddress: true,
        );
        _socket!.broadcastEnabled = true;
      } catch (_) {}
    }

    if (_socket != null) {
      // Listen for UDP broadcast packets
      _socket!.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = _socket?.receive();
          if (datagram != null) {
            try {
              final message = utf8.decode(datagram.data);
              final data = jsonDecode(message) as Map<String, dynamic>;
              
              if (data['app'] == kAppId && data['deviceId'] != _deviceId) {
                final device = DeviceModel(
                  id: data['deviceId'] as String,
                  name: data['deviceName'] as String,
                  ip: datagram.address.address,
                  platform: data['platform'] as String? ?? 'Unknown',
                  lastSeen: DateTime.now(),
                );
                _deviceController.add(device);

                // If this was an initial ping, immediately reply directly via unicast
                if (data['type'] == 'ping') {
                  _sendDirectReply(datagram.address);
                }
              }
            } catch (_) {}
          }
        }
      });
      
      // Broadcast presence every 2 seconds via UDP
      _broadcastTimer?.cancel();
      _broadcastTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _broadcast();
      });
      _broadcast();
    }

    // Active TCP Gateway & Subnet Probing:
    // Guarantees discovery across Android SoftAP hotspots and routers where UDP broadcast is blocked
    _probeTimer?.cancel();
    _probeTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      probeGatewayAndSubnet();
    });
    probeGatewayAndSubnet();
  }

  HttpClient? _probeClient;

  /// Probe default gateway and common hotspot IP ranges directly over HTTP
  Future<void> probeGatewayAndSubnet() async {
    final targets = <String>{};

    // 1. The Wi-Fi / Hotspot DHCP Gateway IP
    final gw = await NetworkCheckService.getGatewayIp();
    if (gw != null && gw.isNotEmpty) {
      targets.add(gw);
    }

    // 2. Standard Mobile Hotspot Host IPs across Android, Windows, and iOS
    targets.add('192.168.43.1');  // Standard Android Hotspot Host
    targets.add('192.168.137.1'); // Windows PC Mobile Hotspot Host
    targets.add('192.168.49.1');  // Wi-Fi Direct Host
    targets.add('192.168.50.1');  // MIUI / HyperOS Hotspot Host
    targets.add('172.20.10.1');   // iOS Hotspot Host

    // 3. Subnet neighbors (.1 and immediate connected client pool)
    final myIp = await NetworkCheckService.getValidLocalIp();
    if (myIp != null) {
      final parts = myIp.split('.');
      if (parts.length == 4) {
        final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
        targets.add('$prefix.1');
        final lastOctet = int.tryParse(parts[3]) ?? 0;
        if (lastOctet == 1) {
          // If this device is the AP host, probe immediate connected clients (.2 to .10)
          for (int i = 2; i <= 10; i++) {
            targets.add('$prefix.$i');
          }
        }
      }
    }

    _probeClient ??= HttpClient()..connectionTimeout = const Duration(milliseconds: 2000);
    for (final ip in targets) {
      if (ip == myIp) continue;
      _probeIp(_probeClient!, ip);
    }
  }

  Future<void> _probeIp(HttpClient client, String ip) async {
    try {
      final req = await client.getUrl(Uri.parse('http://$ip:$kTransferPort/ping'));
      final res = await req.close();
      if (res.statusCode == 200) {
        final body = await res.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        if (data['app'] == kAppId && data['deviceId'] != _deviceId) {
          final device = DeviceModel(
            id: data['deviceId'] as String? ?? ip,
            name: data['deviceName'] as String? ?? 'DropX Device',
            ip: ip,
            platform: data['platform'] as String? ?? 'Device',
            lastSeen: DateTime.now(),
          );
          _deviceController.add(device);
        }
      }
    } catch (_) {}
  }

  void _sendDirectReply(InternetAddress targetAddress) {
    if (_socket == null) return;
    try {
      final message = jsonEncode({
        'app': kAppId,
        'type': 'reply',
        'deviceId': _deviceId,
        'deviceName': _deviceName,
        'platform': Platform.operatingSystem,
        'port': kTransferPort,
      });
      final data = utf8.encode(message);
      _socket!.send(data, targetAddress, kDiscoveryPort);
    } catch (_) {}
  }

  Future<void> _broadcast() async {
    if (_socket == null) return;
    
    final message = jsonEncode({
      'app': kAppId,
      'type': 'ping',
      'deviceId': _deviceId,
      'deviceName': _deviceName,
      'platform': Platform.operatingSystem,
      'port': kTransferPort,
    });
    
    final data = utf8.encode(message);

    // Send to global broadcast AND all local subnet broadcast addresses (e.g. 192.168.43.255)
    final targets = await NetworkCheckService.getBroadcastAddresses();
    for (final addr in targets) {
      try {
        _socket?.send(data, addr, kDiscoveryPort);
      } catch (_) {}
    }
  }

  void stopBroadcasting() {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _probeTimer?.cancel();
    _probeTimer = null;
    _probeClient?.close(force: true);
    _probeClient = null;
    _socket?.close();
    _socket = null;
    NetworkCheckService.releaseMulticastLock();
  }

  void dispose() {
    stopBroadcasting();
    _deviceController.close();
  }
}

// ─── State Notifiers ────────────────────────────────────────────────────────

class ActiveTransfersNotifier extends StateNotifier<List<TransferModel>> {
  ActiveTransfersNotifier() : super([]);
  DateTime? _lastProgressTime;
  int _lastBytes = 0;

  void add(TransferModel transfer) {
    state = [...state, transfer];
  }

  void update(String id, TransferModel updated) {
    state = state.map((t) => t.id == id ? updated : t).toList();
  }

  void updateProgress(String id, int bytesTransferred, int totalBytes) {
    final progress = totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;
    
    final now = DateTime.now();
    double currentSpeed = 0.0;
    if (_lastProgressTime != null) {
      final elapsedMs = now.difference(_lastProgressTime!).inMilliseconds;
      if (elapsedMs >= 200) {
        final deltaBytes = bytesTransferred - _lastBytes;
        if (deltaBytes > 0) {
          currentSpeed = (deltaBytes / (elapsedMs / 1000.0)) / (1024 * 1024);
        }
        _lastProgressTime = now;
        _lastBytes = bytesTransferred;
      }
    } else {
      _lastProgressTime = now;
      _lastBytes = bytesTransferred;
    }

    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(
          progress: progress,
          bytesTransferred: bytesTransferred,
          speed: currentSpeed > 0 ? currentSpeed : t.speed,
          status: TransferStatus.inProgress,
        );
      }
      return t;
    }).toList();
  }

  void setVerifying(String id) {
    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(
          status: TransferStatus.verifying,
          progress: 1.0,
        );
      }
      return t;
    }).toList();
  }

  void complete(String id, String savedPath) {
    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(
          status: TransferStatus.completed,
          progress: 1.0,
          filePath: savedPath,
          completedAt: DateTime.now(),
        );
      }
      return t;
    }).toList();
  }

  void fail(String id, String error) {
    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(
          status: TransferStatus.failed,
          errorMessage: error,
          completedAt: DateTime.now(),
        );
      }
      return t;
    }).toList();
  }

  void cancel(String id) {
    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(status: TransferStatus.cancelled);
      }
      return t;
    }).toList();
  }

  void remove(String id) {
    state = state.where((t) => t.id != id).toList();
  }
}

class DiscoveredDevicesNotifier extends StateNotifier<List<DeviceModel>> {
  DiscoveredDevicesNotifier() : super([]);
  Timer? _cleanupTimer;

  void addOrUpdate(DeviceModel device) {
    final existing = state.any((d) => d.id == device.id);
    if (existing) {
      state = state.map((d) => d.id == device.id ? device : d).toList();
    } else {
      state = [...state, device];
    }
  }

  void startCleanup() {
    _cleanupTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      final now = DateTime.now();
      state = state.where((d) {
        return now.difference(d.lastSeen).inSeconds < 15;
      }).toList();
    });
  }

  void remove(String id) {
    state = state.where((d) => d.id != id).toList();
  }

  void clear() {
    state = [];
  }

  @override
  void dispose() {
    _cleanupTimer?.cancel();
    super.dispose();
  }
}

// ─── Events ─────────────────────────────────────────────────────────────────

abstract class TransferEvent {}

class TransferStartedEvent extends TransferEvent {
  final TransferModel model;
  TransferStartedEvent(this.model);
}

class TransferProgressEvent extends TransferEvent {
  final String id;
  final int bytesTransferred;
  final int totalBytes;
  TransferProgressEvent(this.id, this.bytesTransferred, this.totalBytes);
}

class TransferCompletedEvent extends TransferEvent {
  final String id;
  final String savedPath;
  TransferCompletedEvent(this.id, this.savedPath);
}

class TransferFailedEvent extends TransferEvent {
  final String id;
  final String error;
  TransferFailedEvent(this.id, this.error);
}
