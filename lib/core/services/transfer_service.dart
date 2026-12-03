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
import 'package:wakelock_plus/wakelock_plus.dart';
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
  Function(String, int, TransferStatus)? _onBatchItemStatus;
  Function(String, int, String, int)? _onCurrentFileChanged;
  Function(String)? _onBatchCancelled;

  // Batch & per-file skip/cancel tracking
  final Set<String> _cancelledBatches = {};
  final Map<String, Set<int>> _cancelledFileIndices = {};
  final Map<String, String> _batchToTransferId = {};
  final Map<String, int> _batchTotalBytes = {};
  final Map<String, int> _batchCompletedBytes = {};
  final Map<String, List<TransferQueueItem>> _receiverBatchItems = {};
  final Map<String, String> _transferToBatchId = {};

  HttpClient? _activeUploadClient;
  String? _activeUploadBatchId;
  int? _activeUploadIndex;
  String? _activeTargetIp;

  /// Skip or cancel a single file in a batch without stopping the rest of the chain
  Future<void> skipOrCancelFile({
    required String batchId,
    required int fileIndex,
    required bool isSender,
    ActiveTransfersNotifier? notifier,
    String? transferId,
  }) async {
    _cancelledFileIndices.putIfAbsent(batchId, () => <int>{}).add(fileIndex);
    if (transferId != null) {
      notifier?.updateBatchItemStatus(transferId, fileIndex, TransferStatus.cancelled);
    }
    if (isSender && _activeUploadBatchId == batchId && _activeUploadIndex == fileIndex) {
      _activeUploadClient?.close(force: true);
    }
  }

  /// Cancel the entire transfer batch on either Sender or Receiver
  Future<void> cancelBatchTransfer({
    required String batchId,
    required bool isSender,
    ActiveTransfersNotifier? notifier,
    String? transferId,
  }) async {
    _cancelledBatches.add(batchId);
    if (transferId != null) {
      notifier?.cancel(transferId);
    }
    if (isSender) {
      _activeUploadClient?.close(force: true);
      final targetIp = _activeTargetIp;
      if (targetIp != null && targetIp.isNotEmpty) {
        try {
          final c = HttpClient()..connectionTimeout = const Duration(seconds: 3);
          final req = await c.post(targetIp, kTransferPort, '/transfer/batch/$batchId/cancel');
          await req.close();
          c.close(force: true);
        } catch (_) {}
      }
    }
  }

  bool get isRunning => _server != null;
  
  final StreamController<TransferEvent> _eventController = 
      StreamController<TransferEvent>.broadcast();
  final StreamController<DeviceModel> _pairedDeviceController =
      StreamController<DeviceModel>.broadcast();
  
  Stream<TransferEvent> get events => _eventController.stream;
  Stream<DeviceModel> get pairedDevices => _pairedDeviceController.stream;

  /// Start HTTP server to receive files (or update listener callbacks if already running)
  Future<void> startServer({
    String? deviceName,
    String? deviceId,
    required Function(TransferModel) onTransferStarted,
    required Function(String, int, int) onProgress,
    Function(String)? onVerifying,
    required Function(String, String) onComplete,
    required Function(String, String) onError,
    Function(String, int, TransferStatus)? onBatchItemStatus,
    Function(String, int, String, int)? onCurrentFileChanged,
    Function(String)? onBatchCancelled,
  }) async {
    if (deviceName != null) _serverDeviceName = deviceName;
    if (deviceId != null) _serverDeviceId = deviceId;
    _onTransferStarted = onTransferStarted;
    _onProgress = onProgress;
    _onVerifying = onVerifying;
    _onComplete = onComplete;
    _onError = onError;
    _onBatchItemStatus = onBatchItemStatus;
    _onCurrentFileChanged = onCurrentFileChanged;
    _onBatchCancelled = onBatchCancelled;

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

    // Client registration / QR pairing endpoint
    router.post('/announce', (Request req) async {
      try {
        final body = await req.readAsString();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final connInfo = req.context['shelf.io.connection_info'] as HttpConnectionInfo?;
        final remoteIp = connInfo?.remoteAddress.address;
        final bodyIp = (data['ip'] as String?)?.trim();
        // Prefer actual TCP peer address if available so cellular IPs in body never break local routing
        final ip = (remoteIp != null && remoteIp.isNotEmpty && remoteIp != '127.0.0.1')
            ? remoteIp
            : bodyIp;
        final remoteId = data['deviceId'] as String?;
        if (ip != null && ip.isNotEmpty && remoteId != _serverDeviceId) {
          _pairedDeviceController.add(DeviceModel(
            id: remoteId ?? ip,
            name: data['deviceName'] as String? ?? 'DropX Device',
            ip: ip,
            platform: data['platform'] as String? ?? 'Device',
            lastSeen: DateTime.now(),
          ));
        }
        return Response.ok(
          jsonEncode({
            'status': 'acknowledged',
            'deviceId': _serverDeviceId,
            'deviceName': _serverDeviceName,
          }),
          headers: {'Content-Type': 'application/json'},
        );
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
    
    // Batch overall cancel endpoint (called when sender cancels entire batch)
    router.post('/transfer/batch/<batchId>/cancel', (Request req, String batchId) async {
      _cancelledBatches.add(batchId);
      final tid = _batchToTransferId[batchId];
      if (tid != null) {
        _onBatchCancelled?.call(tid);
      }
      return Response.ok(
        jsonEncode({'cancelled': true}),
        headers: {'Content-Type': 'application/json'},
      );
    });

    // File info endpoint (metadata + batch manifest + storage capacity check)
    router.post('/transfer/init', (Request req) async {
      try {
        final body = await req.readAsString();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final fileName = data['fileName'] as String;
        final fileSize = (data['fileSize'] as num).toInt();
        final batchId = data['batchId'] as String?;
        final fileIndex = (data['fileIndex'] as num?)?.toInt() ?? 0;
        final rawBatchFiles = data['batchFiles'] as List<dynamic>?;

        if (batchId != null && _cancelledBatches.contains(batchId)) {
          return Response(
            410,
            body: jsonEncode({
              'accepted': false,
              'error': 'batch_cancelled',
              'message': 'Transfer cancelled by receiver',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        if (batchId != null && (_cancelledFileIndices[batchId]?.contains(fileIndex) ?? false)) {
          return Response(
            499,
            body: jsonEncode({
              'accepted': false,
              'error': 'skipped_by_receiver',
              'message': 'File skipped by receiver',
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }

        final bool isExistingBatch = batchId != null && _batchToTransferId.containsKey(batchId);
        final transferId = isExistingBatch ? _batchToTransferId[batchId]! : _uuid.v4();

        List<TransferQueueItem> batchItems = [];
        int totalBatchBytes = fileSize;
        if (rawBatchFiles != null && rawBatchFiles.isNotEmpty) {
          totalBatchBytes = 0;
          for (final item in rawBatchFiles) {
            final m = item as Map<String, dynamic>;
            final idx = (m['index'] as num?)?.toInt() ?? 0;
            final sz = (m['fileSize'] as num?)?.toInt() ?? 0;
            totalBatchBytes += sz;
            batchItems.add(TransferQueueItem(
              index: idx,
              fileName: m['fileName'] as String? ?? '',
              fileSize: sz,
              status: idx == fileIndex ? TransferStatus.inProgress : TransferStatus.pending,
            ));
          }
        }

        if (batchId != null && !isExistingBatch) {
          _batchToTransferId[batchId] = transferId;
          _transferToBatchId[transferId] = batchId;
          _batchTotalBytes[batchId] = totalBatchBytes > 0 ? totalBatchBytes : fileSize;
          _batchCompletedBytes[batchId] = 0;
          _receiverBatchItems[batchId] = batchItems;
        }

        final model = TransferModel(
          id: transferId,
          fileName: fileName,
          fileSize: totalBatchBytes > 0 ? totalBatchBytes : fileSize,
          mimeType: data['mimeType'] as String? ?? 'application/octet-stream',
          checksum: data['checksum'] as String?,
          senderName: data['senderName'] as String? ?? 'Unknown',
          status: TransferStatus.inProgress,
          createdAt: DateTime.now(),
          direction: TransferDirection.receiving,
          batchId: batchId,
          batchItems: batchItems,
        );

        // Verify receiving device has enough free storage space
        final downloadsDir = await _getDownloadPath();
        final availableBytes = await StorageService.getAvailableStorageBytes(downloadsDir);
        const safetyMarginBytes = 5 * 1024 * 1024; // 5 MB safety buffer
        if (availableBytes >= 0 && fileSize > 0 && (fileSize + safetyMarginBytes) > availableBytes) {
          final msg =
              'Not enough storage space on receiving device (Need ${StorageService.formatBytes(fileSize)}, Available ${StorageService.formatBytes(availableBytes)})';
          if (!isExistingBatch) {
            _onTransferStarted?.call(model);
          }
          _onError?.call(transferId, msg);
          return Response(
            507,
            body: jsonEncode({
              'accepted': false,
              'error': 'insufficient_storage',
              'message': msg,
            }),
            headers: {'Content-Type': 'application/json'},
          );
        }
        
        try {
          if (!isExistingBatch) {
            _onTransferStarted?.call(model);
          } else {
            _onCurrentFileChanged?.call(transferId, fileIndex, fileName, _batchTotalBytes[batchId] ?? fileSize);
            _onBatchItemStatus?.call(transferId, fileIndex, TransferStatus.inProgress);
          }
        } catch (_) {}
        
        return Response.ok(
          jsonEncode({'transferId': transferId, 'accepted': true}),
          headers: {'Content-Type': 'application/json'},
        );
      } catch (e) {
        return Response.internalServerError(
          body: jsonEncode({'accepted': false, 'message': e.toString()}),
          headers: {'Content-Type': 'application/json'},
        );
      }
    });
    
    // File upload endpoint (high-speed buffered disk write + throttled UI progress)
    router.post('/transfer/<transferId>/upload', (Request req, String transferId) async {
      IOSink? sink;
      File? file;
      final batchId = req.headers['x-batch-id'] ?? _transferToBatchId[transferId];
      final fileIndex = int.tryParse(req.headers['x-file-index'] ?? '0') ?? 0;

      try {
        final downloadsDir = await _getDownloadPath();
        final fileName = req.headers['x-file-name'] ?? 'received_file';
        final fileSize = int.tryParse(req.headers['x-file-size'] ?? '0') ?? 0;
        final checksum = req.headers['x-checksum'];
        
        final filePath = p.join(downloadsDir, fileName);
        file = File(filePath);
        await file.parent.create(recursive: true);
        
        final activeSink = file.openWrite();
        sink = activeSink;
        int bytesReceived = 0;
        int lastProgressMs = 0;
        const int progressIntervalMs = 200; // Smooth ~5 UI updates/sec
        final int priorBatchBytes = batchId != null ? (_batchCompletedBytes[batchId] ?? 0) : 0;
        final int totalBatchSize = batchId != null ? (_batchTotalBytes[batchId] ?? fileSize) : fileSize;
        
        await for (final chunk in req.read()) {
          if (batchId != null && _cancelledBatches.contains(batchId)) {
            await activeSink.close();
            sink = null;
            if (await file.exists()) await file.delete();
            _onBatchCancelled?.call(transferId);
            return Response(
              410,
              body: jsonEncode({'error': 'batch_cancelled', 'message': 'Transfer cancelled by receiver'}),
              headers: {'Content-Type': 'application/json'},
            );
          }

          if (batchId != null && (_cancelledFileIndices[batchId]?.contains(fileIndex) ?? false)) {
            await activeSink.close();
            sink = null;
            if (await file.exists()) await file.delete();
            _onBatchItemStatus?.call(transferId, fileIndex, TransferStatus.cancelled);
            return Response(
              499,
              body: jsonEncode({'error': 'skipped_by_receiver', 'message': 'File skipped by receiver'}),
              headers: {'Content-Type': 'application/json'},
            );
          }

          activeSink.add(chunk);
          bytesReceived += chunk.length;

          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastProgressMs >= progressIntervalMs ||
              (fileSize > 0 && bytesReceived >= fileSize)) {
            lastProgressMs = nowMs;
            _onProgress?.call(transferId, priorBatchBytes + bytesReceived, totalBatchSize > 0 ? totalBatchSize : fileSize);
          }
        }
        
        await activeSink.flush();
        await activeSink.close();
        sink = null;

        // Verify checksum if provided
        if (checksum != null && checksum.isNotEmpty) {
          final calculatedHash = (await sha256.bind(file.openRead()).first).toString();
          if (calculatedHash != checksum) {
            await file.delete();
            _onBatchItemStatus?.call(transferId, fileIndex, TransferStatus.failed);
            _onError?.call(transferId, 'Checksum mismatch - file corrupted');
            return Response.internalServerError(body: 'Checksum mismatch');
          }
        }
        
        await NetworkCheckService.scanMediaFile(filePath);

        if (batchId != null) {
          _batchCompletedBytes[batchId] = priorBatchBytes + fileSize;
          final items = _receiverBatchItems[batchId];
          if (items != null && fileIndex < items.length) {
            items[fileIndex] = items[fileIndex].copyWith(status: TransferStatus.completed);
          }
          _onBatchItemStatus?.call(transferId, fileIndex, TransferStatus.completed);

          final bool hasMorePending = items != null &&
              items.any((it) =>
                  it.index > fileIndex &&
                  !(_cancelledFileIndices[batchId]?.contains(it.index) ?? false));
          if (!hasMorePending) {
            _onVerifying?.call(transferId);
            _onComplete?.call(transferId, filePath);
          }
        } else {
          _onVerifying?.call(transferId);
          _onComplete?.call(transferId, filePath);
        }

        return Response.ok(jsonEncode({'success': true, 'savedPath': filePath}));
      } on FileSystemException catch (e) {
        try { await sink?.close(); } catch (_) {}
        try { if (file != null && await file.exists()) await file.delete(); } catch (_) {}
        final code = e.osError?.errorCode;
        // 28 = ENOSPC (Linux/Android), 112 = ERROR_DISK_FULL (Windows)
        if (code == 28 || code == 112) {
          const msg = 'Not enough storage space on receiving device!';
          _onError?.call(transferId, msg);
          return Response(
            507,
            body: jsonEncode({'error': 'insufficient_storage', 'message': msg}),
            headers: {'Content-Type': 'application/json'},
          );
        }
        _onError?.call(transferId, e.toString());
        return Response.internalServerError(body: e.toString());
      } catch (e) {
        try { await sink?.close(); } catch (_) {}
        _onError?.call(transferId, e.toString());
        return Response.internalServerError(body: e.toString());
      }
    });

    final handler = const Pipeline().addHandler(router.call);

    _server = await shelf_io.serve(handler, InternetAddress.anyIPv4, kTransferPort);
  }

  /// Send a single file to target device.
  /// Returns 'completed', 'skipped', 'batch_cancelled', or 'error'.
  Future<String> sendFile({
    required String filePath,
    required String targetIp,
    required String senderName,
    required TransferModel model,
    String? batchId,
    int fileIndex = 0,
    List<Map<String, dynamic>>? batchFiles,
    required Function(int, int) onProgress,
    Function()? onVerifying,
    required Function(String) onComplete,
    required Function(String) onError,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      onError('File not found: $filePath');
      return 'error';
    }

    if (targetIp.trim().isEmpty || targetIp == 'My Device' || targetIp == 'Target Device') {
      onError('Target device IP is invalid. Please select or scan a receiver.');
      return 'error';
    }
    
    final fileSize = await file.length();
    // For files under 20MB, precalculate checksum for end-to-end verification
    String checksum = '';
    if (fileSize > 0 && fileSize < 20 * 1024 * 1024) {
      try {
        final digest = await sha256.bind(file.openRead()).first;
        checksum = digest.toString();
      } catch (_) {}
    }
    final fileName = p.basename(filePath);
    
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(minutes: 10);

    _activeUploadClient = client;
    _activeUploadBatchId = batchId;
    _activeUploadIndex = fileIndex;
    _activeTargetIp = targetIp;

    int bytesSent = 0;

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
        if (batchId != null) 'batchId': batchId,
        'fileIndex': fileIndex,
        if (batchFiles != null) 'batchFiles': batchFiles,
      }));
      
      final initRes = await initReq.close();
      final initBody = await initRes.transform(utf8.decoder).join();
      final initData = jsonDecode(initBody) as Map<String, dynamic>;

      if (initRes.statusCode == 410 || initData['error'] == 'batch_cancelled') {
        return 'batch_cancelled';
      }

      if (initRes.statusCode == 499 || initData['error'] == 'skipped_by_receiver') {
        return 'skipped';
      }

      if (initRes.statusCode == 507 || initData['error'] == 'insufficient_storage') {
        onError(initData['message'] as String? ?? 'Not enough storage space on receiving device!');
        return 'error';
      }
      
      if (initData['accepted'] != true) {
        onError(initData['message'] as String? ?? 'Transfer rejected by receiver');
        return 'error';
      }
      
      final transferId = initData['transferId'] as String;
      
      // 2. Upload file via backpressure-aware addStream (zero RAM bloat, steady throughput)
      final uploadReq = await client.post(targetIp, kTransferPort, '/transfer/$transferId/upload');
      uploadReq.headers.set('x-file-name', fileName);
      uploadReq.headers.set('x-file-size', fileSize.toString());
      uploadReq.headers.set('x-checksum', checksum);
      if (batchId != null) uploadReq.headers.set('x-batch-id', batchId);
      uploadReq.headers.set('x-file-index', fileIndex.toString());
      uploadReq.headers.contentType = ContentType.binary;
      uploadReq.contentLength = fileSize;
      uploadReq.bufferOutput = false;
      
      int lastProgressMs = 0;
      const int progressIntervalMs = 200;

      final trackedStream = file.openRead().transform(
        StreamTransformer<List<int>, List<int>>.fromHandlers(
          handleData: (chunk, sink) {
            sink.add(chunk);
            bytesSent += chunk.length;
            final nowMs = DateTime.now().millisecondsSinceEpoch;
            if (nowMs - lastProgressMs >= progressIntervalMs ||
                (fileSize > 0 && bytesSent >= fileSize)) {
              lastProgressMs = nowMs;
              onProgress(bytesSent, fileSize);
            }
          },
        ),
      );

      await uploadReq.addStream(trackedStream);
      
      final uploadRes = await uploadReq.close();
      if (uploadRes.statusCode == 200) {
        onVerifying?.call();
        await Future.delayed(const Duration(milliseconds: 150));
        onComplete(transferId);
        return 'completed';
      } else if (uploadRes.statusCode == 410) {
        return 'batch_cancelled';
      } else if (uploadRes.statusCode == 499) {
        return 'skipped';
      } else if (uploadRes.statusCode == 507) {
        onError('Not enough storage space on receiving device!');
        return 'error';
      } else {
        onError('Upload rejected by receiver (HTTP ${uploadRes.statusCode})');
        return 'error';
      }
    } catch (e) {
      if (batchId != null && _cancelledBatches.contains(batchId)) {
        return 'batch_cancelled';
      }
      if (batchId != null && (_cancelledFileIndices[batchId]?.contains(fileIndex) ?? false)) {
        return 'skipped';
      }
      if (e is SocketException) {
        if (bytesSent > 0) {
          final pct = fileSize > 0 ? ((bytesSent / fileSize) * 100).toStringAsFixed(0) : '0';
          onError('Connection dropped at $pct%: ${e.message}');
        } else {
          onError('Cannot connect to receiver at $targetIp:$kTransferPort. Ensure both devices are on the same Wi-Fi or Hotspot and the receiver is on the Receive screen.');
        }
      } else {
        onError('Transfer failed: $e');
      }
      return 'error';
    } finally {
      if (_activeUploadClient == client) {
        _activeUploadClient = null;
        _activeUploadBatchId = null;
        _activeUploadIndex = null;
      }
      client.close(force: true);
    }
  }
  
  /// Send multiple files with aggregate batch progress, per-file skip, and overall cancel
  Future<void> sendFiles({
    required List<String> filePaths,
    required String targetIp,
    required String senderName,
    String? batchId,
    Function(int index, String fileName, int fileSize)? onCurrentFileChanged,
    Function(int index, TransferStatus status)? onBatchItemStatus,
    Function()? onBatchCancelled,
    required Function(String, int, int) onFileProgress,
    Function(String)? onFileVerifying,
    required Function(String) onFileComplete,
    required Function(String, String) onFileError,
    required Function() onAllComplete,
  }) async {
    final effectiveBatchId = batchId ?? _uuid.v4();
    try {
      await WakelockPlus.enable();
    } catch (_) {}

    try {
      int totalBatchBytes = 0;
      final List<Map<String, dynamic>> batchManifest = [];
      for (int i = 0; i < filePaths.length; i++) {
        final fp = filePaths[i];
        final f = File(fp);
        final sz = await f.exists() ? await f.length() : 0;
        totalBatchBytes += sz;
        batchManifest.add({
          'index': i,
          'fileName': p.basename(fp),
          'fileSize': sz,
        });
      }

      int accumulatedBytes = 0;
      bool hasFailed = false;
      bool wasBatchCancelled = false;

      for (int i = 0; i < filePaths.length; i++) {
        if (_cancelledBatches.contains(effectiveBatchId)) {
          wasBatchCancelled = true;
          break;
        }
        if (_cancelledFileIndices[effectiveBatchId]?.contains(i) ?? false) {
          onBatchItemStatus?.call(i, TransferStatus.cancelled);
          accumulatedBytes += (batchManifest[i]['fileSize'] as int);
          continue;
        }

        final filePath = filePaths[i];
        final fileName = p.basename(filePath);
        final fileSize = batchManifest[i]['fileSize'] as int;

        onCurrentFileChanged?.call(i, fileName, totalBatchBytes > 0 ? totalBatchBytes : fileSize);
        onBatchItemStatus?.call(i, TransferStatus.inProgress);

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
          batchId: effectiveBatchId,
        );

        final result = await sendFile(
          filePath: filePath,
          targetIp: targetIp,
          senderName: senderName,
          model: model,
          batchId: effectiveBatchId,
          fileIndex: i,
          batchFiles: i == 0 ? batchManifest : null,
          onProgress: (sent, total) {
            final currentBatchSent = accumulatedBytes + sent;
            onFileProgress(fileName, currentBatchSent, totalBatchBytes > 0 ? totalBatchBytes : total);
          },
          onVerifying: () => onFileVerifying?.call(fileName),
          onComplete: (id) {
            accumulatedBytes += fileSize;
            onBatchItemStatus?.call(i, TransferStatus.completed);
            onFileComplete(fileName);
          },
          onError: (err) {
            hasFailed = true;
            onBatchItemStatus?.call(i, TransferStatus.failed);
            onFileError(fileName, err);
          },
        );

        if (result == 'batch_cancelled') {
          wasBatchCancelled = true;
          break;
        } else if (result == 'skipped') {
          accumulatedBytes += fileSize;
          onBatchItemStatus?.call(i, TransferStatus.cancelled);
          continue;
        } else if (result == 'error') {
          hasFailed = true;
          break;
        }
      }

      if (wasBatchCancelled) {
        onBatchCancelled?.call();
      } else if (!hasFailed) {
        onAllComplete();
      }
    } finally {
      try {
        await WakelockPlus.disable();
      } catch (_) {}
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
    _pairedDeviceController.close();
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
  bool _isProbing = false;

  /// Probe default gateway, ARP neighbors, and local /24 subnets over HTTP
  Future<void> probeGatewayAndSubnet() async {
    if (_isProbing) return;
    _isProbing = true;
    try {
      final priorityTargets = <String>{};

      // 1. The Wi-Fi / Hotspot DHCP Gateway IP
      final gw = await NetworkCheckService.getGatewayIp();
      if (gw != null && gw.isNotEmpty) {
        priorityTargets.add(gw);
      }

      // 2. OS ARP neighbor table (exact connected hotspot clients & routers)
      final arpIps = await NetworkCheckService.getArpNeighborIps();
      priorityTargets.addAll(arpIps);

      // 3. Standard Mobile Hotspot Host IPs across Android, Windows, and iOS
      priorityTargets.add('192.168.43.1');  // Standard Android Hotspot Host
      priorityTargets.add('192.168.137.1'); // Windows PC Mobile Hotspot Host
      priorityTargets.add('192.168.49.1');  // Wi-Fi Direct Host
      priorityTargets.add('192.168.50.1');  // MIUI / HyperOS Hotspot Host
      priorityTargets.add('172.20.10.1');   // iOS Hotspot Host

      // 4. All active local interface gateways (.1)
      final localIps = await NetworkCheckService.getAllLocalIps();
      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          priorityTargets.add('${parts[0]}.${parts[1]}.${parts[2]}.1');
        }
      }

      _probeClient ??= HttpClient()..connectionTimeout = const Duration(milliseconds: 1200);
      final priorityFutures = <Future<void>>[];
      for (final ip in priorityTargets) {
        if (localIps.contains(ip)) continue;
        priorityFutures.add(_probeIp(_probeClient!, ip));
      }
      await Future.wait(priorityFutures);

      // 5. Fast parallel /24 subnet sweep across active 192.168.x.x interfaces (and primary IP)
      final sweepPrefixes = <String>{};
      final primaryIp = await NetworkCheckService.getValidLocalIp();
      if (primaryIp != null) {
        final parts = primaryIp.split('.');
        if (parts.length == 4) {
          sweepPrefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
        }
      }
      for (final ip in localIps) {
        if (ip.startsWith('192.168.')) {
          final parts = ip.split('.');
          if (parts.length == 4) {
            sweepPrefixes.add('${parts[0]}.${parts[1]}.${parts[2]}');
          }
        }
      }

      if (sweepPrefixes.isNotEmpty) {
        final sweepIps = <String>[];
        for (final prefix in sweepPrefixes) {
          for (int i = 2; i <= 254; i++) {
            final candidate = '$prefix.$i';
            if (!localIps.contains(candidate) && !priorityTargets.contains(candidate)) {
              sweepIps.add(candidate);
            }
          }
        }

        final sweepClient = HttpClient()..connectionTimeout = const Duration(milliseconds: 450);
        try {
          const batchSize = 45;
          for (int i = 0; i < sweepIps.length; i += batchSize) {
            if (_probeClient == null && _socket == null) break; // stopped
            final end = (i + batchSize < sweepIps.length) ? i + batchSize : sweepIps.length;
            final batch = sweepIps.sublist(i, end);
            await Future.wait(batch.map((ip) => _probeIp(sweepClient, ip)));
          }
        } finally {
          sweepClient.close(force: true);
        }
      }
    } finally {
      _isProbing = false;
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
  final Map<String, DateTime> _lastProgressTime = {};
  final Map<String, int> _lastBytes = {};

  void add(TransferModel transfer) {
    _lastProgressTime[transfer.id] = DateTime.now();
    _lastBytes[transfer.id] = 0;
    state = [...state, transfer];
  }

  TransferModel? getById(String id) {
    return state.where((t) => t.id == id).firstOrNull;
  }

  void update(String id, TransferModel updated) {
    state = state.map((t) => t.id == id ? updated : t).toList();
  }

  void updateProgress(String id, int bytesTransferred, int totalBytes) {
    final progress = totalBytes > 0 ? (bytesTransferred / totalBytes).clamp(0.0, 1.0) : 0.0;
    
    final now = DateTime.now();
    double? smoothedSpeed;
    final prevTime = _lastProgressTime[id];
    final prevBytes = _lastBytes[id] ?? 0;

    if (prevTime != null) {
      final elapsedMs = now.difference(prevTime).inMilliseconds;
      if (elapsedMs >= 900) {
        final deltaBytes = bytesTransferred - prevBytes;
        if (deltaBytes > 0) {
          final instantSpeed = (deltaBytes / (elapsedMs / 1000.0)) / (1024 * 1024);
          final existing = state.where((t) => t.id == id).firstOrNull;
          final prevSpeed = existing?.speed ?? 0.0;
          // Exponential moving average (80% history, 20% latest) for steady speed stability
          smoothedSpeed = prevSpeed > 0 ? (prevSpeed * 0.8 + instantSpeed * 0.2) : instantSpeed;
        }
        _lastProgressTime[id] = now;
        _lastBytes[id] = bytesTransferred;
      }
    } else {
      _lastProgressTime[id] = now;
      _lastBytes[id] = bytesTransferred;
    }

    state = state.map((t) {
      if (t.id == id) {
        return t.copyWith(
          progress: progress,
          bytesTransferred: bytesTransferred,
          speed: smoothedSpeed ?? t.speed,
          status: TransferStatus.inProgress,
        );
      }
      return t;
    }).toList();
  }

  void updateCurrentFile(String id, int index, String fileName, int totalBytes) {
    state = state.map((t) {
      if (t.id == id) {
        final updatedItems = t.batchItems.map((item) {
          if (item.index == index) {
            return item.copyWith(status: TransferStatus.inProgress);
          }
          return item;
        }).toList();
        return t.copyWith(
          fileName: fileName,
          fileSize: totalBytes > 0 ? totalBytes : t.fileSize,
          batchItems: updatedItems,
        );
      }
      return t;
    }).toList();
  }

  void updateBatchItemStatus(String id, int index, TransferStatus status) {
    state = state.map((t) {
      if (t.id == id) {
        final updatedItems = t.batchItems.map((item) {
          if (item.index == index) {
            return item.copyWith(status: status);
          }
          return item;
        }).toList();
        return t.copyWith(batchItems: updatedItems);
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
        final updatedItems = t.batchItems.map((item) {
          if (item.status == TransferStatus.pending || item.status == TransferStatus.inProgress) {
            return item.copyWith(status: TransferStatus.cancelled);
          }
          return item;
        }).toList();
        return t.copyWith(
          status: TransferStatus.cancelled,
          batchItems: updatedItems,
          completedAt: DateTime.now(),
        );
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
