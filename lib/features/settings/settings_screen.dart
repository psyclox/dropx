import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_icons.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../shared/widgets/dropx_logo.dart';
import '../../core/providers/app_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);

    return Scaffold(
      backgroundColor: context.baseColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 20),
                    _buildSection(
                      context,
                      title: 'Appearance',
                      children: [
                        _SettingsTile(
                          icon: AppIcons.settings,
                          iconColor: AppColors.primary,
                          title: 'Theme Mode',
                          subtitle: settings.themeMode == ThemeMode.light
                              ? 'Light Theme'
                              : settings.themeMode == ThemeMode.dark
                                  ? 'Dark Theme'
                                  : 'System Default',
                          trailing: DropdownButton<ThemeMode>(
                            value: settings.themeMode,
                            underline: const SizedBox(),
                            dropdownColor: context.cardColor,
                            style: TextStyle(
                              color: context.textPrimaryColor,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: ThemeMode.dark,
                                child: Text('Dark'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.light,
                                child: Text('Light'),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.system,
                                child: Text('System'),
                              ),
                            ],
                            onChanged: (mode) {
                              if (mode != null) {
                                ref.read(appSettingsProvider.notifier).setThemeMode(mode);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _buildSection(
                      context,
                      title: 'Transfers',
                      children: [
                        _SettingsTile(
                          icon: AppIcons.check,
                          iconColor: AppColors.success,
                          title: 'Auto Accept',
                          subtitle: 'Automatically accept incoming transfers',
                          trailing: Switch(
                            value: settings.autoAccept,
                            activeColor: AppColors.primary,
                            onChanged: (_) => ref.read(appSettingsProvider.notifier).toggle('autoAccept'),
                          ),
                        ),
                        _SettingsTile(
                          icon: AppIcons.speed,
                          iconColor: AppColors.primary,
                          title: 'Show Transfer Speed',
                          subtitle: 'Display real-time transfer speed',
                          trailing: Switch(
                            value: settings.showTransferSpeed,
                            activeColor: AppColors.primary,
                            onChanged: (_) => ref.read(appSettingsProvider.notifier).toggle('showSpeed'),
                          ),
                        ),
                        _SettingsTile(
                          icon: AppIcons.wifi,
                          iconColor: AppColors.info,
                          title: 'WiFi Hotspot Mode',
                          subtitle: 'Only transfer over WiFi hotspot',
                          trailing: Switch(
                            value: settings.wifiOnlyMode,
                            activeColor: AppColors.primary,
                            onChanged: (_) => ref.read(appSettingsProvider.notifier).toggle('wifiOnly'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _buildSection(
                      context,
                      title: 'Storage',
                      children: [
                        _SettingsTile(
                          icon: AppIcons.folder,
                          iconColor: AppColors.fileDocument,
                          title: 'Save Location',
                          subtitle: settings.receiveSavePath.isEmpty
                              ? 'Downloads/DropX (default)'
                              : settings.receiveSavePath,
                          onTap: () => _pickSavePath(context, ref),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: context.textMutedColor,
                          ),
                        ),
                        _SettingsTile(
                          icon: AppIcons.storage,
                          iconColor: AppColors.secondary,
                          title: 'Storage Usage',
                          subtitle: 'Incoming files saved to DropX folder',
                          onTap: () {},
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: context.textMutedColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _buildSection(
                      context,
                      title: 'About DropX',
                      children: [
                        _SettingsTile(
                          icon: AppIcons.info,
                          iconColor: AppColors.primaryLight,
                          title: 'About',
                          subtitle: 'Version $kAppVersion • Offline P2P Engine',
                          onTap: () => _showAboutDialog(context),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: context.textMutedColor,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
                child: SvgIconWidget(
                  svgPath: AppIcons.back,
                  size: 18,
                  color: context.textSecondaryColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Text(
            'Settings',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: context.textPrimaryColor,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ).animate().fadeIn(duration: 300.ms),
    );
  }

  Widget _buildSection(BuildContext context, {required String title, required List<Widget> children}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            title.toUpperCase(),
            style: TextStyle(
              color: context.textMutedColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: context.borderColor),
          ),
          child: Column(
            children: children.asMap().entries.map((entry) {
              final isLast = entry.key == children.length - 1;
              return Column(
                children: [
                  entry.value,
                  if (!isLast)
                    Divider(
                      height: 1,
                      indent: 56,
                      endIndent: 16,
                      color: context.borderColor,
                    ),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    ).animate().fadeIn(delay: 100.ms).slideY(begin: 0.1);
  }

  Future<void> _pickSavePath(BuildContext context, WidgetRef ref) async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path != null) {
      ref.read(appSettingsProvider.notifier).update(
        ref.read(appSettingsProvider).copyWith(receiveSavePath: path),
      );
    }
  }

  void _showAboutDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: ctx.cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(top: BorderSide(color: ctx.borderColor, width: 1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: ctx.borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 24),
            const DropXLogo(
              size: 68,
              borderRadius: 18,
              showGlow: false,
            ),
            const SizedBox(height: 16),
            Text(
              'DropX',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: ctx.textPrimaryColor,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'Ultra-fast Offline P2P Sharing',
              style: TextStyle(
                fontSize: 13,
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'v$kAppVersion • Android & Windows Client',
              style: TextStyle(
                fontSize: 11,
                color: ctx.textMutedColor,
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'Close',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

class _SettingsTile extends StatefulWidget {
  final String icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  State<_SettingsTile> createState() => _SettingsTileState();
}

class _SettingsTileState extends State<_SettingsTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap != null ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.onTap != null ? (_) {
        setState(() => _pressed = false);
        widget.onTap!();
      } : null,
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 100),
        color: _pressed ? context.borderColor.withOpacity(0.3) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: widget.iconColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: SvgIconWidget(svgPath: widget.icon, size: 18, color: widget.iconColor),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: TextStyle(
                      color: context.textPrimaryColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.subtitle,
                    style: TextStyle(
                      color: context.textMutedColor,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 8),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
