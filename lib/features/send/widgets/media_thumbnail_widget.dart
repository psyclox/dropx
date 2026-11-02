import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/media_picker_service.dart';

class MediaThumbnailWidget extends StatelessWidget {
  final MediaItem item;
  final bool isSelected;
  final VoidCallback onToggle;

  const MediaThumbnailWidget({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onToggle,
  });

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Widget _buildFallbackIcon() {
    return Container(
      color: AppColors.bgCard,
      child: Center(
        child: Icon(
          item.type == 'video'
              ? Icons.videocam_rounded
              : item.type == 'audio'
                  ? Icons.music_note_rounded
                  : item.type == 'document'
                      ? Icons.description_rounded
                      : Icons.image_rounded,
          color: AppColors.textMuted,
          size: 32,
        ),
      ),
    );
  }

  Widget _buildThumbnail() {
    if (item.thumbnailBytes != null) {
      return Image.memory(
        item.thumbnailBytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
      );
    }

    if (item.assetEntity != null) {
      return FutureBuilder<Uint8List?>(
        future: item.getThumbnail(width: 180, height: 180),
        builder: (context, snapshot) {
          if (snapshot.hasData && snapshot.data != null) {
            return Image.memory(
              snapshot.data!,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            );
          }
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Container(
              color: AppColors.bgCard,
              child: const Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: AppColors.primary),
                ),
              ),
            );
          }
          return _buildFallbackIcon();
        },
      );
    }

    if (item.type == 'image' && item.path.isNotEmpty) {
      final f = File(item.path);
      return Image.file(
        f,
        cacheWidth: 180,
        cacheHeight: 180,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _buildFallbackIcon(),
      );
    }

    return _buildFallbackIcon();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.primary : Colors.transparent,
            width: 2.5,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.primary.withOpacity(0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(9.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildThumbnail(),

              // Selection overlay tint
              if (isSelected)
                Container(
                  color: AppColors.primary.withOpacity(0.25),
                ),

              // Video Duration Badge
              if (item.type == 'video' && item.duration > 0)
                Positioned(
                  bottom: 6,
                  left: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 11,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _formatDuration(item.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // Selection Checkmark Circle
              Positioned(
                top: 6,
                right: 6,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected ? AppColors.primary : Colors.black.withOpacity(0.35),
                    border: Border.all(
                      color: Colors.white,
                      width: 1.5,
                    ),
                  ),
                  child: isSelected
                      ? const Center(
                          child: Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 14,
                          ),
                        )
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
