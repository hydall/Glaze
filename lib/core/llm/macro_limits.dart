import 'dart:async';

/// Caps on what one macro may produce or allocate. Macros come from cards,
/// lorebooks and presets other people wrote, so a number in one of them is
/// untrusted: `{{space::1000000000}}` would build a gigabyte string,
/// `{{setvarkey::x::999999999::v}}` a billion-slot list, `{{roll::999999999d6}}`
/// a billion-step loop. Past a cap the macro is clamped (repeats) or left
/// unresolved (dice, list index), and the hit is reported to the prompt build
/// so the reply can say so under the message.
abstract final class MacroLimits {
  /// `{{space::N}}` / `{{newline::N}}`.
  static const int maxRepeat = 1000;

  /// `{{roll::XdY}}`: X.
  static const int maxDice = 1000;

  /// `{{roll::XdY}}`: Y. `Random.nextInt` takes at most 2^32.
  static const int maxDiceSides = 1000000;

  /// `{{roll::XdY±Z}}`: |Z|.
  static const int maxDiceModifier = 1000000;

  /// The index `{{setvarkey}}` may write into a JSON array.
  static const int maxArrayIndex = 10000;
}

final Object _zoneKey = Object();

/// Runs [body] and adds the name of every macro that hit a [MacroLimits] cap
/// while it ran to [into]. Nested collectors each see the hits of their own
/// body.
T collectMacroLimitHits<T>(Set<String> into, T Function() body) =>
    runZoned(body, zoneValues: {_zoneKey: into});

/// Reports that [macro] hit a cap. A no-op outside [collectMacroLimitHits].
void reportMacroLimitHit(String macro) {
  final sink = Zone.current[_zoneKey];
  if (sink is Set<String>) sink.add(macro);
}
