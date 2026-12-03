import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../theme/app_theme.dart';

class NetworkStatus {
  final bool isWifiConnected;
  final bool isHotspotActive;
  final bool isEthernet;
  final bool isWifiHardwareOn;
  final String? localIp;

  const NetworkStatus({
    required this.isWifiConnected,
    required this.isHotspotActive,
    required this.isEthernet,
    required this.isWifiHardwareOn,
    this.localIp,
  });

  bool get isReadyForSharing {
    if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      return (localIp != null && localIp!.isNotEmpty) || isWifiConnected || isEthernet;
    }
    return isWifiConnected || isHotspotActive || (localIp != null && localIp!.isNotEmpty);
  }
}

class NetworkCheckService {
  static const MethodChannel _channel = MethodChannel('com.dropx/apps');

  /// Determines if a network interface name belongs to cellular/virtual data
  static bool isCellularInterface(String name) {
    final n = name.toLowerCase();
    return n.startsWith('rmnet') ||
        n.startsWith('ccmni') ||
        n.startsWith('pdp') ||
        n.startsWith('dummy') ||
        n.startsWith('tun') ||
        n.startsWith('tap') ||
        n.startsWith('ppp') ||
        n.startsWith('clat') ||
        n.startsWith('v4-clat') ||
        n.startsWith('v4-rmnet') ||
        n.startsWith('wwan') ||
        n.startsWith('qmap') ||
        n.startsWith('seth') ||
        n.startsWith('radio') ||
        n.startsWith('cellular') ||
        n.startsWith('mobile') ||
        n.startsWith('ipa');
  }

  /// Determines if a network interface is a virtual/hypervisor/VPN adapter (not physical Wi-Fi/LAN)
  static bool isVirtualInterface(String name) {
    final n = name.toLowerCase();
    // Keep Windows Wi-Fi Direct / Mobile Hotspot adapters (192.168.137.1)
    if (n.contains('wi-fi direct') || n.contains('wifi direct')) return false;
    return n.contains('vmware') ||
        n.contains('vmnet') ||
        n.contains('virtual') ||
        n.contains('vbox') ||
        n.contains('hyper-v') ||
        n.contains('vethernet') ||
        n.contains('wsl') ||
        n.contains('docker') ||
        n.contains('bluetooth') ||
        n.contains('npcap') ||
        n.contains('teredo') ||
        n.contains('isatap') ||
        n.contains('loopback');
  }

  /// Physical Wi-Fi / Hotspot / Ethernet adapter priority check
  static bool isPreferredLanInterface(String name) {
    final n = name.toLowerCase();
    return n.contains('wi-fi') ||
        n.contains('wifi') ||
        n.contains('wlan') ||
        n.contains('wireless') ||
        n.contains('ap0') ||
        n.contains('swlan') ||
        n.contains('softap') ||
        n.contains('ethernet') ||
        n.startsWith('eth') ||
        n.startsWith('en');
  }

