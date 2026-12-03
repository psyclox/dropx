import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../services/storage_service.dart';

// ─── App State ──────────────────────────────────────────────────────────────

final sharedPreferencesProvider = FutureProvider<SharedPreferences>((ref) async {
  return SharedPreferences.getInstance();
});

// ─── Device Profile ─────────────────────────────────────────────────────────

final deviceNameProvider = StateProvider<String>((ref) {
  return 'My Device';
});

final deviceIdProvider = Provider<String>((ref) {
  return const Uuid().v4();
});

final userProfileProvider = StateNotifierProvider<UserProfileNotifier, UserProfile>((ref) {
  return UserProfileNotifier();
});

class UserProfile {
  final String name;
  final String deviceId;
  final String avatarColor;
  final String savePath;
  
  const UserProfile({
    required this.name,
    required this.deviceId,
    required this.avatarColor,
    required this.savePath,
  });
  
  UserProfile copyWith({
    String? name,
    String? deviceId,
    String? avatarColor,
    String? savePath,
  }) {
    return UserProfile(
      name: name ?? this.name,
      deviceId: deviceId ?? this.deviceId,
      avatarColor: avatarColor ?? this.avatarColor,
      savePath: savePath ?? this.savePath,
    );
  }
}

class UserProfileNotifier extends StateNotifier<UserProfile> {
  UserProfileNotifier() : super(UserProfile(
    name: 'My Device',
    deviceId: const Uuid().v4(),
    avatarColor: '#4F6EFF',
    savePath: '',
  )) {
    _load();
  }
  
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = state.copyWith(
      name: prefs.getString('profile_name') ?? 'My Device',
      deviceId: prefs.getString('device_id') ?? const Uuid().v4(),
      avatarColor: prefs.getString('avatar_color') ?? '#4F6EFF',
      savePath: prefs.getString('save_path') ?? '',
    );
  }
  
  Future<void> updateName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('profile_name', name);
    state = state.copyWith(name: name);
  }
  
  Future<void> updateAvatarColor(String color) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('avatar_color', color);
    state = state.copyWith(avatarColor: color);
  }
  
  Future<void> updateSavePath(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('save_path', path);
    state = state.copyWith(savePath: path);
  }
}

// ─── App Settings ────────────────────────────────────────────────────────────

final appSettingsProvider = StateNotifierProvider<AppSettingsNotifier, AppSettings>((ref) {
  return AppSettingsNotifier();
});

class AppSettings {
  final bool autoAccept;
  final bool showNotifications;
  final bool soundEnabled;
  final bool keepScreenOn;
  final bool wifiOnlyMode;
  final String receiveSavePath;
  final bool showTransferSpeed;
  final ThemeMode themeMode;
  
  const AppSettings({
    this.autoAccept = false,
    this.showNotifications = true,
    this.soundEnabled = true,
    this.keepScreenOn = true,
    this.wifiOnlyMode = false,
    this.receiveSavePath = '',
    this.showTransferSpeed = true,
    this.themeMode = ThemeMode.dark,
  });
  
  AppSettings copyWith({
    bool? autoAccept,
    bool? showNotifications,
    bool? soundEnabled,
    bool? keepScreenOn,
    bool? wifiOnlyMode,
    String? receiveSavePath,
    bool? showTransferSpeed,
    ThemeMode? themeMode,
  }) {
    return AppSettings(
      autoAccept: autoAccept ?? this.autoAccept,
      showNotifications: showNotifications ?? this.showNotifications,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      wifiOnlyMode: wifiOnlyMode ?? this.wifiOnlyMode,
      receiveSavePath: receiveSavePath ?? this.receiveSavePath,
      showTransferSpeed: showTransferSpeed ?? this.showTransferSpeed,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier() : super(const AppSettings()) {
    _load();
  }
  
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final themeStr = prefs.getString('theme_mode') ?? 'dark';
    ThemeMode loadedTheme;
    switch (themeStr) {
      case 'light':
        loadedTheme = ThemeMode.light;
        break;
      case 'system':
        loadedTheme = ThemeMode.system;
        break;
      default:
        loadedTheme = ThemeMode.dark;
    }

    String defaultPath = prefs.getString('receive_path') ?? '';
    if (defaultPath.isEmpty) {
      defaultPath = await StorageService.getDropXDirectoryPath();
    }

    state = AppSettings(
      autoAccept: prefs.getBool('auto_accept') ?? false,
      showNotifications: prefs.getBool('show_notifications') ?? true,
      soundEnabled: prefs.getBool('sound_enabled') ?? true,
      keepScreenOn: prefs.getBool('keep_screen_on') ?? true,
      wifiOnlyMode: prefs.getBool('wifi_only') ?? false,
      receiveSavePath: defaultPath,
      showTransferSpeed: prefs.getBool('show_speed') ?? true,
      themeMode: loadedTheme,
    );
  }
  
  Future<void> update(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_accept', settings.autoAccept);
    await prefs.setBool('show_notifications', settings.showNotifications);
    await prefs.setBool('sound_enabled', settings.soundEnabled);
    await prefs.setBool('keep_screen_on', settings.keepScreenOn);
    await prefs.setBool('wifi_only', settings.wifiOnlyMode);
    await prefs.setString('receive_path', settings.receiveSavePath);
    await prefs.setBool('show_speed', settings.showTransferSpeed);
    final themeStr = settings.themeMode == ThemeMode.light
        ? 'light'
        : settings.themeMode == ThemeMode.system
            ? 'system'
            : 'dark';
    await prefs.setString('theme_mode', themeStr);
    state = settings;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    await update(state.copyWith(themeMode: mode));
  }

  Future<void> setReceiveSavePath(String path) async {
    await update(state.copyWith(receiveSavePath: path));
  }
  
  void toggle(String key) async {
    switch (key) {
      case 'autoAccept': await update(state.copyWith(autoAccept: !state.autoAccept));
      case 'notifications': await update(state.copyWith(showNotifications: !state.showNotifications));
      case 'sound': await update(state.copyWith(soundEnabled: !state.soundEnabled));
      case 'keepScreen': await update(state.copyWith(keepScreenOn: !state.keepScreenOn));
      case 'wifiOnly': await update(state.copyWith(wifiOnlyMode: !state.wifiOnlyMode));
      case 'showSpeed': await update(state.copyWith(showTransferSpeed: !state.showTransferSpeed));
    }
  }
}

// ─── Transfer History ────────────────────────────────────────────────────────

final transferHistoryProvider = StateNotifierProvider<TransferHistoryNotifier, List<Map<String, dynamic>>>((ref) {
  return TransferHistoryNotifier();
});

class TransferHistoryNotifier extends StateNotifier<List<Map<String, dynamic>>> {
  TransferHistoryNotifier() : super([]) {
    _load();
  }
  
  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final historyJson = prefs.getStringList('transfer_history') ?? [];
    try {
      state = historyJson
          .map((item) => jsonDecode(item) as Map<String, dynamic>)
          .toList();
    } catch (_) {
      state = [];
    }
  }
  
