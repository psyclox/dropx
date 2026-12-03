import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_icons.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../core/providers/app_providers.dart';
import '../../core/models/transfer_model.dart';
import '../../core/services/transfer_service.dart';
import '../../core/services/media_picker_service.dart';
import '../../core/services/apps_service.dart';
import 'widgets/media_thumbnail_widget.dart';

class SendScreen extends ConsumerStatefulWidget {
  const SendScreen({super.key});

  @override
  ConsumerState<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends ConsumerState<SendScreen>
    with TickerProviderStateMixin {
  List<FileItem> _selectedFiles = [];
  int _viewMode = 0; // 0=grid, 1=list
  String _filterType = 'all';
  bool _isDragging = false;

  // Sorting state: 'new' (Newest first), 'name' (Name A-Z), 'size' (Largest first)
  String _sortBy = 'new';

  // Media browsing state
  List<MediaItem> _deviceMedia = [];
  bool _isLoadingMedia = false;
  bool _permissionDenied = false;

  // In-memory cache by category ('image', 'video', 'audio', 'document') for 0ms tab switching
  final Map<String, List<MediaItem>> _mediaCache = {};

  // Staged pool search query (Desktop & pool filtering)
  String _poolSearchQuery = '';

  List<MediaItem> _getSortedMedia(List<MediaItem> items) {
    final list = List<MediaItem>.from(items);
    switch (_sortBy) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 'size':
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
      case 'new':
      default:
        list.sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));
        break;
    }
    return list;
  }

  List<FileItem> _getSortedPool(List<FileItem> items) {
    var list = List<FileItem>.from(items);

    // Filter by live search query if present
    if (_poolSearchQuery.trim().isNotEmpty) {
      final q = _poolSearchQuery.trim().toLowerCase();
      list = list.where((f) => f.name.toLowerCase().contains(q) || f.type.toLowerCase().contains(q)).toList();
    }

    // On Desktop, if category tab selected, filter staged pool by that category
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    if (isDesktop && _filterType != 'all') {
      list = list.where((f) => f.type == _filterType).toList();
    }

    switch (_sortBy) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 'size':
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
      case 'new':
      default:
        return list.reversed.toList();
    }
    return list;
  }

  List<AppItem> _getSortedApps(List<AppItem> items) {
    final list = List<AppItem>.from(items);
    switch (_sortBy) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 'size':
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
      case 'new':
      default:
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
    }
    return list;
  }

  List<DeviceApkItem> _getSortedApks(List<DeviceApkItem> items) {
    final list = List<DeviceApkItem>.from(items);
    switch (_sortBy) {
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        break;
      case 'size':
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
      case 'new':
      default:
        list.sort((a, b) => b.size.compareTo(a.size));
        break;
    }
    return list;
  }

  // Apps browsing state (Android only)
  int _appsSubTab = 0; // 0 = User Apps, 1 = System Apps, 2 = Device APKs
  List<AppItem> _allApps = [];
  List<DeviceApkItem> _deviceApks = [];
  bool _isLoadingApps = false;
  String _appSearchQuery = '';

  late AnimationController _fabController;

  @override
  void initState() {
    super.initState();
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    _filterType = isDesktop ? 'all' : 'image';

    _fabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // If files were staged from HomeScreen drop or earlier selection, load them into pool
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final initialPaths = ref.read(selectedFilesProvider);
      if (initialPaths.isNotEmpty && _selectedFiles.isEmpty) {
        _addPathsToPool(initialPaths);
      }
      if (!isDesktop) {
        _loadDeviceMedia('image');
      }
    });
  }

  @override
  void dispose() {
    _fabController.dispose();
    super.dispose();
  }

  Future<void> _onFilterChanged(String newFilter) async {
    setState(() {
      _filterType = newFilter;
      _permissionDenied = false;
      _appSearchQuery = '';
      _poolSearchQuery = '';
    });

    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    if (isDesktop) {
      return;
    }

    if (newFilter == 'apk') {
      await _loadApps();
    } else if (newFilter != 'all') {
      // Instant 0ms switch if cached in memory
      if (_mediaCache.containsKey(newFilter) && _mediaCache[newFilter]!.isNotEmpty) {
        setState(() {
          _deviceMedia = _mediaCache[newFilter]!;
          _isLoadingMedia = false;
        });
      } else {
        await _loadDeviceMedia(newFilter);
      }
    }
  }

  Future<void> _loadApps() async {
    if (!Platform.isAndroid) return;
    setState(() => _isLoadingApps = true);
    try {
      if (_allApps.isEmpty) {
        final apps = await AppsService.getInstalledApps(includeSystem: true);
        _allApps = apps;
      }
      if (_appsSubTab == 2 && _deviceApks.isEmpty) {
        final apks = await AppsService.scanDeviceApks();
        _deviceApks = apks;
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _isLoadingApps = false);
    }
  }

  Future<void> _loadDeviceMedia([String? filter]) async {
    final targetFilter = filter ?? _filterType;

    // If already in cache, use it immediately
    if (_mediaCache.containsKey(targetFilter) && _mediaCache[targetFilter]!.isNotEmpty) {
      if (mounted) {
        setState(() {
          _deviceMedia = _mediaCache[targetFilter]!;
          _isLoadingMedia = false;
        });
      }
      return;
    }

    setState(() => _isLoadingMedia = true);
    try {
      final items = await MediaPickerService.loadMedia(filterType: targetFilter);
      _mediaCache[targetFilter] = items;

      // Anti-race condition guard: only update UI if user is STILL viewing this filter
      if (_filterType == targetFilter && mounted) {
        setState(() {
          _deviceMedia = items;
          _isLoadingMedia = false;
          _permissionDenied = items.isEmpty && (Platform.isAndroid || Platform.isIOS);
        });
      }
    } catch (e) {
      if (_filterType == targetFilter && mounted) {
        setState(() {
          _isLoadingMedia = false;
          _permissionDenied = true;
        });
      }
    }
  }

  Future<void> _requestPermissionAndReload() async {
    final granted = await MediaPickerService.requestMediaPermission();
    if (granted) {
      _mediaCache.clear(); // invalidate cache on permission change
      await _loadDeviceMedia();
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Permission required to access media directly.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
    }
  }

  bool _isMediaSelected(MediaItem item) {
    return _selectedFiles.any((f) => f.path == item.path || f.name == item.name);
  }

  void _toggleMediaItem(MediaItem item) async {
    final existingIndex = _selectedFiles.indexWhere((f) => f.path == item.path || f.name == item.name);
    if (existingIndex >= 0) {
      setState(() {
        _selectedFiles.removeAt(existingIndex);
      });
    } else {
      // 1. Instantly add to pool so selection checkmark appears in 0ms
      final initialItem = FileItem(
        name: item.name,
        path: item.path,
        size: item.size,
        type: item.type,
      );
      setState(() {
        _selectedFiles.add(initialItem);
      });

      // 2. Asynchronously resolve actual file path and length in background if needed
      if (item.assetEntity != null) {
        try {
          final f = await item.getFile();
          if (f != null && mounted) {
            final actualSize = await f.length();
            setState(() {
              final idx = _selectedFiles.indexWhere((fi) => fi.name == item.name);
              if (idx >= 0) {
                _selectedFiles[idx] = FileItem(
                  name: item.name,
                  path: f.path,
                  size: actualSize,
                  type: item.type,
                );
              }
            });
          }
        } catch (_) {}
      }
    }
  }

  bool _isAppSelected(String apkPath) {
    return _selectedFiles.any((f) => f.path == apkPath);
  }

  void _toggleApp(AppItem app) {
    setState(() {
      final index = _selectedFiles.indexWhere((f) => f.path == app.apkPath);
      if (index >= 0) {
        _selectedFiles.removeAt(index);
      } else {
        _selectedFiles.add(FileItem(
          name: '${app.name}.apk',
          path: app.apkPath,
          size: app.size,
          type: 'app',
        ));
      }
    });
  }

  void _toggleDeviceApk(DeviceApkItem apk) {
    setState(() {
      final index = _selectedFiles.indexWhere((f) => f.path == apk.path);
      if (index >= 0) {
        _selectedFiles.removeAt(index);
      } else {
        _selectedFiles.add(FileItem(
          name: apk.name,
          path: apk.path,
          size: apk.size,
          type: 'app',
        ));
      }
    });
  }

  Future<void> _addPathsToPool(List<String> paths) async {
    final newFiles = <FileItem>[];
    for (final rawPath in paths) {
      if (rawPath.isEmpty) continue;
      final type = FileSystemEntity.typeSync(rawPath);
      if (type == FileSystemEntityType.directory) {
        try {
          final dir = Directory(rawPath);
          final entities = dir.listSync(recursive: true, followLinks: false);
          for (final entity in entities) {
            if (entity is File) {
              final fileName = p.basename(entity.path);
              int size = 0;
              try {
                size = entity.lengthSync();
              } catch (_) {}
              if (!_selectedFiles.any((existing) => existing.path == entity.path) &&
                  !newFiles.any((nf) => nf.path == entity.path)) {
                newFiles.add(FileItem(
                  name: fileName,
                  path: entity.path,
                  size: size,
                  type: _getFileType(fileName),
                ));
              }
            }
          }
        } catch (e) {
          debugPrint('Error scanning folder $rawPath: $e');
        }
      } else if (type == FileSystemEntityType.file) {
        final f = File(rawPath);
        final fileName = p.basename(rawPath);
        int size = 0;
        try {
          if (f.existsSync()) {
            size = f.lengthSync();
          }
        } catch (_) {}

        if (!_selectedFiles.any((existing) => existing.path == rawPath) &&
            !newFiles.any((nf) => nf.path == rawPath)) {
          newFiles.add(FileItem(
            name: fileName,
            path: rawPath,
            size: size,
            type: _getFileType(fileName),
          ));
        }
      }
    }

    if (newFiles.isNotEmpty) {
      setState(() {
        _selectedFiles = [..._selectedFiles, ...newFiles];
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Added ${newFiles.length} item${newFiles.length != 1 ? 's' : ''} to pool'),
            backgroundColor: AppColors.primary,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _handleDroppedFiles(List<dynamic> droppedFiles) async {
    final paths = droppedFiles
        .map((d) => d.path as String?)
        .where((p) => p != null && p.isNotEmpty)
        .cast<String>()
        .toList();
    if (paths.isNotEmpty) {
      await _addPathsToPool(paths);
    }
  }

  Future<void> _pickFolder() async {
    try {
      final selectedDirectory = await FilePicker.platform.getDirectoryPath();
      if (selectedDirectory != null && selectedDirectory.isNotEmpty) {
        await _addPathsToPool([selectedDirectory]);
      }
    } catch (e) {
      debugPrint('Error picking folder: $e');
    }
  }

  Future<void> _pickFilesForCategory(String category) async {
    try {
      FileType fileType = FileType.any;
      List<String>? allowedExtensions;

      switch (category) {
        case 'image':
          fileType = FileType.image;
          break;
        case 'video':
          fileType = FileType.video;
          break;
        case 'audio':
          fileType = FileType.audio;
          break;
        case 'document':
          fileType = FileType.custom;
          allowedExtensions = [
            'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx',
            'txt', 'rtf', 'csv', 'epub', 'md', 'json', 'xml',
            'zip', 'rar', '7z', 'tar', 'gz'
          ];
          break;
        default:
          fileType = FileType.any;
          break;
      }

      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: fileType,
        allowedExtensions: allowedExtensions,
        withData: false,
        withReadStream: false,
      );

      if (result != null) {
        final paths = result.files.map((f) => f.path).whereType<String>().toList();
        if (paths.isNotEmpty) {
          await _addPathsToPool(paths);
        }
      }
    } catch (e) {
      debugPrint('Error picking category files: $e');
    }
  }

  Future<void> _pickFromQuickShortcut(String folderName) async {
    final userProfile = Platform.environment['USERPROFILE'] ?? '';
    String? targetPath;
    if (userProfile.isNotEmpty) {
      targetPath = p.join(userProfile, folderName);
    }
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        initialDirectory: targetPath,
        withData: false,
        withReadStream: false,
      );
      if (result != null) {
        final paths = result.files.map((f) => f.path).whereType<String>().toList();
        if (paths.isNotEmpty) {
          await _addPathsToPool(paths);
        }
      }
    } catch (e) {
      debugPrint('Error picking from shortcut: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _isDragging = true),
      onDragExited: (_) => setState(() => _isDragging = false),
      onDragDone: (details) async => await _handleDroppedFiles(details.files),
      child: Scaffold(
        backgroundColor: context.baseColor,
        body: Stack(
          children: [
            Column(
              children: [
                _buildHeader(context),
                _buildFilterBar(context),
                _buildSortAndStatsBar(context),
                Expanded(
                  child: _buildMainContent(context),
                ),
              ],
            ),

            // Add Files FAB
            Positioned(
              bottom: _selectedFiles.isNotEmpty ? 90 : 24,
              right: 20,
              child: _buildFAB(),
            ),

            // Send Bar (shows when files selected)
            if (_selectedFiles.isNotEmpty)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _buildSendBar(context),
              ),

            // Windows Drag & Drop Pool Overlay
            if (_isDragging) _buildDragOverlay(context),
          ],
        ),
      ),
    );
  }

  Widget _buildDragOverlay(BuildContext context) {
    return Container(
      color: Colors.black.withOpacity(0.75),
      child: Center(
        child: Container(
          margin: const EdgeInsets.all(32),
          padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 48),
          decoration: BoxDecoration(
            color: context.cardColor.withOpacity(0.92),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.primary, width: 2.5),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withOpacity(0.35),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.5),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(Icons.file_download_rounded, color: Colors.white, size: 48),
                ),
              ).animate(onPlay: (controller) => controller.repeat(reverse: true))
                  .scale(begin: const Offset(1, 1), end: const Offset(1.08, 1.08), duration: 800.ms),
              const SizedBox(height: 24),
              Text(
                'Drop files to add to pool',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Release anywhere to stage files for instant transfer',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: context.textMutedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Padding(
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
                    'Select Files',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimaryColor,
                      letterSpacing: -0.3,
                    ),
                  ),
                  Text(
                    _filterType == 'all'
                        ? 'Transfer pool • ${_selectedFiles.length} staged'
                        : 'Tap items to add to pool',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.textMutedColor,
                    ),
                  ),
                ],
              ),
            ),

            // View toggle (only shown on 'all' view)
            if (_filterType == 'all' && _selectedFiles.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.borderColor),
                ),
                child: Row(
                  children: [
                    _ViewToggleButton(
                      icon: AppIcons.grid,
                      isActive: _viewMode == 0,
                      onTap: () => setState(() => _viewMode = 0),
                    ),
                    _ViewToggleButton(
                      icon: AppIcons.list,
                      isActive: _viewMode == 1,
                      onTap: () => setState(() => _viewMode = 1),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    final List<(String, String, String)> filters;
    if (isDesktop) {
      filters = [
        ('all', 'Pool (${_selectedFiles.length})', AppIcons.file),
      ];
    } else {
      filters = [
        ('image', 'Photos', AppIcons.image),
        ('video', 'Videos', AppIcons.video),
        ('audio', 'Audio', AppIcons.audio),
        ('document', 'Docs', AppIcons.document),
      ];
      if (Platform.isAndroid) {
        filters.add(('apk', 'Apps', AppIcons.apk));
      }
      filters.add(('all', 'Pool (${_selectedFiles.length})', AppIcons.file));
    }

    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: filters.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (key, label, icon) = filters[index];
          final isActive = _filterType == key;
          return GestureDetector(
            onTap: () => _onFilterChanged(key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
              decoration: BoxDecoration(
                color: isActive
                    ? AppColors.primary.withOpacity(0.18)
                    : context.cardColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isActive ? AppColors.primary : context.borderColor,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SvgIconWidget(
                    svgPath: icon,
                    size: 14,
                    color: isActive ? AppColors.primary : context.textMutedColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isActive ? AppColors.primary : context.textSecondaryColor,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSortAndStatsBar(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    int count = 0;
    if (isDesktop) {
      count = _getSortedPool(_selectedFiles).length;
    } else {
      if (_filterType == 'all') {
        count = _selectedFiles.length;
      } else if (_filterType == 'apk') {
        if (_appsSubTab == 0) {
          count = _allApps.where((a) => !a.isSystem).length;
        } else if (_appsSubTab == 1) {
          count = _allApps.where((a) => a.isSystem).length;
        } else {
          count = _deviceApks.length;
        }
      } else {
        count = _deviceMedia.length;
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          // Count / status indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _filterType == 'all' ? Icons.inventory_2_outlined : Icons.folder_open_rounded,
                  size: 13,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  _filterType == 'all'
                      ? '$count staged in pool'
                      : isDesktop
                          ? '$count staged in $_filterType'
                          : '$count found',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: context.textPrimaryColor,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          // Top Sorting Options: Size, Name, New
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSortButton('new', 'New', Icons.access_time_rounded),
                _buildSortButton('name', 'Name', Icons.sort_by_alpha_rounded),
                _buildSortButton('size', 'Size', Icons.straighten_rounded),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSortButton(String mode, String label, IconData icon) {
    final isSelected = _sortBy == mode;
    return GestureDetector(
      onTap: () => setState(() => _sortBy = mode),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: isSelected ? Colors.white : context.textMutedColor,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : context.textSecondaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMainContent(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    if (isDesktop) {
      return _buildDesktopMainContent(context);
    }

    if (_filterType == 'all') {
      return _selectedFiles.isEmpty ? _buildEmptyPool(context) : _buildFileGrid(context);
    }

    if (_filterType == 'apk') {
      return _buildAppsBrowser(context);
    }

    if (_isLoadingMedia) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 16),
            Text(
              'Scanning $_filterType...',
              style: TextStyle(color: context.textMutedColor, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (_permissionDenied) {
      return _buildPermissionRequestCard(context);
    }

    if (_deviceMedia.isEmpty) {
      return _buildEmptyMediaState(context);
    }

    return _buildMediaGrid(context);
  }

  // ─── Desktop Content (Drag & Drop Pool + Explorer Pickers) ───────────────────

  Widget _buildDesktopMainContent(BuildContext context) {
    final pool = _getSortedPool(_selectedFiles);

    // If on a specific category tab on desktop (Photos, Videos, Audio, Docs)
    if (_filterType != 'all') {
      return _buildDesktopCategoryTab(context, _filterType, pool);
    }

    // On "all" (Pool tab)
    if (_selectedFiles.isEmpty) {
      return _buildDesktopEmptyDropPool(context);
    }

    return Column(
      children: [
        // Desktop In-Pool Search & Quick Actions Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
          child: Row(
            children: [
              // Search Input
              Expanded(
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: context.cardColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.borderColor),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 18, color: context.textMutedColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: 'Filter staged files by name or type...',
                            hintStyle: TextStyle(fontSize: 12, color: context.textMutedColor),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          style: TextStyle(fontSize: 12, color: context.textPrimaryColor),
                          onChanged: (val) => setState(() => _poolSearchQuery = val),
                        ),
                      ),
                      if (_poolSearchQuery.isNotEmpty)
                        GestureDetector(
                          onTap: () => setState(() => _poolSearchQuery = ''),
                          child: Icon(Icons.close_rounded, size: 16, color: context.textMutedColor),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Add Files Button
              ElevatedButton.icon(
                onPressed: _pickFiles,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Files', style: TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
              const SizedBox(width: 8),
              // Add Folder Button
              OutlinedButton.icon(
                onPressed: _pickFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 16),
                label: const Text('Add Folder', style: TextStyle(fontSize: 12)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),

        // Files Grid or List
        Expanded(
          child: pool.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.search_off_rounded, size: 40, color: context.textMutedColor),
                      const SizedBox(height: 10),
                      Text(
                        'No matching files for "$_poolSearchQuery"',
                        style: TextStyle(color: context.textMutedColor, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : _buildFileGrid(context),
        ),
      ],
    );
  }

  Widget _buildDesktopCategoryTab(BuildContext context, String category, List<FileItem> matchingPool) {
    String title = 'Files';
    IconData icon = Icons.folder_rounded;
    if (category == 'image') {
      title = 'Photos & Images';
      icon = Icons.photo_library_rounded;
    } else if (category == 'video') {
      title = 'Videos & Movies';
      icon = Icons.video_library_rounded;
    } else if (category == 'audio') {
      title = 'Audio & Music';
      icon = Icons.music_note_rounded;
    } else if (category == 'document') {
      title = 'Documents & Archives';
      icon = Icons.description_rounded;
    }

    return Column(
      children: [
        // Category Explorer Banner
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Icon(icon, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Text(
                '$title (${matchingPool.length} staged)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                ),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: () => _pickFilesForCategory(category),
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: Text('Browse $title in Explorer', style: const TextStyle(fontSize: 12)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: matchingPool.isEmpty
              ? Center(
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 440),
                    margin: const EdgeInsets.all(24),
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: context.cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Center(child: Icon(icon, color: AppColors.primary, size: 32)),
                        ),
                        const SizedBox(height: 18),
                        Text(
                          'No $title in Staged Pool',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: context.textPrimaryColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Click below to select $title from Windows Explorer, or drag and drop files directly onto this window.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: context.textMutedColor,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 22),
                        ElevatedButton.icon(
                          onPressed: () => _pickFilesForCategory(category),
                          icon: const Icon(Icons.folder_open_rounded, size: 18),
                          label: Text('Browse $title from PC'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : _buildFileGrid(context),
        ),
      ],
    );
  }

  Widget _buildDesktopEmptyDropPool(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Container(
          width: double.infinity,
          constraints: const BoxConstraints(maxWidth: 580),
          padding: const EdgeInsets.all(36),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: AppColors.primary.withOpacity(0.4),
              width: 1.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Animated Drag Icon Circle
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  gradient: AppColors.primaryGradient,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withOpacity(0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Center(
                  child: Icon(Icons.drag_indicator_rounded, color: Colors.white, size: 42),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                'Drag & Drop Files or Folders Here',
                style: TextStyle(
                  color: context.textPrimaryColor,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Drop any files, photos, movies, or full folders directly from Windows Explorer.\nZero background scanning • Instant & lightweight on any PC.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.textMutedColor,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 28),

              // Action Buttons Row
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _pickFiles,
                    icon: const Icon(Icons.file_open_rounded, size: 18),
                    label: const Text('Browse Files'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  OutlinedButton.icon(
                    onPressed: _pickFolder,
                    icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                    label: const Text('Browse Folder'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary, width: 1.5),
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 28),
              Divider(color: context.borderColor),
              const SizedBox(height: 16),

              // Quick Folder Shortcuts
              Text(
                'Quick Explorer Shortcuts',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: context.textMutedColor,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _buildShortcutChip('Pictures', Icons.photo_library_outlined),
                  _buildShortcutChip('Videos', Icons.videocam_outlined),
                  _buildShortcutChip('Documents', Icons.description_outlined),
                  _buildShortcutChip('Downloads', Icons.download_rounded),
                  _buildShortcutChip('Desktop', Icons.desktop_windows_rounded),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildShortcutChip(String folderName, IconData icon) {
    return GestureDetector(
      onTap: () => _pickFromQuickShortcut(folderName),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.primary),
            const SizedBox(width: 6),
            Text(
              folderName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: context.textSecondaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── In-App Apps & APK Browser (Android) ───────────────────────────────────

  Widget _buildAppsBrowser(BuildContext context) {
    if (_isLoadingApps) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.primary),
            SizedBox(height: 16),
            Text('Loading applications from device...'),
          ],
        ),
      );
    }

    List<AppItem> userApps = _allApps.where((a) => !a.isSystem).toList();
    List<AppItem> systemApps = _allApps.where((a) => a.isSystem).toList();

    if (_appSearchQuery.isNotEmpty) {
      final q = _appSearchQuery.toLowerCase();
      userApps = userApps.where((a) => a.name.toLowerCase().contains(q) || a.packageName.toLowerCase().contains(q)).toList();
      systemApps = systemApps.where((a) => a.name.toLowerCase().contains(q) || a.packageName.toLowerCase().contains(q)).toList();
    }

    userApps = _getSortedApps(userApps);
    systemApps = _getSortedApps(systemApps);

    List<DeviceApkItem> filteredApks = _deviceApks;
    if (_appSearchQuery.isNotEmpty) {
      final q = _appSearchQuery.toLowerCase();
      filteredApks = filteredApks.where((a) => a.name.toLowerCase().contains(q)).toList();
    }
    filteredApks = _getSortedApks(filteredApks);

    return Column(
      children: [
        // Apps Sub-tab header (User Apps, System Apps, Device APKs)
        Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: context.borderColor),
          ),
          child: Row(
            children: [
              _buildAppsSubTabBtn(0, 'User Apps (${userApps.length})'),
              _buildAppsSubTabBtn(1, 'System Apps (${systemApps.length})'),
              _buildAppsSubTabBtn(2, 'Device APKs (${filteredApks.length})'),
            ],
          ),
        ),

        // Search Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextField(
            onChanged: (val) => setState(() => _appSearchQuery = val),
            style: TextStyle(color: context.textPrimaryColor, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search applications by name or package...',
              hintStyle: TextStyle(color: context.textMutedColor, fontSize: 13),
              prefixIcon: Icon(Icons.search_rounded, size: 20, color: context.textMutedColor),
              filled: true,
              fillColor: context.cardColor,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: context.borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.primary),
              ),
            ),
          ),
        ),

        // Apps List View
        Expanded(
          child: _appsSubTab == 2
              ? _buildDeviceApksList(filteredApks)
              : _buildInstalledAppsList(_appsSubTab == 0 ? userApps : systemApps),
        ),
      ],
    );
  }

  Widget _buildAppsSubTabBtn(int index, String title) {
    final isActive = _appsSubTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _appsSubTab = index);
          if (index == 2 && _deviceApks.isEmpty) {
            _loadApps();
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isActive ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: isActive ? Colors.white : context.textSecondaryColor,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInstalledAppsList(List<AppItem> apps) {
    if (apps.isEmpty) {
      return Center(
        child: Text(
          _appSearchQuery.isEmpty ? 'No applications found' : 'No matching apps for "$_appSearchQuery"',
          style: TextStyle(color: context.textMutedColor),
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount: apps.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final app = apps[index];
        final isSelected = _isAppSelected(app.apkPath);

        return GestureDetector(
          onTap: () => _toggleApp(app),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withOpacity(0.12)
                  : context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? AppColors.primary : context.borderColor,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                // App Icon
                FutureBuilder<Uint8List?>(
                  future: AppsService.getAppIcon(app.packageName),
                  builder: (context, snapshot) {
                    if (snapshot.hasData && snapshot.data != null) {
                      return ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.memory(
                          snapshot.data!,
                          width: 42,
                          height: 42,
                          fit: BoxFit.cover,
                        ),
                      );
                    }
                    return Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Center(
                        child: Icon(Icons.android_rounded, color: AppColors.primary, size: 24),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 14),
                // App Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        app.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimaryColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (app.version.isNotEmpty) ...[
                            Text(
                              'v${app.version}',
                              style: TextStyle(color: context.textMutedColor, fontSize: 11),
                            ),
                            Text(' • ', style: TextStyle(color: context.textMutedColor, fontSize: 11)),
                          ],
                          Text(
                            _formatSize(app.size),
                            style: TextStyle(
                              color: AppColors.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // Selection indicator
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? AppColors.primary : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? AppColors.primary : context.borderColor,
                      width: 1.5,
                    ),
                  ),
                  child: isSelected
                      ? const Center(
                          child: Icon(Icons.check_rounded, color: Colors.white, size: 16),
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDeviceApksList(List<DeviceApkItem> apks) {
    if (apks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_zip_outlined, size: 48, color: context.textMutedColor),
            const SizedBox(height: 12),
            Text(
              'No downloaded .apk files found on storage',
              style: TextStyle(color: context.textSecondaryColor, fontSize: 14),
            ),
            const SizedBox(height: 8),
            Text(
              'You can share installed apps directly from the User Apps tab',
              style: TextStyle(color: context.textMutedColor, fontSize: 12),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount: apks.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final apk = apks[index];
        final isSelected = _isAppSelected(apk.path);

        return GestureDetector(
          onTap: () => _toggleDeviceApk(apk),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.primary.withOpacity(0.12)
                  : context.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isSelected ? AppColors.primary : context.borderColor,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Center(
                    child: Icon(Icons.install_mobile_rounded, color: AppColors.primary, size: 24),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        apk.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimaryColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatSize(apk.size),
                        style: TextStyle(color: context.textMutedColor, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? AppColors.primary : Colors.transparent,
                    border: Border.all(
                      color: isSelected ? AppColors.primary : context.borderColor,
                      width: 1.5,
                    ),
                  ),
                  child: isSelected
                      ? const Center(
                          child: Icon(Icons.check_rounded, color: Colors.white, size: 16),
                        )
                      : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ─── Media Grid (Photos, Videos, Audio, Docs) ──────────────────────────────

  Widget _buildMediaGrid(BuildContext context) {
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    final crossAxisCount = isDesktop ? 5 : 3;
    final sortedMedia = _getSortedMedia(_deviceMedia);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Row(
            children: [
              const Spacer(),
              GestureDetector(
                onTap: _pickFiles,
                child: const Text(
                  '+ Browse Custom Location',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),

        Expanded(
          child: GridView.builder(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 1.0,
            ),
            itemCount: sortedMedia.length,
            itemBuilder: (context, index) {
              final item = sortedMedia[index];
              final isSelected = _isMediaSelected(item);
              return MediaThumbnailWidget(
                item: item,
                isSelected: isSelected,
                onToggle: () => _toggleMediaItem(item),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildPermissionRequestCard(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: context.borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 15,
                offset: const Offset(0, 5),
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
                  color: AppColors.primary.withOpacity(0.12),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(Icons.perm_media_rounded, color: AppColors.primary, size: 36),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Media Access Required',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Grant permission to view and select photos, videos, and files directly without opening external file pickers.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: context.textMutedColor,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: _requestPermissionAndReload,
                icon: const Icon(Icons.lock_open_rounded, size: 18),
                label: const Text('Allow Access'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: _pickFiles,
                child: Text(
                  'Or use System File Picker',
                  style: TextStyle(color: context.textSecondaryColor, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyMediaState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.search_off_rounded, size: 54, color: context.textMutedColor),
          const SizedBox(height: 16),
          Text(
            'No $_filterType files found',
            style: TextStyle(
              color: context.textSecondaryColor,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Use the system file picker to select custom locations',
            style: TextStyle(color: context.textMutedColor, fontSize: 13),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _pickFiles,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Browse Files'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyPool(BuildContext context) {
    final isWindows = Platform.isWindows;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isWindows) ...[
              // Windows Drag & Drop Pool Card
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxWidth: 480),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: context.cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppColors.primary.withOpacity(0.4),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withOpacity(0.35),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: Icon(Icons.drag_indicator_rounded, color: Colors.white, size: 38),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Drag & Drop Files Here',
                      style: TextStyle(
                        color: context.textPrimaryColor,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Drag any files or folders from Windows Explorer into this window to stage them in the pool.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.textMutedColor,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: _pickFiles,
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: const Text('Browse Files Traditionally'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Android Empty State
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: AppColors.primary.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: SvgIconWidget(
                    svgPath: AppIcons.folder,
                    size: 42,
                    color: AppColors.primary,
                  ),
                ),
              ).animate().scale(curve: Curves.elasticOut, duration: 600.ms),

              const SizedBox(height: 20),
              Text(
                'No files staged in pool',
                style: TextStyle(
                  color: context.textPrimaryColor,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Browse photos, videos, or installed apps from tabs above\nor pick files from your device storage',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.textMutedColor,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),

              ElevatedButton.icon(
                onPressed: _pickFiles,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Browse Device Files'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildFileGrid(BuildContext context) {
    if (_viewMode == 1) return _buildFileList(context);

    final sortedFiles = _getSortedPool(_selectedFiles);
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isDesktop ? 170 : 140,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 0.95,
      ),
      itemCount: sortedFiles.length,
      itemBuilder: (context, index) {
        final file = sortedFiles[index];
        return _FileGridItem(
          file: file,
          onRemove: () => setState(() => _selectedFiles.removeWhere((f) => f.path == file.path)),
        ).animate().fadeIn(delay: Duration(milliseconds: index * 40)).scale(
          begin: const Offset(0.85, 0.85),
          curve: Curves.easeOutBack,
        );
      },
    );
  }

  Widget _buildFileList(BuildContext context) {
    final sortedFiles = _getSortedPool(_selectedFiles);

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      itemCount: sortedFiles.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final file = sortedFiles[index];
        return _FileListItem(
          file: file,
          onRemove: () => setState(() => _selectedFiles.removeWhere((f) => f.path == file.path)),
        ).animate().fadeIn(delay: Duration(milliseconds: index * 30)).slideX(begin: 0.2);
      },
    );
  }

  Widget _buildFAB() {
    return GestureDetector(
      onTap: _pickFiles,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          gradient: AppColors.primaryGradient,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withOpacity(0.4),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: const Center(
          child: Icon(Icons.add_rounded, color: Colors.white, size: 28),
        ),
      ).animate().scale(
        begin: const Offset(0, 0),
        end: const Offset(1, 1),
        delay: 300.ms,
        curve: Curves.elasticOut,
      ),
    );
  }

  Widget _buildSendBar(BuildContext context) {
    final totalSize = _selectedFiles.fold<int>(
      0, (sum, f) => sum + f.size,
    );

    return Container(
      padding: EdgeInsets.fromLTRB(
        16, 12, 16, 12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: context.surfaceColor,
        border: Border(
          top: BorderSide(color: context.borderColor),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(context.isDarkMode ? 0.35 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_selectedFiles.length} file${_selectedFiles.length != 1 ? 's' : ''} in pool',
                  style: TextStyle(
                    color: context.textPrimaryColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  _formatSize(totalSize),
                  style: TextStyle(
                    color: context.textMutedColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),

          // Clear
          GestureDetector(
            onTap: () => setState(() => _selectedFiles.clear()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.borderColor),
              ),
              child: Text(
                'Clear',
                style: TextStyle(
                  color: context.textSecondaryColor,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),

          const SizedBox(width: 10),

          // Send button (supports direct continuous transfer if already paired with a device)
          Builder(
            builder: (ctx) {
              final connectionState = ref.watch(connectionStateProvider);
              final activeTargetIp = connectionState.connectedDeviceIp;
              final activeTargetName = connectionState.connectedDeviceName ?? 'Connected Device';
              final isDirect = activeTargetIp != null && activeTargetIp.isNotEmpty;

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isDirect)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Tooltip(
                        message: 'Disconnect / Choose another device',
                        child: InkWell(
                          onTap: () {
                            ref.read(connectionStateProvider.notifier).disconnect();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Disconnected from previous session.'),
                                duration: Duration(seconds: 1),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: context.cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: context.borderColor),
                            ),
                            child: const Icon(Icons.swap_horiz_rounded, size: 18, color: AppColors.textMuted),
                          ),
                        ),
                      ),
                    ),
                  GestureDetector(
                    onTap: () async {
                      // Ensure all files have real physical file paths resolved
                      final List<String> paths = [];
                      for (final f in _selectedFiles) {
                        if (f.path.isNotEmpty && await File(f.path).exists()) {
                          paths.add(f.path);
                        } else {
                          MediaItem? found;
                          for (final list in _mediaCache.values) {
                            for (final m in list) {
                              if (m.name == f.name || m.id == f.path) {
                                found = m;
                                break;
                              }
                            }
                            if (found != null) break;
                          }
                          if (found == null) {
                            for (final m in _deviceMedia) {
                              if (m.name == f.name || m.id == f.path) {
                                found = m;
                                break;
                              }
                            }
                          }
                          if (found != null) {
                            final realFile = await found.getFile();
                            if (realFile != null && await realFile.exists()) {
                              paths.add(realFile.path);
                            }
                          } else {
                            paths.add(f.path);
                          }
                        }
                      }

                      final finalPaths = paths.isNotEmpty ? paths : _selectedFiles.map((f) => f.path).toList();
                      if (finalPaths.isEmpty) return;

                      if (isDirect) {
                        // Direct continuous send to the active partner device!
                        final transferId = const Uuid().v4();
                        final profile = ref.read(userProfileProvider);
                        final fileName = p.basename(finalPaths.first);
                        final firstFile = File(finalPaths.first);
                        final fileSize = await firstFile.exists() ? await firstFile.length() : 0;

                        final List<TransferQueueItem> queueItems = [];
                        int totalBatchBytes = 0;
                        for (int i = 0; i < finalPaths.length; i++) {
                          final fp = finalPaths[i];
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
                          receiverName: activeTargetName,
                          status: TransferStatus.inProgress,
                          createdAt: DateTime.now(),
                          direction: TransferDirection.sending,
                          filePath: finalPaths.first,
                          batchId: transferId,
                          batchItems: queueItems,
                        );

                        final transfersNotifier = ref.read(activeTransfersProvider.notifier);
                        final historyNotifier = ref.read(transferHistoryProvider.notifier);
                        transfersNotifier.add(model);

                        final Map<String, String> pathByName = {
                          for (final fp in finalPaths) p.basename(fp): fp,
                        };
                        final Map<String, int> sizeByName = {
                          for (final item in queueItems) item.fileName: item.fileSize,
                        };

                        bool transferFailed = false;
                        ref.read(transferServiceProvider).sendFiles(
                          filePaths: finalPaths,
                          targetIp: activeTargetIp,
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
                            transfersNotifier.updateProgress(transferId, sent, total);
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
                              'deviceName': activeTargetName,
                              'filePath': pathByName[fName] ?? finalPaths.first,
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
                              'deviceName': activeTargetName,
                              'filePath': pathByName[fName] ?? finalPaths.first,
                              'speed': 0.0,
                              'errorMessage': err,
                              'timestamp': DateTime.now().toIso8601String(),
                            });
                          },
                          onAllComplete: () {
                            if (!transferFailed) {
                              transfersNotifier.complete(transferId, finalPaths.first);
                            }
                          },
                        );

                        if (!context.mounted) return;
                        context.go('/home/transfer/$transferId');
                      } else {
                        ref.read(selectedFilesProvider.notifier).state = finalPaths;
                        if (!context.mounted) return;
                        context.go('/home/connect');
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                      decoration: BoxDecoration(
                        gradient: AppColors.primaryGradient,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.primary.withOpacity(0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isDirect ? Icons.bolt_rounded : Icons.send_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isDirect ? 'Send to $activeTargetName' : 'Send Pool',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    ).animate().slideY(begin: 1, end: 0, duration: 250.ms, curve: Curves.easeOut);
  }

  Future<void> _pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.any,
        withData: false,
        withReadStream: false,
      );

      if (result != null) {
        final newFiles = result.files
            .where((f) => f.path != null)
            .map((f) => FileItem(
                  name: f.name,
                  path: f.path!,
                  size: f.size,
                  type: _getFileType(f.name),
                ))
            .toList();

        setState(() {
          _selectedFiles = [..._selectedFiles, ...newFiles];
        });
      }
    } catch (e) {
      debugPrint('Error picking files: $e');
    }
  }

  String _getFileType(String name) {
    final ext = name.split('.').last.toLowerCase();
    if (['jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'bmp', 'svg'].contains(ext)) return 'image';
    if (['mp4', 'mkv', 'avi', 'mov', 'wmv', 'flv', 'm4v', 'webm'].contains(ext)) return 'video';
    if (['mp3', 'wav', 'flac', 'aac', 'ogg', 'm4a', 'opus'].contains(ext)) return 'audio';
    if (['pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'txt', 'rtf'].contains(ext)) return 'document';
    if (['apk', 'aab', 'ipa', 'exe', 'msi'].contains(ext)) return 'app';
    if (['zip', 'rar', '7z', 'tar', 'gz', 'bz2'].contains(ext)) return 'archive';
    return 'other';
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}

// ─── File Item Model ─────────────────────────────────────────────────────────

class FileItem {
  final String name;
  final String path;
  final int size;
  final String type;

  const FileItem({
    required this.name,
    required this.path,
    required this.size,
    required this.type,
  });
}

// ─── File Grid Item ───────────────────────────────────────────────────────────

class _FileGridItem extends StatefulWidget {
  final FileItem file;
  final VoidCallback onRemove;

  const _FileGridItem({required this.file, required this.onRemove});

  @override
  State<_FileGridItem> createState() => _FileGridItemState();
}

class _FileGridItemState extends State<_FileGridItem> {
  bool _pressed = false;

  Color get _typeColor {
    switch (widget.file.type) {
      case 'image': return AppColors.fileImage;
      case 'video': return AppColors.fileVideo;
      case 'audio': return AppColors.fileAudio;
      case 'document': return AppColors.fileDocument;
      case 'app': return AppColors.fileApp;
      case 'archive': return AppColors.fileArchive;
      default: return AppColors.fileOther;
    }
  }

  String get _typeIcon {
    switch (widget.file.type) {
      case 'image': return AppIcons.image;
      case 'video': return AppIcons.video;
      case 'audio': return AppIcons.audio;
      case 'document': return AppIcons.document;
      case 'app': return AppIcons.apk;
      case 'archive': return AppIcons.archive;
      default: return AppIcons.file;
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.borderColor),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: _typeColor.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Center(
                        child: SvgIconWidget(
                          svgPath: _typeIcon,
                          size: 24,
                          color: _typeColor,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      widget.file.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.textPrimaryColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _typeColor.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            widget.file.name.split('.').last.toUpperCase(),
                            style: TextStyle(
                              color: _typeColor,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _formatSize(widget.file.size),
                            style: TextStyle(
                              color: context.textMutedColor,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Remove button
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  onTap: widget.onRemove,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: context.baseColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: context.borderColor),
                    ),
                    child: Center(
                      child: SvgIconWidget(
                        svgPath: AppIcons.close,
                        size: 12,
                        color: context.textMutedColor,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}

// ─── File List Item ───────────────────────────────────────────────────────────

class _FileListItem extends StatelessWidget {
  final FileItem file;
  final VoidCallback onRemove;

  const _FileListItem({required this.file, required this.onRemove});

  Color get _typeColor {
    switch (file.type) {
      case 'image': return AppColors.fileImage;
      case 'video': return AppColors.fileVideo;
      case 'audio': return AppColors.fileAudio;
      case 'document': return AppColors.fileDocument;
      case 'app': return AppColors.fileApp;
      case 'archive': return AppColors.fileArchive;
      default: return AppColors.fileOther;
    }
  }

  String get _typeIcon {
    switch (file.type) {
      case 'image': return AppIcons.image;
      case 'video': return AppIcons.video;
      case 'audio': return AppIcons.audio;
      case 'document': return AppIcons.document;
      case 'app': return AppIcons.apk;
      case 'archive': return AppIcons.archive;
      default: return AppIcons.file;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: _typeColor.withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Center(
              child: SvgIconWidget(svgPath: _typeIcon, size: 22, color: _typeColor),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  file.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.textPrimaryColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: _typeColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        file.name.split('.').last.toUpperCase(),
                        style: TextStyle(
                          color: _typeColor,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatSize(file.size),
                      style: TextStyle(
                        color: context.textMutedColor,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onRemove,
            child: SvgIconWidget(
              svgPath: AppIcons.close,
              size: 18,
              color: context.textMutedColor,
            ),
          ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes >= 1024 * 1024) return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }
}

class _ViewToggleButton extends StatelessWidget {
  final String icon;
  final bool isActive;
  final VoidCallback onTap;

  const _ViewToggleButton({
    required this.icon,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary.withOpacity(0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: SvgIconWidget(
          svgPath: icon,
          size: 16,
          color: isActive ? AppColors.primary : context.textMutedColor,
        ),
      ),
    );
  }
}
