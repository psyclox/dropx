import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:open_filex/open_filex.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_icons.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../core/providers/app_providers.dart';
import '../../core/models/transfer_model.dart';
import '../../core/services/transfer_service.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeTransfers = ref.watch(activeTransfersProvider);
    final persistedEntries = ref.watch(transferHistoryProvider);

    // Merge active session transfers + persisted history entries (deduplicated)
    final Map<String, TransferModel> merged = {};
    for (final t in activeTransfers) {
      merged[t.id] = t;
    }
    for (final item in persistedEntries) {
      final id = item['id'] as String? ?? '';
      if (id.isEmpty || merged.containsKey(id)) continue;
      final dirStr = item['direction'] as String? ?? 'receiving';
      final statusStr = item['status'] as String? ?? 'completed';
      merged[id] = TransferModel(
        id: id,
        fileName: item['fileName'] as String? ?? 'Unknown File',
        fileSize: (item['fileSize'] as num?)?.toInt() ?? 0,
        mimeType: item['mimeType'] as String? ?? 'application/octet-stream',
        senderName: item['deviceName'] as String? ?? 'Unknown Device',
        status: TransferStatus.values.firstWhere(
          (e) => e.name == statusStr,
          orElse: () => TransferStatus.completed,
        ),
        createdAt: item['timestamp'] != null
            ? DateTime.tryParse(item['timestamp'] as String) ?? DateTime.now()
            : DateTime.now(),
        direction: dirStr == 'sending' ? TransferDirection.sending : TransferDirection.receiving,
        filePath: item['filePath'] as String?,
        errorMessage: item['errorMessage'] as String?,
        progress: statusStr == 'completed' ? 1.0 : 0.0,
        speed: (item['speed'] as num?)?.toDouble() ?? 0.0,
      );
    }
    final transfers = merged.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return Scaffold(
      backgroundColor: context.baseColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, transfers),
            _buildSearchBar(),
            _buildTabBar(),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildTransferList(transfers, null),
                  _buildTransferList(transfers, TransferDirection.sending),
                  _buildTransferList(transfers, TransferDirection.receiving),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, List<TransferModel> transfers) {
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
                  'Transfer History',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: context.textPrimaryColor,
                    letterSpacing: -0.3,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: _confirmClearAll,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: context.cardColor,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: context.borderColor),
              ),
              child: const Text(
                'Clear All',
                style: TextStyle(
                  color: AppColors.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ).animate().fadeIn(duration: 300.ms),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          children: [
            const SizedBox(width: 14),
            SvgIconWidget(svgPath: AppIcons.search, size: 18, color: context.textMutedColor),
            Expanded(
              child: TextField(
                onChanged: (val) => setState(() => _searchQuery = val),
                style: TextStyle(color: context.textPrimaryColor, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search transfers...',
                  hintStyle: TextStyle(color: context.textMutedColor),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                ),
              ),
            ),
            if (_searchQuery.isNotEmpty)
              GestureDetector(
                onTap: () => setState(() => _searchQuery = ''),
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: SvgIconWidget(svgPath: AppIcons.close, size: 16, color: AppColors.textMuted),
                ),
              ),
          ],
        ),
      ).animate().fadeIn(delay: 100.ms).slideY(begin: -0.2),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.borderColor),
        ),
        child: TabBar(
          controller: _tabController,
          indicator: BoxDecoration(
            gradient: AppColors.primaryGradient,
            borderRadius: BorderRadius.circular(10),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          labelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFamily: 'Inter',
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFamily: 'Inter',
          ),
          labelColor: Colors.white,
          unselectedLabelColor: context.textMutedColor,
          dividerColor: Colors.transparent,
          tabs: const [
            Tab(text: 'All'),
            Tab(text: 'Sent'),
            Tab(text: 'Received'),
          ],
        ),
      ),
    );
  }

  Widget _buildTransferList(List<TransferModel> allTransfers, TransferDirection? direction) {
    var filtered = direction == null
        ? allTransfers
        : allTransfers.where((t) => t.direction == direction).toList();
    
    if (_searchQuery.isNotEmpty) {
      filtered = filtered.where((t) =>
          t.fileName.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          t.senderName.toLowerCase().contains(_searchQuery.toLowerCase())).toList();
    }

    if (filtered.isEmpty) {
      return _buildEmptyHistory();
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = filtered[index];
        final isReceivedFile = item.direction == TransferDirection.receiving &&
            item.status == TransferStatus.completed &&
            item.filePath != null &&
            item.filePath!.isNotEmpty;

        return _HistoryCard(
          transfer: item,
          onTap: () {
            if (isReceivedFile) {
              _showReceivedFileOptions(context, item);
            } else {
              context.go('/home/transfer/${item.id}');
            }
          },
          onOpenWith: isReceivedFile ? () => _openReceivedFile(context, item.filePath!) : null,
          onDeleteFile: isReceivedFile ? () => _confirmDeleteFile(context, item) : null,
          onDelete: () {
            ref.read(activeTransfersProvider.notifier).remove(item.id);
            ref.read(transferHistoryProvider.notifier).removeEntry(item.id);
          },
        ).animate().fadeIn(delay: Duration(milliseconds: index * 40)).slideY(begin: 0.2);
      },
    );
  }

  Future<void> _openReceivedFile(BuildContext context, String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File no longer exists on device.'),
            backgroundColor: AppColors.error,
          ),
        );
      }
      return;
    }
    try {
      final result = await OpenFilex.open(filePath);
      if (result.type != ResultType.done && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(result.message)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file: $e')),
        );
      }
    }
  }

  void _showReceivedFileOptions(BuildContext context, TransferModel transfer) {
    showModalBottomSheet(
      context: context,
      backgroundColor: context.cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              transfer.fileName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: context.textPrimaryColor,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${transfer.sizeLabel} • From ${transfer.senderName}',
              style: TextStyle(fontSize: 12, color: context.textMutedColor),
            ),
            const SizedBox(height: 18),
            ListTile(
              leading: const Icon(Icons.open_in_new_rounded, color: AppColors.primary),
              title: Text('Open With', style: TextStyle(color: context.textPrimaryColor, fontWeight: FontWeight.w600)),
              subtitle: Text('Choose an app to open this file', style: TextStyle(color: context.textMutedColor, fontSize: 12)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              onTap: () {
                Navigator.pop(ctx);
                if (transfer.filePath != null) {
                  _openReceivedFile(context, transfer.filePath!);
                }
              },
            ),
            const SizedBox(height: 6),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: AppColors.error),
              title: const Text('Delete File', style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600)),
              subtitle: Text('Delete file from device & remove from history', style: TextStyle(color: context.textMutedColor, fontSize: 12)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              onTap: () {
                Navigator.pop(ctx);
                _confirmDeleteFile(context, transfer);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeleteFile(BuildContext context, TransferModel transfer) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardColor,
        title: Text('Delete File?', style: TextStyle(color: context.textPrimaryColor)),
        content: Text(
          'Delete "${transfer.fileName}" from your device storage and transfer history?',
          style: TextStyle(color: context.textSecondaryColor, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              if (transfer.filePath != null) {
                try {
                  final f = File(transfer.filePath!);
                  if (await f.exists()) {
                    await f.delete();
                  }
                } catch (_) {}
              }
              ref.read(activeTransfersProvider.notifier).remove(transfer.id);
              await ref.read(transferHistoryProvider.notifier).removeEntry(transfer.id);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Deleted ${transfer.fileName}')),
                );
              }
            },
            child: const Text('Delete', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyHistory() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: context.cardColor,
              shape: BoxShape.circle,
              border: Border.all(color: context.borderColor),
            ),
            child: Center(
              child: SvgIconWidget(svgPath: AppIcons.history, size: 34, color: context.textMutedColor),
            ),
          ).animate().scale(curve: Curves.elasticOut),
          const SizedBox(height: 16),
          Text(
            'No transfers here',
            style: TextStyle(
              color: context.textSecondaryColor,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your file transfers will appear here',
            style: TextStyle(color: context.textMutedColor, fontSize: 12),
          ),
        ],
      ),
    );
  }

  void _confirmClearAll() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: context.cardColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text('Clear All History?', style: TextStyle(color: context.textPrimaryColor)),
        content: Text(
          'This will remove all transfer records. Files won\'t be deleted.',
          style: TextStyle(color: context.textSecondaryColor),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel', style: TextStyle(color: context.textMutedColor)),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              ref.read(transferHistoryProvider.notifier).clearAll();
            },
            child: const Text('Clear', style: TextStyle(color: AppColors.error)),
          ),
        ],
      ),
    );
  }
}

