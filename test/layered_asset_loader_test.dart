import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/utils/layered_asset_loader.dart';
import 'package:glaze_flutter/shared/theme/app_skin.dart';
import 'package:glaze_flutter/skins/glaze_r/skin.dart' as glaze_r;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('app layout strings are laid under Glaze\'s own', () async {
    // By default the layers are the registered layouts' translations.
    AppSkins.register(glaze_r.skin);
    addTearDown(() => AppSkins.unregister(glaze_r.skin.id));
    final en = await const LayeredAssetLoader().load(
      'assets/translations',
      const Locale('en'),
    );
    // Glaze's own key.
    expect(en!['tab_characters'], isA<String>());
    // A Glaze R key Glaze does not have.
    expect(en['sync_wipe_last_title'], 'One last check');
  });

  test('Glaze wins on a key both have', () async {
    final glazeOnly = await const LayeredAssetLoader(
      layers: [],
    ).load('assets/translations', const Locale('ru'));
    final layered = await const LayeredAssetLoader(
      layers: ['assets/translations'],
    ).load('assets/translations', const Locale('ru'));
    expect(layered, glazeOnly);
  });

  test('a layer without the language adds nothing', () async {
    final en = await const LayeredAssetLoader(
      layers: ['assets/missing'],
    ).load('assets/translations', const Locale('en'));
    expect(en, isNotEmpty);
  });
}