  Future<void> addEntry(Map<String, dynamic> entry) async {
    final id = entry['id'];
    final filtered = id != null ? state.where((e) => e['id'] != id).toList() : state;
    final newHistory = [entry, ...filtered];
    // Keep only last 500 entries
    final trimmed = newHistory.take(500).toList();
    state = trimmed;
    
    final prefs = await SharedPreferences.getInstance();
    final serialized = trimmed.map((e) => jsonEncode(e)).toList();
    await prefs.setStringList('transfer_history', serialized);
  }
  
  Future<void> clearAll() async {
    state = [];
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('transfer_history');
  }
  
  Future<void> removeEntry(String id) async {
    final updated = state.where((e) => e['id'] != id).toList();
    state = updated;
    final prefs = await SharedPreferences.getInstance();
    final serialized = updated.map((e) => jsonEncode(e)).toList();
    await prefs.setStringList('transfer_history', serialized);
  }
}

// ─── Connection State ────────────────────────────────────────────────────────

enum ConnectionMode { hotspot, client, direct, none }

final connectionStateProvider = StateNotifierProvider<ConnectionStateNotifier, ConnectionState>((ref) {
  return ConnectionStateNotifier();
});

class ConnectionState {
  final ConnectionMode mode;
  final String? connectedDeviceIp;
  final String? connectedDeviceName;
  final String? hotspotSsid;
  final bool isReceiving;
  
  const ConnectionState({
    this.mode = ConnectionMode.none,
    this.connectedDeviceIp,
    this.connectedDeviceName,
    this.hotspotSsid,
    this.isReceiving = false,
  });
  
  ConnectionState copyWith({
    ConnectionMode? mode,
    String? connectedDeviceIp,
    String? connectedDeviceName,
    String? hotspotSsid,
    bool? isReceiving,
  }) {
    return ConnectionState(
      mode: mode ?? this.mode,
      connectedDeviceIp: connectedDeviceIp ?? this.connectedDeviceIp,
      connectedDeviceName: connectedDeviceName ?? this.connectedDeviceName,
      hotspotSsid: hotspotSsid ?? this.hotspotSsid,
      isReceiving: isReceiving ?? this.isReceiving,
    );
  }
}

class ConnectionStateNotifier extends StateNotifier<ConnectionState> {
  ConnectionStateNotifier() : super(const ConnectionState());
  
  void setHotspotMode(String ssid) {
    state = state.copyWith(mode: ConnectionMode.hotspot, hotspotSsid: ssid);
  }
  
  void setClientMode(String deviceIp, [String? deviceName]) {
    state = state.copyWith(
      mode: ConnectionMode.client,
      connectedDeviceIp: deviceIp,
      connectedDeviceName: deviceName ?? state.connectedDeviceName,
    );
  }
  
  void setReceiving(bool receiving) {
    state = state.copyWith(isReceiving: receiving);
  }
  
  void disconnect() {
    state = const ConnectionState();
  }
}

// ─── Selected Files for Transfer ───────────────────────────────────────────

final selectedFilesProvider = StateProvider<List<String>>((ref) => []);
