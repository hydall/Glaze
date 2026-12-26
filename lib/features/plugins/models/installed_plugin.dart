import '../services/plugin_localizer.dart';
import 'plugin_manifest.dart';
import 'plugin_settings_schema.dart';

/// Registry key of [InstalledPlugin.reviewPermissions].
const String kPluginReviewKey = 'reviewPermissions';

/// Registry key saying the user was told that a Tavo plugin's variables are
/// the chat's and the app's own. A plugin installed before that was so lacks
/// it, and has to be allowed again.
const String kPluginSharedVariablesKey = 'sharedVariables';

/// A plugin unpacked under `<data>/plugins/<id>/` plus its saved state.
class InstalledPlugin {
  const InstalledPlugin({
    required this.manifest,
    required this.directory,
    required this.enabled,
    required this.installedAt,
    this.config = const {},
    this.catalogs = const {},
    this.grants = const {},
    this.revoked = const {},
    this.networkHosts,
    this.blockedHosts = const {},
    this.localNetwork = false,
    this.docked = true,
    this.hubSlug,
    this.foundInCode = const {},
    this.reviewPermissions = false,
    this.dataRevision = 0,
    this.suspended = false,
  });

  final PluginManifest manifest;
  final String directory;
  final bool enabled;
  final int installedAt;

  /// User overrides of settings values, by schema key.
  final Map<String, Object?> config;

  /// Locale tag → flat catalog.
  final Map<String, Map<String, String>> catalogs;

  /// Asking permissions the user allowed for good (`PluginPermission` names).
  final Set<String> grants;

  /// Manifest permissions the user switched off.
  final Set<String> revoked;

  /// With `network` allowed: null for any host, else the listed-hosts mode
  /// and the hosts the user allowed besides the manifest's.
  final Set<String>? networkHosts;

  /// Manifest hosts the user switched off in the listed-hosts mode; the rest
  /// of the manifest's hosts are allowed.
  final Set<String> blockedHosts;

  /// With `network` allowed: whether the plugin may also reach devices on
  /// the user's own network (loopback, private and link-local addresses)
  /// and use unencrypted http/ws.
  final bool localNetwork;

  /// Whether its floating buttons go into the shared plugin button
  /// (`pluginDockProvider`); off, they stay where the plugin puts them.
  final bool docked;

  /// Whether it draws over the chat, where its floating buttons are.
  bool get hasChatPanels =>
      manifest.panels.any((x) => x.placement == PluginPanelPlacement.chat);

  /// The plugin's page on Tavo's hub when it was installed from there; its
  /// updates are looked up on the hub.
  final String? hubSlug;

  /// Of a converted package's permissions, those its manifest does not name
  /// and that were read off its scripts instead.
  final Set<String> foundInCode;

  /// Set when an installed package was read again and something new was
  /// found in its code (permissions, or hosts for internet that is on). It
  /// all starts off, and the user is shown the permissions sheet once, as
  /// after an install; cleared when it has been shown.
  final bool reviewPermissions;

  /// Bumped when the plugin's data is replaced or cleared, so its running
  /// frames start over on the new data. Not saved.
  final int dataRevision;

  /// Set while the plugin's data is being replaced or cleared: its frames
  /// are stopped and its calls refused, so nothing it still had running
  /// writes the old data back. Not saved.
  final bool suspended;

  /// The host rules the plugin may reach in the listed-hosts mode, or null
  /// for any host.
  Set<String>? get allowedHosts {
    final extra = networkHosts;
    if (extra == null) return null;
    return {
      for (final h in manifest.hosts)
        if (!blockedHosts.contains(h)) h,
      ...extra,
    };
  }

  /// Whether the plugin may reach [host] at all.
  bool allowsHost(String host) {
    if (!allows(PluginPermission.network)) return false;
    final list = allowedHosts;
    return list == null || pluginHostAllowed(list, host);
  }

  String get id => manifest.id;

  /// Whether the manifest asks for [permission] and the user has not taken
  /// it away.
  bool allows(String permission) =>
      manifest.hasPermission(permission) && !revoked.contains(permission);

  InstalledPlugin copyWith({
    bool? enabled,
    Map<String, Object?>? config,
    Set<String>? grants,
    Set<String>? revoked,
    Set<String>? Function()? networkHosts,
    Set<String>? blockedHosts,
    bool? localNetwork,
    bool? docked,
    int? dataRevision,
    bool? suspended,
    String? hubSlug,
    bool? reviewPermissions,
  }) => InstalledPlugin(
    manifest: manifest,
    directory: directory,
    enabled: enabled ?? this.enabled,
    installedAt: installedAt,
    config: config ?? this.config,
    catalogs: catalogs,
    grants: grants ?? this.grants,
    revoked: revoked ?? this.revoked,
    networkHosts: networkHosts == null ? this.networkHosts : networkHosts(),
    blockedHosts: blockedHosts ?? this.blockedHosts,
    localNetwork: localNetwork ?? this.localNetwork,
    docked: docked ?? this.docked,
    hubSlug: hubSlug ?? this.hubSlug,
    foundInCode: foundInCode,
    reviewPermissions: reviewPermissions ?? this.reviewPermissions,
    dataRevision: dataRevision ?? this.dataRevision,
    suspended: suspended ?? this.suspended,
  );

  PluginLocalizer localizer(String requestedLocale) => PluginLocalizer(
    catalogs: catalogs,
    defaultLocale: manifest.defaultLocale,
    requestedLocale: requestedLocale,
  );

  /// Saved value, else schema default, for every keyed field — what
  /// `glaze.plugin.settings.all()` returns.
  Map<String, Object?> effectiveConfig(PluginLocalizer localizer) {
    final out = <String, Object?>{};
    for (final field in manifest.settings) {
      final key = field.key;
      if (key == null) continue;
      out[key] = config.containsKey(key)
          ? config[key]
          : defaultFor(field, localizer);
    }
    return out;
  }

  static Object? defaultFor(
    PluginSettingField field,
    PluginLocalizer localizer,
  ) {
    final d = field.defaultValue;
    return d is PluginText ? localizer.resolve(d) : d;
  }

  Map<String, Object?> toRecord() => {
    'id': id,
    'enabled': enabled,
    'installedAt': installedAt,
    'config': config,
    'grants': grants.toList(),
    'revoked': revoked.toList(),
    'networkHosts': networkHosts?.toList(),
    'blockedHosts': blockedHosts.toList(),
    'localNetwork': localNetwork,
    if (!docked) 'dock': false,
    'hub': ?hubSlug,
    if (reviewPermissions) kPluginReviewKey: true,
    if (manifest.compat == 'tavo') kPluginSharedVariablesKey: true,
  };
}
