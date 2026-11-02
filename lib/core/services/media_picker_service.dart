import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';
import 'package:permission_handler/permission_handler.dart';
import 'apps_service.dart';

class MediaItem {
  final String id;
  final String name;
  final String path;
  final int size;
  final String type; // 'image', 'video', 'audio', 'document'
  final int duration; // for videos (in seconds)
  final AssetEntity? assetEntity;
  final DateTime modifiedTime;
  Uint8List? thumbnailBytes;

  MediaItem({
    required this.id,
    required this.name,
    required this.path,
    required this.size,
    required this.type,
    this.duration = 0,
    this.assetEntity,
    DateTime? modifiedTime,
    this.thumbnailBytes,
  }) : modifiedTime = modifiedTime ?? DateTime.now();

  Future<Uint8List?> getThumbnail({int width = 200, int height = 200}) async {
    if (thumbnailBytes != null) return thumbnailBytes;
    if (assetEntity != null) {
      try {
        thumbnailBytes = await assetEntity!.thumbnailDataWithSize(ThumbnailSize(width, height));
      } catch (_) {}
      return thumbnailBytes;
    }
    return null;
  }

  Future<File?> getFile() async {
    if (assetEntity != null) {
      return await assetEntity!.file;
    }
    final f = File(path);
    if (await f.exists()) return f;
    return null;
  }

  Future<int> resolveSize() async {
    if (size > 0) return size;
    try {
      final f = await getFile();
      if (f != null && await f.exists()) {
        return await f.length();
      }
    } catch (_) {}
    return 0;
  }
}

class MediaPickerService {
  static Future<bool> requestMediaPermission() async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        final ps = await PhotoManager.requestPermissionExtend();
        if (ps.isAuth || ps.hasAccess) {
          return true;
        }
      } catch (e) {
        debugPrint('PhotoManager permission error: $e');
      }

      // Fallback with permission_handler only once
      if (Platform.isAndroid) {
        try {
          if (await Permission.photos.isGranted || await Permission.videos.isGranted) return true;
          final photos = await Permission.photos.request();
          if (photos.isGranted) return true;
          final storage = await Permission.storage.request();
          if (storage.isGranted) return true;
        } catch (_) {}
      }
      return false;
    }
    return true;
  }

  static Future<List<MediaItem>> loadMedia({
    required String filterType, // 'all', 'image', 'video', 'audio', 'document'
    int limit = 300,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return _loadMobileMedia(filterType: filterType, limit: limit);
    } else {
      return _loadDesktopMedia(filterType: filterType, limit: limit);
    }
  }

  static Future<List<MediaItem>> _loadMobileMedia({
    required String filterType,
    int limit = 300,
  }) async {
    final List<MediaItem> results = [];
    final Set<String> seenIds = {};

    // 1. Documents: Scan via native Background Document Scanner
    if (filterType == 'document' || filterType == 'all') {
      try {
        final docMaps = await AppsService.scanDeviceDocuments();
        for (final m in docMaps) {
          final path = m['path'] as String? ?? '';
          if (path.isNotEmpty && seenIds.add(path)) {
            final modMs = m['modified'] as int? ?? 0;
            results.add(MediaItem(
              id: path,
              name: m['name'] as String? ?? p.basename(path),
              path: path,
              size: m['size'] as int? ?? 0,
              type: 'document',
              modifiedTime: modMs > 0 ? DateTime.fromMillisecondsSinceEpoch(modMs) : DateTime.now(),
            ));
            if (results.length >= limit) break;
          }
        }
      } catch (e) {
        debugPrint('Error scanning device documents: $e');
      }
    }

    // 2. Photos, Videos, Audio via PhotoManager (Instant metadata query without disk conversion)
    if (filterType != 'document') {
      try {
        final hasPermission = await requestMediaPermission();
        if (hasPermission) {
          RequestType requestType;
          switch (filterType) {
            case 'image':
              requestType = RequestType.image;
              break;
            case 'video':
              requestType = RequestType.video;
              break;
            case 'audio':
              requestType = RequestType.audio;
              break;
            default:
              requestType = RequestType.common;
          }

          final List<AssetPathEntity> albums = await PhotoManager.getAssetPathList(
            type: requestType,
            onlyAll: true,
          );

          AssetPathEntity? targetAlbum;
          if (albums.isNotEmpty) {
            targetAlbum = albums.first;
          } else {
            final allAlbums = await PhotoManager.getAssetPathList(type: requestType, onlyAll: false);
            if (allAlbums.isNotEmpty) targetAlbum = allAlbums.first;
          }

          if (targetAlbum != null) {
            final int count = await targetAlbum.assetCountAsync;
            final fetchCount = count > limit ? limit : count;
            final List<AssetEntity> assets = await targetAlbum.getAssetListRange(
              start: 0,
              end: fetchCount,
            );

            for (final asset in assets) {
              if (!seenIds.add(asset.id)) continue;

              final bool isVideo = asset.type == AssetType.video || asset.duration > 0;
              final bool isAudio = asset.type == AssetType.audio;
              final bool isImage = asset.type == AssetType.image && !isVideo && !isAudio;

              if (filterType == 'image' && !isImage) continue;
              if (filterType == 'video' && !isVideo) continue;
              if (filterType == 'audio' && !isAudio) continue;

              final String itemType = isVideo ? 'video' : (isAudio ? 'audio' : 'image');
              final String name = asset.title ??
                  (isImage ? 'photo_${asset.id}.jpg' : isVideo ? 'video_${asset.id}.mp4' : 'audio_${asset.id}.mp3');

              results.add(MediaItem(
                id: asset.id,
                name: name,
                path: asset.id,
                size: 0,
                type: itemType,
                duration: isVideo ? asset.duration : 0,
                assetEntity: asset,
                modifiedTime: asset.createDateTime,
              ));

              if (results.length >= limit) break;
            }
          }
        }
      } catch (e) {
        debugPrint('Error loading mobile media from PhotoManager: $e');
      }
    }

    results.sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));
    return results;
  }

  static Future<List<MediaItem>> _loadDesktopMedia({
    required String filterType,
    int limit = 5000,
  }) async {
    // On Desktop, background hard disk indexing is disabled to prevent freezes.
    // Desktop file additions are driven through the Drag & Drop Pool and Windows Explorer pickers.
    return [];
  }
}
