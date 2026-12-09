import 'dart:io';

import 'package:flutter/services.dart';

import 'installer_asset.dart';
import 'installer_updater.dart';

/// Hands a downloaded, verified APK to Android's own package installer.
///
/// The download itself goes through [InstallerUpdater.download], so an APK is
/// held to the same rule as the Windows setup: fetched only from the
/// release's download folder on github.com and handed over only when its
/// size and SHA-256 match what the GitHub API reported. Android adds its own
/// check on top: it installs over the running app only when the APK is
/// signed with the same key.
///
/// The native side is `ApkInstaller.kt`: it says which ABIs the phone runs,
/// gives the cache folder its FileProvider shares, and opens the system
/// installer on the file. Android asks the reader to allow installs from
/// Glaze the first time, then to confirm the update; Glaze is closed and
/// replaced by the new version once they do.
class AndroidApkInstaller {
  AndroidApkInstaller({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'app.glaze.flutter/apk_installer';

  final MethodChannel _channel;

  /// ABIs the phone runs, most preferred first (`Build.SUPPORTED_ABIS`). A
  /// 32-bit Android on 64-bit silicon lists only the 32-bit ones, which is
  /// what matters: it cannot run arm64 code.
  Future<List<String>> supportedAbis() async {
    final abis = await _channel.invokeListMethod<String>('supportedAbis');
    return abis ?? const [];
  }

  /// Folder the APK must be saved in: the one the FileProvider shares with
  /// the system installer. Emptied on every app start.
  Future<Directory> downloadDir() async {
    final path = await _channel.invokeMethod<String>('downloadDir');
    if (path == null || path.isEmpty) {
      throw const InstallerUpdateException(
        InstallerUpdateError.download,
        'no download folder',
      );
    }
    return Directory(path);
  }

  /// Opens the system installer on [apk]. Returns as soon as it is showing;
  /// what the reader answers there is Android's business.
  Future<void> install(File apk) async {
    try {
      await _channel.invokeMethod<void>('install', {'path': apk.path});
    } on PlatformException catch (e) {
      throw InstallerUpdateException(InstallerUpdateError.launch, '$e');
    } on MissingPluginException catch (e) {
      throw InstallerUpdateException(InstallerUpdateError.launch, '$e');
    }
  }

  static const _knownAbis = ['arm64-v8a', 'armeabi-v7a', 'x86_64', 'x86'];

  /// The APK for a phone running [supportedAbis]: the split for its most
  /// preferred ABI — about half the size — or the universal APK when no split
  /// matches. Null when the release has neither.
  static InstallerAsset? pickApk(
    List<InstallerAsset> apks,
    List<String> supportedAbis,
  ) {
    for (final abi in supportedAbis) {
      final suffix = '-${abi.toLowerCase()}.apk';
      for (final apk in apks) {
        if (apk.name.toLowerCase().endsWith(suffix)) return apk;
      }
    }
    for (final apk in apks) {
      final lower = apk.name.toLowerCase();
      if (!_knownAbis.any((abi) => lower.endsWith('-$abi.apk'))) return apk;
    }
    return null;
  }
}
