<div align="center">
  <img src="assets/dropx_logo.png" alt="DropX Logo" width="96" height="96" />
  <h1>DropX</h1>
  <p><strong>Share Anything, Anywhere — Zero cloud dependencies.</strong></p>
  <p>
    <img src="https://img.shields.io/badge/Version-1.1.2%20(Build%2013)-6C5CE7?style=for-the-badge" alt="Version" />
    <img src="https://img.shields.io/badge/Platform-Android%20%7C%20Windows-01B8D9?style=for-the-badge" alt="Platforms" />
    <img src="https://img.shields.io/badge/Flutter-3.x-48D7F9?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
  </p>
</div>

---

## Overview

**DropX** is an offline-first peer-to-peer file sharing application built with Flutter for **Android** and **Windows**. It transfers photos, videos, audio, documents, APKs, and folders directly over local Wi-Fi or Mobile Hotspot with no internet connection or cloud servers required.

---

## Key Features

- **Cross-Platform Offline Sharing**: Seamless transfers between **Android ↔ Android**, **Android ↔ Windows**, and **Windows ↔ Windows**.
- **Multi-Layer Device Discovery**:
  - UDP broadcast discovery (`49153`) with Android `MulticastLock`.
  - Active HTTP `/ping` (`49152`) probing across DHCP gateways, OS ARP neighbor tables (`/proc/net/arp` & `arp -a`), and `/24` local subnets — filtering out virtual/VPN adapters (VMware, VirtualBox, Hyper-V, WSL) while preserving Wi-Fi Direct hotspots.
- **Bidirectional QR Code Pairing & Web Share**:
  - Scan Receiver QR codes from Mobile, or display a **Sender QR** on Windows/Mobile so the Mobile Receiver can scan and auto-pair via `/announce`.
  - Built-in **PC Browser Web Share** (`/web`) with one-tap URL copy.
- **Multi-File Queue & Granular Controls**:
  - Full batch queue visible on **both Sender and Receiver** showing `Transferring`, `Upcoming`, `Done`, and `Skipped` items.
  - **Skip / Cancel Any File** mid-transfer without breaking the rest of the batch, or **Cancel Overall Transfer** from either device.
  - Active background transfer banner on the Home screen to jump back into an ongoing transfer anytime.
- **High-Speed Streaming & Stability**:
  - Backpressure-aware `addStream` uploads and buffered disk writes with `WakelockPlus` active during transfers and EMA-smoothed live speed readouts.
  - Pre-transfer free storage verification (`507 Insufficient Storage` alert if the receiver lacks space), SHA-256 checksum verification (`< 20 MB`), and automatic Android MediaStore indexing.
- **Persistent Transfer History & Desktop Pool**:
  - Live Home Overview stats (**Sent**, **Received**, **Average Speed**) and persistent **Transfer History** with **Open With** and **Delete File** actions for received files.
  - Drag-and-drop file/folder staging pool on Windows Explorer with Dark & Light themes.

---

## Offline Connection Guide

| Scenario | Host / Receiver | Client / Sender |
| :--- | :--- | :--- |
| **No Router (Hotspot)** | Turn **ON** Mobile Hotspot (or Windows Mobile Hotspot) and open **Receive**. | Connect to that Hotspot via **Wi-Fi**, then **Scan QR** or select the discovered device. |
| **Windows Send → Mobile Receive** | Open **Receive** on Mobile and tap **Scan Sender QR**. | Open **Send / Connect** on Windows and click **Show QR** (or select the mobile device). |
| **Same Wi-Fi / LAN** | Open **Receive** on the target device. | Open **Send / Connect** — peers appear automatically via UDP/ARP discovery. |

---

## Tech Stack

- **Framework**: Flutter & Dart (`>=3.0.0 <4.0.0`)
- **State Management**: `flutter_riverpod`
- **Routing**: `go_router`
- **Local Transfer Server**: `shelf` + `shelf_router` (`dart:io` `HttpServer` / `HttpClient`)
- **QR & Media**: `qr_flutter`, `mobile_scanner`, `desktop_drop`, `file_picker`, `open_filex`, `wakelock_plus`

---

## Project Structure

```text
lib/
├── core/
│   ├── app_router.dart               # GoRouter navigation routes
│   ├── models/                       # DeviceModel, TransferModel, TransferQueueItem
│   ├── providers/                    # UserProfile, AppSettings, TransferHistory
│   ├── services/                     # TransferService, DiscoveryService, StorageService, NetworkCheckService
│   └── theme/                        # AppColors, Dark/Light ThemeData, AppIcons
├── features/
│   ├── splash/                       # Animated boot/loading screen (Desktop & Mobile)
│   ├── home/                         # Dashboard, active transfer banner, stats & recent transfers
│   ├── send/                         # Media picker & Windows drag-and-drop staging pool
│   ├── connect/                      # Device discovery, QR pairing, hotspot & manual IP
│   ├── receive/                      # Local HTTP receiver, QR display & sender QR scanner
│   ├── transfer/                     # Live progress, batch queue, skip/cancel controls
│   ├── history/                      # Persistent history with Open With & Delete File
│   ├── profile/                      # Device identity & avatar customization
│   └── settings/                     # Theme, download path & app info
└── shared/widgets/                   # DropXLogo & SvgIconWidget
```

---

## Getting Started

### Prerequisites
- Flutter SDK (`>=3.0.0`)
- Android Studio / Android SDK (for Android builds)
- Visual Studio Build Tools with C++ Desktop workload (for Windows builds)

### Commands

```bash
# Install dependencies
flutter pub get

# Static analysis & unit tests
flutter analyze
flutter test

# Build Android APK
flutter build apk --debug

# Build Windows executable
flutter build windows --debug
```

### Build Outputs
- **Android APK**: `build/app/outputs/flutter-apk/app-debug.apk`
- **Windows Executable**: `build/windows/x64/runner/Debug/dropx.exe`