// ─── History Card ─────────────────────────────────────────────────────────────

class _HistoryCard extends StatefulWidget {
  final TransferModel transfer;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onOpenWith;
  final VoidCallback? onDeleteFile;

  const _HistoryCard({
    required this.transfer,
    required this.onTap,
    required this.onDelete,
    this.onOpenWith,
    this.onDeleteFile,
  });

  @override
  State<_HistoryCard> createState() => _HistoryCardState();
}

class _HistoryCardState extends State<_HistoryCard> {
  bool _pressed = false;

  Color get _statusColor {
    switch (widget.transfer.status) {
      case TransferStatus.completed: return AppColors.success;
      case TransferStatus.failed: return AppColors.error;
      case TransferStatus.inProgress: return AppColors.primary;
      case TransferStatus.verifying: return AppColors.info;
      case TransferStatus.cancelled: return AppColors.warning;
      case TransferStatus.pending: return AppColors.info;
      case TransferStatus.paused: return AppColors.warning;
    }
  }

  String get _statusLabel {
    switch (widget.transfer.status) {
      case TransferStatus.completed: return 'Done';
      case TransferStatus.failed: return 'Failed';
      case TransferStatus.inProgress: return 'Active';
      case TransferStatus.verifying: return 'Verifying';
      case TransferStatus.cancelled: return 'Cancelled';
      case TransferStatus.pending: return 'Pending';
      case TransferStatus.paused: return 'Paused';
    }
  }

