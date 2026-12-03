import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/providers/app_providers.dart';
import '../../core/services/transfer_service.dart';
import '../../core/models/transfer_model.dart';
import '../../shared/widgets/svg_icon_widget.dart';
import '../../shared/widgets/dropx_logo.dart';
import '../../core/theme/app_icons.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with TickerProviderStateMixin {
  int _selectedIndex = 0;
  late AnimationController _bgController;
  late AnimationController _cardController;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _bgController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);

    _cardController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();
  }

  @override
  void dispose() {
    _bgController.dispose();
    _cardController.dispose();
    super.dispose();
  }

  void _onSendTapped(BuildContext context) {
    context.go('/home/send');
  }

  void _onReceiveTapped(BuildContext context) {
    context.go('/home/receive');
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    final size = MediaQuery.of(context).size;
    final isDesktop = size.width >= 800 || Platform.isWindows;

    return Scaffold(
      backgroundColor: context.baseColor,
      body: isDesktop
          ? _buildDesktopLayout(context, profile, size)
          : _buildMobileLayout(context, profile, size),
    );
  }

  // ─── Desktop Layout ────────────────────────────────────────────────────────

  Widget _buildDesktopLayout(BuildContext context, UserProfile profile, Size size) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _isDragging = true),
      onDragExited: (_) => setState(() => _isDragging = false),
      onDragDone: (details) async {
        setState(() => _isDragging = false);
        // Stage files directly into selected pool and go to send
        final paths = details.files.map((f) => f.path).whereType<String>().toList();
        if (paths.isNotEmpty) {
          ref.read(selectedFilesProvider.notifier).state = paths;
          context.go('/home/send');
        }
      },
      child: Stack(
        children: [
          Row(
            children: [
              // Desktop Left Sidebar Navigation
              _buildDesktopSidebar(context, profile),

              // Main Content Area
              Expanded(
                child: Stack(
                  children: [
                    _buildAnimatedBackground(size),
                    SafeArea(
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1040),
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildDesktopHeader(context, profile),
                                _buildActiveTransferBanner(context),
                                const SizedBox(height: 28),
                                _buildActionCardsRow(context, isDesktop: true),
                                const SizedBox(height: 20),
                                _buildDesktopDropZone(context),
                                const SizedBox(height: 28),
                                _buildQuickStats(context),
                                const SizedBox(height: 28),
                                _buildRecentTransfers(context),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          if (_isDragging) _buildDesktopDragOverlay(context),
        ],
      ),
    );
  }

  Widget _buildDesktopSidebar(BuildContext context, UserProfile profile) {
    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: context.isDarkMode ? AppColors.bgModal : Colors.white,
        border: Border(
          right: BorderSide(color: context.borderColor),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Logo & Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                const DropXLogo(size: 42, borderRadius: 10, showGlow: false),
                const SizedBox(width: 12),
                ShaderMask(
                  shaderCallback: (bounds) => AppColors.primaryGradient.createShader(bounds),
                  child: const Text(
                    'DropX',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 32),

          // Nav Items
          _buildSidebarNavItem(
            icon: AppIcons.home,
            label: 'Dashboard',
            isActive: _selectedIndex == 0,
            onTap: () => setState(() => _selectedIndex = 0),
          ),
          const SizedBox(height: 6),
          _buildSidebarNavItem(
            icon: AppIcons.send,
            label: 'Send Files',
            isActive: false,
            onTap: () => _onSendTapped(context),
          ),
          const SizedBox(height: 6),
          _buildSidebarNavItem(
            icon: AppIcons.receive,
            label: 'Receive Files',
            isActive: false,
            onTap: () => _onReceiveTapped(context),
          ),
          const SizedBox(height: 6),
          _buildSidebarNavItem(
            icon: AppIcons.history,
            label: 'Transfer History',
            isActive: false,
            onTap: () => context.go('/home/history'),
          ),
          const SizedBox(height: 6),
          _buildSidebarNavItem(
            icon: AppIcons.settings,
            label: 'Settings',
            isActive: false,
            onTap: () => context.go('/home/settings'),
          ),

          const Spacer(),

          // Theme Switcher Button
          Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(appSettingsProvider);
              final isDark = settings.themeMode == ThemeMode.dark ||
                  (settings.themeMode == ThemeMode.system &&
                      MediaQuery.platformBrightnessOf(context) == Brightness.dark);
              return GestureDetector(
                onTap: () {
                  final newMode = isDark ? ThemeMode.light : ThemeMode.dark;
                  ref.read(appSettingsProvider.notifier).setThemeMode(newMode);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.baseColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                        size: 18,
                        color: isDark ? const Color(0xFFFFBB38) : AppColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        isDark ? 'Light Theme' : 'Dark Theme',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: context.textPrimaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 12),

          // User Profile Card
          GestureDetector(
            onTap: () => context.go('/home/profile'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: context.baseColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.borderColor),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: AppColors.primaryGradient,
                    ),
                    child: Center(
                      child: Text(
                        profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'M',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.textPrimaryColor,
                          ),
                        ),
                        Text(
                          'Profile & Devices',
                          style: TextStyle(
                            fontSize: 10,
                            color: context.textMutedColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarNavItem({
    required String icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary.withOpacity(0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: isActive
              ? Border.all(color: AppColors.primary.withOpacity(0.3))
              : null,
        ),
        child: Row(
          children: [
            SvgIconWidget(
              svgPath: icon,
              size: 18,
              color: isActive ? AppColors.primary : context.textSecondaryColor,
            ),
            const SizedBox(width: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? AppColors.primary : context.textPrimaryColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopHeader(BuildContext context, UserProfile profile) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Share Anything, Anywhere',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: context.textPrimaryColor,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Zero cloud dependencies. Direct peer-to-peer Wi-Fi transfer at up to 50 MB/s.',
              style: TextStyle(
                fontSize: 14,
                color: context.textMutedColor,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesktopDropZone(BuildContext context) {
    return GestureDetector(
      onTap: () => _onSendTapped(context),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppColors.primary.withOpacity(0.35),
            width: 1.5,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Icon(Icons.file_upload_outlined, color: AppColors.primary, size: 28),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Drag & Drop Files Here to Send',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: context.textPrimaryColor,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Drop any files or folders from Windows Explorer directly to stage them into the transfer pool',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.textMutedColor,
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () => _onSendTapped(context),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: const Text('Open Pool'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDesktopDragOverlay(BuildContext context) {
    return Container(
      color: Colors.black.withOpacity(0.7),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(40),
          decoration: BoxDecoration(
            color: context.cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.primary, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.download_rounded, color: AppColors.primary, size: 54),
              const SizedBox(height: 16),
              Text(
                'Drop files to start transfer',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: context.textPrimaryColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── Mobile Layout ─────────────────────────────────────────────────────────

  Widget _buildMobileLayout(BuildContext context, UserProfile profile, Size size) {
    return Stack(
      children: [
        _buildAnimatedBackground(size),
        SafeArea(
          child: Column(
            children: [
              _buildTopBar(profile, context),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildActiveTransferBanner(context),
                      _buildMobileHeroSection(context),
                      const SizedBox(height: 28),
                      _buildQuickStats(context),
                      const SizedBox(height: 28),
                      _buildRecentTransfers(context),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        // Mobile Bottom Navigation
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: _buildBottomNav(context),
        ),
      ],
    );
  }

  Widget _buildTopBar(UserProfile profile, BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Row(
        children: [
          Row(
            children: [
              const DropXLogo(size: 44, borderRadius: 11, showGlow: false),
              const SizedBox(width: 10),
              ShaderMask(
                shaderCallback: (bounds) => AppColors.primaryGradient.createShader(bounds),
                child: const Text(
                  'DropX',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),

          // Profile avatar
          GestureDetector(
            onTap: () => context.go('/home/profile'),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.primaryGradient,
                border: Border.all(
                  color: AppColors.primary.withOpacity(0.4),
                  width: 1.5,
                ),
              ),
              child: Center(
                child: Text(
                  profile.name.isNotEmpty ? profile.name[0].toUpperCase() : 'M',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(width: 8),

          // Theme Toggle
          Consumer(
            builder: (context, ref, _) {
              final settings = ref.watch(appSettingsProvider);
              final isDark = settings.themeMode == ThemeMode.dark ||
                  (settings.themeMode == ThemeMode.system &&
                      MediaQuery.platformBrightnessOf(context) == Brightness.dark);
              return GestureDetector(
                onTap: () {
                  final newMode = isDark ? ThemeMode.light : ThemeMode.dark;
                  ref.read(appSettingsProvider.notifier).setThemeMode(newMode);
                },
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.cardColor,
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Center(
                    child: Icon(
                      isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      size: 18,
                      color: isDark ? const Color(0xFFFFBB38) : AppColors.primary,
                    ),
                  ),
                ),
              );
            },
          ),

          const SizedBox(width: 8),

          // Settings
          GestureDetector(
            onTap: () => context.go('/home/settings'),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.cardColor,
                border: Border.all(color: context.borderColor),
              ),
              child: Center(
                child: SvgIconWidget(
                  svgPath: AppIcons.settings,
                  size: 18,
                  color: context.textSecondaryColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileHeroSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Share Anything,',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: context.textPrimaryColor,
            letterSpacing: -0.8,
            height: 1.1,
          ),
        ),
        ShaderMask(
          shaderCallback: (bounds) => AppColors.primaryGradient.createShader(bounds),
          child: const Text(
            'Anywhere.',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.8,
              height: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'No internet. No limits. Blazing fast.',
          style: TextStyle(
            fontSize: 13,
            color: context.textMutedColor,
          ),
        ),
        const SizedBox(height: 24),
        _buildActionCardsRow(context, isDesktop: false),
        const SizedBox(height: 12),
        _ConnectCard(onTap: () => context.go('/home/connect')),
      ],
    );
  }

  Widget _buildActionCardsRow(BuildContext context, {required bool isDesktop}) {
    return Row(
      children: [
        Expanded(
          child: _ActionCard(
            label: 'Send',
            subtitle: 'Share files',
            iconPath: AppIcons.send,
            gradient: AppColors.sendGradient,
            onTap: () => _onSendTapped(context),
            delay: 300,
            isDesktop: isDesktop,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _ActionCard(
            label: 'Receive',
            subtitle: 'Accept files',
            iconPath: AppIcons.receive,
            gradient: AppColors.receiveGradient,
            onTap: () => _onReceiveTapped(context),
            delay: 400,
            isDesktop: isDesktop,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveTransferBanner(BuildContext context) {
    final activeTransfers = ref.watch(activeTransfersProvider);
    final active = activeTransfers.where((t) => t.isActive).lastOrNull;
    if (active == null) return const SizedBox.shrink();

    final isSending = active.direction == TransferDirection.sending;
    final pct = (active.progress * 100).toInt();

    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 16),
      child: InkWell(
        onTap: () => context.go('/home/transfer/${active.id}'),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.primary.withOpacity(0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      value: active.progress > 0 && active.progress < 1 ? active.progress : null,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${isSending ? 'Sending' : 'Receiving'}: ${active.fileName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: context.textPrimaryColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$pct% • ${active.speedLabel}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      'View',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: active.progress.clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: context.borderColor,
                  valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickStats(BuildContext context) {
    final history = ref.watch(transferHistoryProvider);
    final sentCount = history.where((e) => e['direction'] == 'sending' && e['status'] == 'completed').length;
    final receivedCount = history.where((e) => e['direction'] == 'receiving' && e['status'] == 'completed').length;
    final speeds = history
        .where((e) => e['status'] == 'completed' && (e['speed'] as num? ?? 0) > 0)
        .map((e) => (e['speed'] as num).toDouble())
        .toList();
    final avgSpeedText = speeds.isEmpty
        ? 'N/A'
        : '${(speeds.reduce((a, b) => a + b) / speeds.length).toStringAsFixed(1)} MB/s';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Overview',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: context.textPrimaryColor,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: 'Sent',
                value: '$sentCount',
                unit: sentCount == 1 ? 'file' : 'files',
                iconPath: AppIcons.send,
                color: AppColors.primary,
                delay: 450,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatCard(
                label: 'Received',
                value: '$receivedCount',
                unit: receivedCount == 1 ? 'file' : 'files',
                iconPath: AppIcons.receive,
                color: AppColors.accent,
                delay: 500,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatCard(
                label: 'Speed',
                value: avgSpeedText,
                unit: speeds.isEmpty ? 'avg' : '',
                iconPath: AppIcons.speed,
                color: AppColors.secondary,
                delay: 550,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRecentTransfers(BuildContext context) {
    final history = ref.watch(transferHistoryProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Recent Transfers',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: context.textPrimaryColor,
                letterSpacing: -0.3,
              ),
            ),
            if (history.isNotEmpty)
              GestureDetector(
                onTap: () => context.go('/home/history'),
                child: const Text(
                  'See All',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (history.isEmpty)
          _EmptyHistoryPlaceholder()
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: history.take(3).length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = history[index];
              return _TransferHistoryItem(item: item);
            },
          ),
      ],
    );
  }

  Widget _buildAnimatedBackground(Size size) {
    return AnimatedBuilder(
      animation: _bgController,
      builder: (_, __) {
        return Container(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(
                -0.5 + _bgController.value * 1.0,
                -0.8 + _bgController.value * 0.3,
              ),
              radius: 1.8,
              colors: [
                AppColors.primary.withOpacity(0.04),
                AppColors.secondary.withOpacity(0.02),
                context.baseColor,
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.cardColor,
        border: Border(
          top: BorderSide(color: context.borderColor),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(context.isDarkMode ? 0.3 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              _NavItem(
                icon: AppIcons.home,
                label: 'Home',
                isSelected: _selectedIndex == 0,
                onTap: () => setState(() => _selectedIndex = 0),
              ),
              _NavItem(
                icon: AppIcons.history,
                label: 'History',
                isSelected: _selectedIndex == 1,
                onTap: () => context.go('/home/history'),
              ),
              _NavItem(
                icon: AppIcons.folder,
                label: 'Files',
                isSelected: _selectedIndex == 2,
                onTap: () => context.go('/home/send'),
              ),
              _NavItem(
                icon: AppIcons.settings,
                label: 'Settings',
                isSelected: _selectedIndex == 3,
                onTap: () => context.go('/home/settings'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Action Card ─────────────────────────────────────────────────────────────

class _ActionCard extends StatefulWidget {
  final String label;
  final String subtitle;
  final String iconPath;
  final Gradient gradient;
  final VoidCallback onTap;
  final int delay;
  final bool isDesktop;

  const _ActionCard({
    required this.label,
    required this.subtitle,
    required this.iconPath,
    required this.gradient,
    required this.onTap,
    required this.delay,
    this.isDesktop = false,
  });

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  bool _pressed = false;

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
        scale: _pressed ? 0.97 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          constraints: BoxConstraints(minHeight: widget.isDesktop ? 120 : 114),
          decoration: BoxDecoration(
            gradient: widget.gradient,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: (widget.gradient as LinearGradient)
                    .colors
                    .first
                    .withOpacity(0.3),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -10,
                top: -10,
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withOpacity(0.08),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Center(
                        child: SvgIconWidget(
                          svgPath: widget.iconPath,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      widget.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.75),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Connect Card ────────────────────────────────────────────────────────────

class _ConnectCard extends StatelessWidget {
  final VoidCallback onTap;

  const _ConnectCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.borderColor),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: SvgIconWidget(
                  svgPath: AppIcons.radar,
                  size: 18,
                  color: AppColors.primary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Connect to Device',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.textPrimaryColor,
                    ),
                  ),
                  Text(
                    'Scan QR or enter IP to connect directly',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.textMutedColor,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: context.textMutedColor),
          ],
        ),
      ),
    );
  }
}

// ─── Stat Card ───────────────────────────────────────────────────────────────

class _StatCard extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final String iconPath;
  final Color color;
  final int delay;

  const _StatCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.iconPath,
    required this.color,
    required this.delay,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: context.textMutedColor,
                ),
              ),
              SvgIconWidget(svgPath: iconPath, size: 14, color: color),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: context.textPrimaryColor,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 11,
                  color: context.textMutedColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ─── History Item ────────────────────────────────────────────────────────────

class _TransferHistoryItem extends StatelessWidget {
  final Map<String, dynamic> item;

  const _TransferHistoryItem({required this.item});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withOpacity(0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: SvgIconWidget(
                svgPath: AppIcons.file,
                size: 18,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['fileName'] as String? ?? 'Transfer item',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.textPrimaryColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  item['size'] as String? ?? '',
                  style: TextStyle(
                    color: context.textMutedColor,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppColors.success.withOpacity(0.1),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'Done',
              style: TextStyle(
                color: AppColors.success,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Empty History Placeholder ───────────────────────────────────────────────

class _EmptyHistoryPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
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
              color: AppColors.primary.withOpacity(0.08),
              shape: BoxShape.circle,
            ),
            child: Center(
              child: SvgIconWidget(
                svgPath: AppIcons.history,
                size: 22,
                color: context.textMutedColor,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No recent transfers',
                  style: TextStyle(
                    color: context.textPrimaryColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Transfers you send or receive will appear here',
                  style: TextStyle(
                    color: context.textMutedColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Nav Item (Mobile) ───────────────────────────────────────────────────────

class _NavItem extends StatelessWidget {
  final String icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _NavItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.primary.withOpacity(0.15)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SvgIconWidget(
                  svgPath: icon,
                  size: 20,
                  color: isSelected ? AppColors.primary : context.textMutedColor,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: isSelected ? AppColors.primary : context.textMutedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
