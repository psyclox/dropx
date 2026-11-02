import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorageService {
  static Future<Directory> getDropXDirectory() async {
    Directory dropXDir;
    
    if (Platform.isAndroid) {
      // 1. Try public /storage/emulated/0/Download/DropX
      final publicDownload = Directory('/storage/emulated/0/Download/DropX');
      bool canWritePublic = false;
      try {
        if (!await publicDownload.exists()) {
          await publicDownload.create(recursive: true);
        }
        final testFile = File(p.join(publicDownload.path, '.probe_write'));
        await testFile.writeAsString('ok');
        await testFile.delete();
        canWritePublic = true;
      } catch (_) {
        canWritePublic = false;
      }

      if (canWritePublic) {
        return publicDownload;
      }

      // 2. Try app external downloads directory (Android/data/.../files/Download) which is always 100% writable
      try {
        final extDirs = await getExternalStorageDirectories(type: StorageDirectory.downloads);
        if (extDirs != null && extDirs.isNotEmpty) {
          dropXDir = Directory(p.join(extDirs.first.path, 'DropX'));
          if (!await dropXDir.exists()) {
            await dropXDir.create(recursive: true);
          }
          return dropXDir;
        }
      } catch (_) {}

      // 3. Fallback to app documents directory
      final appDocs = await getApplicationDocumentsDirectory();
      dropXDir = Directory(p.join(appDocs.path, 'DropX'));
      if (!await dropXDir.exists()) {
        await dropXDir.create(recursive: true);
      }
      return dropXDir;
    } else if (Platform.isWindows) {
      final userProfile = Platform.environment['USERPROFILE'];
      if (userProfile != null && userProfile.isNotEmpty) {
        dropXDir = Directory(p.join(userProfile, 'Downloads', 'DropX'));
      } else {
        final docs = await getApplicationDocumentsDirectory();
        dropXDir = Directory(p.join(docs.parent.path, 'Downloads', 'DropX'));
      }
    } else {
      final downloads = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      dropXDir = Directory(p.join(downloads.path, 'DropX'));
    }

    try {
      if (!await dropXDir.exists()) {
        await dropXDir.create(recursive: true);
      }
    } catch (_) {
      // Fallback if permission or path issue
      final appDocs = await getApplicationDocumentsDirectory();
      dropXDir = Directory(p.join(appDocs.path, 'DropX'));
      if (!await dropXDir.exists()) {
        await dropXDir.create(recursive: true);
      }
    }

    return dropXDir;
  }

  static Future<String> getDropXDirectoryPath() async {
    final dir = await getDropXDirectory();
    return dir.path;
  }
}
