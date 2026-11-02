import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class StorageService {
  static Future<Directory> getDropXDirectory() async {
    Directory dropXDir;
    
    if (Platform.isAndroid) {
      final downloadDir = Directory('/storage/emulated/0/Download/DropX');
      dropXDir = downloadDir;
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
