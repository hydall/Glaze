import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/features/plugins/compat/tavo/tavo_hub.dart';
import 'package:glaze_flutter/features/plugins/models/installed_plugin.dart';
import 'package:glaze_flutter/features/plugins/models/plugin_manifest.dart';
import 'package:glaze_flutter/features/plugins/screens/plugin_hub_link_offer.dart';

InstalledPlugin _installed({String? author = 'PUSYA', String? hubSlug}) =>
    InstalledPlugin(
      manifest: PluginManifest(
        format: 2,
        id: 'pusya.wardrobe',
        name: const PluginText.literal('Wardrobe'),
        version: '1.2.20',
        author: author,
        raw: const {},
      ),
      directory: '',
      enabled: true,
      installedAt: 0,
      hubSlug: hubSlug,
    );

TavoHubPlugin _hub({
  String packageId = 'pusya.wardrobe',
  String slug = 'pusya-wardrobe',
  String? author = 'PUSYA',
}) => TavoHubPlugin(
  slug: slug,
  packageId: packageId,
  name: 'Wardrobe',
  version: '1.2.21',
  author: author,
);

void main() {
  test('a plugin imported from a file is offered its hub page', () {
    final hub = _hub();
    expect(hubPluginToLink(_installed(), {'pusya.wardrobe': hub}), same(hub));
  });

  test('the author is compared without case or surrounding spaces', () {
    final hub = _hub(author: ' Pusya ');
    expect(hubPluginToLink(_installed(), {'pusya.wardrobe': hub}), same(hub));
  });

  test('a plugin that already follows the hub is not asked again', () {
    expect(
      hubPluginToLink(_installed(hubSlug: 'pusya-wardrobe'), {
        'pusya.wardrobe': _hub(),
      }),
      isNull,
    );
  });

  test('nothing is offered when the hub does not know the plugin', () {
    expect(hubPluginToLink(_installed(), const {}), isNull);
  });

  test('a hub plugin by another author is not offered', () {
    expect(
      hubPluginToLink(_installed(), {'pusya.wardrobe': _hub(author: 'Else')}),
      isNull,
    );
    expect(
      hubPluginToLink(_installed(author: null), {'pusya.wardrobe': _hub()}),
      isNull,
    );
  });

  test('an answer filed under the id but for another package is ignored', () {
    expect(
      hubPluginToLink(_installed(), {
        'pusya.wardrobe': _hub(packageId: 'pusya.games'),
      }),
      isNull,
    );
    expect(
      hubPluginToLink(_installed(), {'pusya.wardrobe': _hub(slug: '')}),
      isNull,
    );
  });

  test('copyWith keeps the hub mark unless it is given a new one', () {
    final linked = _installed().copyWith(hubSlug: 'pusya-wardrobe');
    expect(linked.hubSlug, 'pusya-wardrobe');
    expect(linked.copyWith(enabled: false).hubSlug, 'pusya-wardrobe');
  });
}
