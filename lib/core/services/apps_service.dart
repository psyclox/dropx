import 'dart:io';
import 'package:flutter/services.dart';

class AppItem {
  final String name;
  final String packageName;
  final String apkPath;
  final int size;
  final bool isSystem;
  final String version;

  AppItem({
    required this.name,
    required this.packageName,
    required this.apkPath,
    required this.size,
    required this.isSystem,
    required this.version,
  });

  factory AppItem.fromMap(Map<dynamic, dynamic> map) {
    return AppItem(
      name: (map['name'] as String?) ?? 'Unknown App',
      packageName: (map['packageName'] as String?) ?? '',
      apkPath: (map['apkPath'] as String?) ?? '',
      size: (map['size'] as int?) ?? 0,
      isSystem: (map['isSystem'] as bool?) ?? false,
      version: (map['version'] as String?) ?? '',
    );
  }
}

class DeviceApkItem {
  final String name;
  final String path;
  final int size;

  DeviceApkItem({
    required this.name,
    required this.path,
    required this.size,
  });

  factory DeviceApkItem.fromMap(Map<dynamic, dynamic> map) {
    return DeviceApkItem(
      name: (map['name'] as String?) ?? 'unknown.apk',
      path: (map['path'] as String?) ?? '',
      size: (map['size'] as int?) ?? 0,
    );
  }
}

class AppsService {
  static const MethodChannel _channel = MethodChannel('com.dropx/apps');
  static final Map<String, Uint8List?> _iconCache = {};

  static Future<List<AppItem>> getInstalledApps({bool includeSystem = true}) async {
    if (!Platform.isAndroid) return [];
    try {
      final List<dynamic>? result = await _channel.invokeMethod('getInstalledApps', {
        'includeSystem': includeSystem,
      });

      if (result == null) return [];
      return result
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => AppItem.fromMap(m))
          .toList();
    } catch (e) {
      return [];
    }
  }

  static Future<Uint8List?> getAppIcon(String packageName) async {
    if (!Platform.isAndroid) return null;
    if (_iconCache.containsKey(packageName)) {
      return _iconCache[packageName];
    }

    try {
      final Uint8List? bytes = await _channel.invokeMethod('getAppIcon', {
        'packageName': packageName,
      });
      _iconCache[packageName] = bytes;
      return bytes;
    } catch (_) {
      _iconCache[packageName] = null;
      return null;
    }
  }

  static Future<List<DeviceApkItem>> scanDeviceApks() async {
    if (!Platform.isAndroid) return [];
    try {
      final List<dynamic>? result = await _channel.invokeMethod('scanDeviceApks');
      if (result == null) return [];
      return result
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => DeviceApkItem.fromMap(m))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> scanDeviceDocuments() async {
    if (!Platform.isAndroid) return [];
    try {
      final List<dynamic>? result = await _channel.invokeMethod('scanDeviceDocuments');
      if (result == null) return [];
      return result
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (_) {
      return [];
    }
  }
}
