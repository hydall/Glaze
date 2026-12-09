import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/installer_update/android_apk_installer.dart';
import 'package:glaze_flutter/core/services/installer_update/installer_asset.dart';
import 'package:glaze_flutter/core/services/update_check_service.dart';

const _owner = 'hydall';
const _repo = 'Glaze';
const _base = 'https://github.com/hydall/Glaze/releases/download/v26.12.1';

Map<String, dynamic> _asset(String name, {String? digest, String? url}) => {
  'name': name,
  'size': 40000000,
  'digest': digest ?? 'sha256:${'b' * 64}',
  'browser_download_url': url ?? '$_base/$name',
};

Map<String, dynamic> _release(List<Map<String, dynamic>> assets) => {
  'tag_name': 'v26.12.1',
  'html_url': 'https://github.com/hydall/Glaze/releases/tag/v26.12.1',
  'published_at': '2026-12-01T12:00:00Z',
  'body': '* Something',
  'assets': assets,
};

List<InstallerAsset> _apks(List<Map<String, dynamic>> assets) =>
    InstallerAsset.apksFromRelease(
      _release(assets),
      owner: _owner,
      repo: _repo,
    );

void main() {
  final standard = [
    _asset('v26.12.1.apk'),
    _asset('v26.12.1-arm64-v8a.apk'),
    _asset('v26.12.1-armeabi-v7a.apk'),
    _asset('v26.12.1-windows-setup.exe'),
    _asset('v26.12.1-windows.zip'),
  ];

  group('InstallerAsset.apksFromRelease', () {
    test('lists every APK and nothing else', () {
      expect(_apks(standard).map((a) => a.name), [
        'v26.12.1.apk',
        'v26.12.1-arm64-v8a.apk',
        'v26.12.1-armeabi-v7a.apk',
      ]);
    });

    test('drops an APK that points outside the release', () {
      final apks = _apks([
        _asset('v26.12.1.apk', url: 'https://example.com/v26.12.1.apk'),
        _asset('v26.12.1-arm64-v8a.apk'),
      ]);
      expect(apks.map((a) => a.name), ['v26.12.1-arm64-v8a.apk']);
    });

    test('drops an APK with nothing to check it against', () {
      final apks = _apks([
        {..._asset('v26.12.1.apk'), 'digest': null},
      ]);
      expect(apks, isEmpty);
    });

    test('uses the .sha256 sidecar when there is no digest', () {
      final apks = _apks([
        {..._asset('v26.12.1.apk'), 'digest': null},
        _asset('v26.12.1.apk.sha256'),
      ]);
      expect(apks.single.sha256, isNull);
      expect(apks.single.checksumUrl.toString(), '$_base/v26.12.1.apk.sha256');
    });

    test('the update check carries them', () {
      final result = UpdateCheckService.releaseResult(
        _release(standard),
        installedVersion: '26.11.0',
      );
      expect(result.info!.apks, hasLength(3));
      expect(result.info!.installer?.name, 'v26.12.1-windows-setup.exe');
    });
  });

  group('AndroidApkInstaller.pickApk', () {
    final apks = _apks(standard);

    test('a 64-bit phone gets the arm64 split', () {
      expect(
        AndroidApkInstaller.pickApk(apks, [
          'arm64-v8a',
          'armeabi-v7a',
          'armeabi',
        ])?.name,
        'v26.12.1-arm64-v8a.apk',
      );
    });

    test('a 32-bit Android gets the armeabi-v7a split', () {
      expect(
        AndroidApkInstaller.pickApk(apks, ['armeabi-v7a', 'armeabi'])?.name,
        'v26.12.1-armeabi-v7a.apk',
      );
    });

    test('an ABI without a split gets the universal APK', () {
      expect(
        AndroidApkInstaller.pickApk(apks, ['x86_64'])?.name,
        'v26.12.1.apk',
      );
    });

    test('nightly file names work the same way', () {
      final nightly = _apks([
        _asset('G-01122026-1200-nightly.apk'),
        _asset('G-01122026-1200-nightly-arm64-v8a.apk'),
      ]);
      expect(
        AndroidApkInstaller.pickApk(nightly, ['arm64-v8a'])?.name,
        'G-01122026-1200-nightly-arm64-v8a.apk',
      );
      expect(
        AndroidApkInstaller.pickApk(nightly, ['armeabi-v7a'])?.name,
        'G-01122026-1200-nightly.apk',
      );
    });

    test('only splits for other ABIs is nothing to install', () {
      final splits = _apks([_asset('v26.12.1-arm64-v8a.apk')]);
      expect(AndroidApkInstaller.pickApk(splits, ['armeabi-v7a']), isNull);
    });
  });
}