  String get _typeIcon {
    final ext = widget.transfer.mimeType.split('/').first;
    switch (ext) {
      case 'image': return AppIcons.image;
      case 'video': return AppIcons.video;
      case 'audio': return AppIcons.audio;
      case 'application': return AppIcons.file;
      default: return AppIcons.file;
    }
  }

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
        scale: _pressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Dismissible(
          key: Key(widget.transfer.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 20),
            decoration: BoxDecoration(
              color: AppColors.error.withOpacity(0.1),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.error.withOpacity(0.3)),
            ),
            child: SvgIconWidget(svgPath: AppIcons.delete, size: 22, color: AppColors.error),
          ),
          onDismissed: (_) => widget.onDelete(),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: context.borderColor),
            ),
            child: Row(
              children: [
                // File type icon
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _statusColor.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: SvgIconWidget(svgPath: _typeIcon, size: 24, color: _statusColor),
                      ),
                      Positioned(
                        bottom: 2,
                        right: 2,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: context.baseColor,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: SvgIconWidget(
                              svgPath: widget.transfer.direction == TransferDirection.sending
                                  ? AppIcons.send : AppIcons.receive,
                              size: 10,
                              color: _statusColor,
                            ),
                          ),
                        ),
                      ),
                      if (widget.onOpenWith != null || widget.onDeleteFile != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.onOpenWith != null)
                              Tooltip(
                                message: 'Open With',
                                child: InkWell(
                                  onTap: widget.onOpenWith,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.open_in_new_rounded, size: 15, color: AppColors.primary),
                                  ),
                                ),
                              ),
                            if (widget.onOpenWith != null && widget.onDeleteFile != null)
                              const SizedBox(width: 6),
                            if (widget.onDeleteFile != null)
                              Tooltip(
                                message: 'Delete File',
                                child: InkWell(
                                  onTap: widget.onDeleteFile,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.error.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.error),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.transfer.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.textPrimaryColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text(
                            widget.transfer.sizeLabel,
                            style: TextStyle(
                              color: context.textMutedColor,
                              fontSize: 11,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 3,
                            height: 3,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.textMutedColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            widget.transfer.senderName,
                            style: TextStyle(
                              color: context.textMutedColor,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      if (widget.onOpenWith != null || widget.onDeleteFile != null) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.onOpenWith != null)
                              Tooltip(
                                message: 'Open With',
                                child: InkWell(
                                  onTap: widget.onOpenWith,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.open_in_new_rounded, size: 15, color: AppColors.primary),
                                  ),
                                ),
                              ),
                            if (widget.onOpenWith != null && widget.onDeleteFile != null)
                              const SizedBox(width: 6),
                            if (widget.onDeleteFile != null)
                              Tooltip(
                                message: 'Delete File',
                                child: InkWell(
                                  onTap: widget.onDeleteFile,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: AppColors.error.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Icon(Icons.delete_outline_rounded, size: 15, color: AppColors.error),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _statusColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _statusColor.withOpacity(0.2)),
                      ),
                      child: Text(
                        _statusLabel,
                        style: TextStyle(
                          color: _statusColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (widget.transfer.isActive) ...[
                      const SizedBox(height: 6),
                      SizedBox(
                        width: 60,
                        child: LinearProgressIndicator(
                          value: widget.transfer.progress,
                          backgroundColor: context.borderColor,
                          color: AppColors.primary,
                          minHeight: 2,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