  /// Acquire Android MulticastLock to allow receiving UDP discovery packets
  static Future<void> acquireMulticastLock() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('acquireMulticastLock');
      } catch (_) {}
    }
  }

  /// Release Android MulticastLock when discovery is stopped
  static Future<void> releaseMulticastLock() async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('releaseMulticastLock');
      } catch (_) {}
    }
  }

  /// Trigger Android MediaStore indexer so photos/videos immediately appear in Gallery
  static Future<void> scanMediaFile(String path) async {
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod('scanMediaFile', {'path': path});
      } catch (_) {}
    }
  }

  /// Check whether the device is currently connected to a local Wi-Fi / Ethernet network
  /// (Explicitly excludes cellular mobile data which cannot do local P2P transfers)
  static Future<bool> isWifiOrEthernetConnected() async {
    try {
      final connectivityResults = await Connectivity().checkConnectivity();
      for (final result in connectivityResults) {
        if (result == ConnectivityResult.wifi || result == ConnectivityResult.ethernet) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  /// Check whether Hotspot is active on this device
  static Future<bool> isHotspotActive() async {
    if (Platform.isAndroid) {
      try {
        final bool? isAp = await _channel.invokeMethod<bool>('isHotspotEnabled');
        if (isAp == true) return true;
      } catch (_) {}
    }

    // Check if network interfaces contain typical local hotspot gateway subnets
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        if (isCellularInterface(iface.name) || isVirtualInterface(iface.name)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.43.') ||
              ip.startsWith('192.168.49.') ||
              ip.startsWith('192.168.50.') ||
              ip.startsWith('192.168.137.')) {
            return true;
          }
        }
      }
    } catch (_) {}

    return false;
  }

  /// Check whether Wi-Fi radio hardware is switched on
  static Future<bool> isWifiHardwareOn() async {
    if (Platform.isAndroid) {
      try {
        final bool? isWifi = await _channel.invokeMethod<bool>('isWifiEnabled');
        if (isWifi != null) return isWifi;
      } catch (_) {}
    }
    return await isWifiOrEthernetConnected();
  }

  /// Get default Wi-Fi / Hotspot gateway IP (e.g. 192.168.43.1)
  static Future<String?> getGatewayIp() async {
    if (Platform.isAndroid) {
      try {
        final gw = await _channel.invokeMethod<String>('getWifiGatewayIp');
        if (gw != null && gw.isNotEmpty && !gw.startsWith('0.')) {
          return gw;
        }
      } catch (_) {}
    }
    // Heuristic gateway derivation from local IP
    final localIp = await getValidLocalIp();
    if (localIp != null) {
      final parts = localIp.split('.');
      if (parts.length == 4) {
        return '${parts[0]}.${parts[1]}.${parts[2]}.1';
      }
    }
    return '192.168.43.1';
  }

  /// Scan nearby Wi-Fi networks (Android only)
  static Future<List<Map<String, dynamic>>> scanNearbyWifi() async {
    if (Platform.isAndroid) {
      try {
        final list = await _channel.invokeMethod<List<dynamic>>('scanNearbyWifi');
        if (list != null) {
          return list.map((item) => Map<String, dynamic>.from(item as Map)).toList();
        }
      } catch (_) {}
    }
    return [];
  }

  /// Get all valid broadcast addresses across all active local network interfaces
  static Future<List<InternetAddress>> getBroadcastAddresses() async {
    final List<InternetAddress> addresses = [
      InternetAddress('255.255.255.255'),
    ];
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        if (isCellularInterface(iface.name) || isVirtualInterface(iface.name)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.')) continue;
          final parts = ip.split('.');
          if (parts.length == 4) {
            final bcastIp = '${parts[0]}.${parts[1]}.${parts[2]}.255';
            try {
              final bcastAddr = InternetAddress(bcastIp);
              if (!addresses.any((a) => a.address == bcastAddr.address)) {
                addresses.add(bcastAddr);
              }
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
    return addresses;
  }

  /// Get detailed current local network status
  static Future<NetworkStatus> getNetworkStatus() async {
    final isWifi = await isWifiOrEthernetConnected();
    final isHotspot = await isHotspotActive();
    final isHardwareOn = await isWifiHardwareOn();
    final localIp = await getValidLocalIp();

    return NetworkStatus(
      isWifiConnected: isWifi,
      isHotspotActive: isHotspot,
      isEthernet: isWifi && Platform.isWindows,
      isWifiHardwareOn: isHardwareOn,
      localIp: localIp,
    );
  }

  /// Find valid local IPv4 for offline transfer (ignores cellular & virtual adapters)
  static Future<String?> getValidLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );

      String? preferred192;
      String? other192;
      String? preferredOther;
      String? fallbackIp;

      for (final iface in interfaces) {
        if (isCellularInterface(iface.name) || isVirtualInterface(iface.name)) continue;
        final isPreferred = isPreferredLanInterface(iface.name);

        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;

          if (ip.startsWith('192.168.')) {
            if (isPreferred) return ip;
            preferred192 ??= ip;
          } else if (ip.startsWith('172.') || ip.startsWith('10.')) {
            if (isPreferred) {
              preferredOther ??= ip;
            } else {
              fallbackIp ??= ip;
            }
          } else {
            other192 ??= ip;
          }
        }
      }
      return preferred192 ?? preferredOther ?? fallbackIp ?? other192;
    } catch (_) {}
    return null;
  }

  /// Returns all active non-cellular, non-virtual local IPv4 addresses
  static Future<List<String>> getAllLocalIps() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final iface in interfaces) {
        if (isCellularInterface(iface.name) || isVirtualInterface(iface.name)) continue;
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          if (!ips.contains(ip)) {
            ips.add(ip);
          }
        }
      }
    } catch (_) {}
    return ips;
  }

  /// Read OS ARP neighbor table to instantly find connected hotspot clients or gateway IPs
  static Future<List<String>> getArpNeighborIps() async {
    final ips = <String>[];
    try {
      if (Platform.isAndroid || Platform.isLinux) {
        final arpFile = File('/proc/net/arp');
        if (await arpFile.exists()) {
          final lines = await arpFile.readAsLines();
          for (final line in lines.skip(1)) {
            final parts = line.trim().split(RegExp(r'\s+'));
            if (parts.length >= 4) {
              final ip = parts[0];
              final flags = parts[2];
              final mac = parts[3];
              // Skip incomplete/zero MAC entries
              if (flags != '0x0' && mac != '00:00:00:00:00:00' && !ip.startsWith('127.')) {
                if (!ips.contains(ip)) ips.add(ip);
              }
            }
          }
        }
      } else if (Platform.isWindows) {
        final result = await Process.run('arp', ['-a']).timeout(const Duration(seconds: 2));
        if (result.exitCode == 0) {
          final output = result.stdout.toString();
          final regex = RegExp(r'\b((?:192\.168|10|172\.(?:1[6-9]|2\d|3[0-1]))\.\d{1,3}\.\d{1,3})\b');
          for (final match in regex.allMatches(output)) {
            final ip = match.group(1);
            if (ip != null && !ip.endsWith('.255') && !ip.endsWith('.0') && !ips.contains(ip)) {
              ips.add(ip);
            }
          }
        }
      }
    } catch (_) {}
    return ips;
  }

  /// Opens Wi-Fi, Hotspot, or Location settings
  static Future<void> openNetworkSettings({bool hotspot = false, bool location = false}) async {
    if (Platform.isAndroid) {
      try {
        if (location) {
          await _channel.invokeMethod('openLocationSettings');
        } else if (hotspot) {
          await _channel.invokeMethod('openHotspotSettings');
        } else {
          await _channel.invokeMethod('openWifiSettings');
        }
      } catch (_) {}
    } else if (Platform.isWindows) {
      try {
        final uri = hotspot ? 'ms-settings:network-mobilehotspot' : 'ms-settings:network-wifi';
        await Process.run('cmd', ['/c', 'start', uri]);
      } catch (_) {}
    }
  }

  /// Shows the network required modal dialog
  static Future<void> showNetworkRequiredDialog(
    BuildContext context, {
    required bool isSender,
    VoidCallback? onRetry,
  }) async {
    return checkAndProceed(
      context,
      isSender: isSender,
      onProceed: onRetry ?? () {},
    );
  }

  /// Checks if network is ready before proceeding, or shows the pre-flight bottom sheet
  static Future<void> checkAndProceed(
    BuildContext context, {
    required bool isSender,
    required VoidCallback onProceed,
  }) async {
    final status = await getNetworkStatus();

    // If already connected to Wi-Fi or hosting a hotspot, proceed immediately
    if (status.isReadyForSharing) {
      onProceed();
      return;
    }

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: context.cardColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            24,
            24,
            24 + MediaQuery.of(ctx).viewInsets.bottom,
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
                child: Center(
                  child: Icon(
                    isSender ? Icons.wifi_find_rounded : Icons.wifi_tethering_rounded,
                    color: AppColors.primary,
                    size: 34,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isSender ? 'Connect to Wi-Fi or Hotspot' : 'Turn on Hotspot or Wi-Fi',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: ctx.textPrimaryColor,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                isSender
                    ? 'To send files, connect to the Receiver\'s Hotspot or ensure both devices are on the same Wi-Fi network. (Cellular mobile data cannot be used for local transfers).'
                    : 'To receive files, turn on your Personal Hotspot (or connect to the same Wi-Fi router) so the sender can discover your device.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: ctx.textMutedColor,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        openNetworkSettings(hotspot: !isSender);
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        side: BorderSide(color: AppColors.primary.withOpacity(0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        isSender ? 'Turn on Wi-Fi' : 'Enable Hotspot',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        onProceed();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'Continue',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }
}
