import 'dart:convert';

import 'macro_limits.dart';

/// SillyTavern's variable semantics (`public/scripts/variables.js` and the
/// shorthand operators of its macro engine), over Glaze's string-valued
/// variable maps. Values are stored as text; reads and arithmetic go through
/// JavaScript's `Number()` rules so the results print the same as in ST
/// (`3`, not `3.0`).
class StVariableOps {
  final Map<String, String> vars;
  final void Function() onChanged;

  StVariableOps(this.vars, this.onChanged);

  /// `getvar`: a numeric value is normalized (`007` → `7`), anything else is
  /// returned as stored, and a missing variable reads as ''.
  String get(String name) => _normalize(vars[name]);

  bool has(String name) => vars.containsKey(name);

  void set(String name, String value) {
    vars[name] = value;
    onChanged();
  }

  void delete(String name) {
    if (vars.remove(name) != null) onChanged();
  }

  /// `addvar`: pushes onto a JSON array, concatenates text, or adds numbers.
  /// Returns the new value.
  String add(String name, String value) {
    // `getLocalVariable(name) || 0`: a number when the stored text is
    // numeric, the text otherwise; '' and 0 both become 0.
    final raw = vars[name];
    var curNum = raw != null && raw.trim().isNotEmpty ? jsNumber(raw) : null;
    var curText = curNum == null ? raw ?? '' : null;
    if (curText != null && curText.isEmpty) {
      curNum = 0;
      curText = null;
    }
    if (curText != null) {
      try {
        final parsed = jsonDecode(curText);
        if (parsed is List) {
          parsed.add(value);
          final encoded = jsonEncode(parsed);
          set(name, encoded);
          return encoded;
        }
      } on FormatException {
        // Not JSON: fall through.
      }
    }
    final increment = jsNumber(value);
    final current = curNum ?? jsNumber(curText);
    if (increment == null || current == null) {
      // `String(currentValue || '') + value`.
      final prefix = curText ?? (curNum == 0 ? '' : formatJsNumber(curNum!));
      final joined = prefix + value;
      set(name, joined);
      return joined;
    }
    final sum = current + increment;
    if (sum.isNaN) return '';
    final formatted = formatJsNumber(sum);
    set(name, formatted);
    return formatted;
  }

  /// `incvar` / `decvar`: adds ±1 and returns the new value.
  String inc(String name) => add(name, '1');
  String dec(String name) => add(name, '-1');

  /// `getvarkey::name::key`: an element of the JSON array or object stored
  /// in [name]. An object value comes back as JSON.
  String getKey(String name, String key) {
    final raw = vars[name];
    Object? value = raw;
    var missing = raw == null;
    if (raw != null) {
      try {
        final parsed = jsonDecode(raw);
        final index = jsNumber(key);
        missing = true;
        value = null;
        if (parsed is List && index != null) {
          final i = index.toInt();
          if (i == index && i >= 0 && i < parsed.length) {
            value = parsed[i];
            missing = false;
          }
        } else if (parsed is Map && parsed.containsKey(key)) {
          value = parsed[key];
          missing = false;
        } else if (parsed is String && index != null) {
          final i = index.toInt();
          if (i == index && i >= 0 && i < parsed.length) {
            value = parsed[i];
            missing = false;
          }
        }
        if (value is Map || value is List) value = jsonEncode(value);
      } on FormatException {
        // ST keeps the raw text when it is not JSON.
      }
    }
    if (missing) return '';
    return _normalizeJs(value);
  }

  /// `setvarkey::name::key::value`: sets an index of a JSON array (numeric
  /// key) or a key of a JSON object, creating it when the variable is unset.
  void setKey(String name, String key, String value) {
    Object? parsed;
    try {
      parsed = jsonDecode(vars[name] ?? 'null');
    } on FormatException {
      return;
    }
    final index = jsNumber(key);
    if (index == null) {
      parsed ??= <String, Object?>{};
      if (parsed is Map) {
        parsed[key] = value;
      } else {
        return;
      }
    } else {
      parsed ??= <Object?>[];
      if (parsed is List && index > MacroLimits.maxArrayIndex) {
        // JS would make a sparse array; here every slot up to the index is
        // allocated, so a huge index is refused rather than filled.
        reportMacroLimitHit('setvarkey');
        return;
      }
      final i = index.toInt();
      if (parsed is List && i == index && i >= 0) {
        while (parsed.length <= i) {
          parsed.add(null);
        }
        parsed[i] = value;
      } else if (parsed is Map) {
        parsed[key] = value;
      } else {
        return;
      }
    }
    set(name, jsonEncode(parsed));
  }

  /// Runs one shorthand operation (`{{.name op value}}` / `{{$name op value}}`).
  /// [value] is called only when the operator needs it, the way ST resolves
  /// the value lazily.
  String operate(String name, String? op, String Function() value) {
    switch (op) {
      case null:
        return get(name);
      case '=':
        set(name, value());
        return '';
      case '++':
        return inc(name);
      case '--':
        return dec(name);
      case '+=':
        add(name, value());
        return '';
      case '-=':
        final n = jsNumber(value());
        if (n != null) add(name, formatJsNumber(-n));
        return '';
      case '||':
        return _isFalsy(name) ? value() : get(name);
      case '??':
        return has(name) ? get(name) : value();
      case '||=':
        if (_isFalsy(name)) {
          final v = value();
          set(name, v);
          return v;
        }
        return get(name);
      case '??=':
        if (!has(name)) {
          final v = value();
          set(name, v);
          return v;
        }
        return get(name);
      case '==':
        return '${get(name) == value()}';
      case '!=':
        return '${get(name) != value()}';
      case '>':
      case '>=':
      case '<':
      case '<=':
        final a = jsNumber(vars[name]);
        final b = jsNumber(value());
        if (a == null || b == null) return 'false';
        final result = switch (op) {
          '>' => a > b,
          '>=' => a >= b,
          '<' => a < b,
          _ => a <= b,
        };
        return '$result';
    }
    return get(name);
  }

  bool _isFalsy(String name) {
    final v = get(name);
    return v.isEmpty || isFalseBoolean(v);
  }
}

/// ST's `isFalseBoolean`: `off`, `false` and `0`, any case.
bool isFalseBoolean(String value) {
  final v = value.trim().toLowerCase();
  return v == 'off' || v == 'false' || v == '0';
}

final _decimal = RegExp(r'^[+-]?(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?$');
final _radix = RegExp(r'^0([xXoObB])([0-9a-fA-F]+)$');

/// JavaScript's `Number(text)`; null where JS gives NaN. `undefined` (a
/// missing value) is NaN, and blank text is 0.
double? jsNumber(String? text) {
  if (text == null) return null;
  final t = text.trim();
  if (t.isEmpty) return 0;
  if (_decimal.hasMatch(t)) return double.parse(t);
  switch (t) {
    case 'Infinity' || '+Infinity':
      return double.infinity;
    case '-Infinity':
      return double.negativeInfinity;
  }
  final m = _radix.firstMatch(t);
  if (m != null) {
    final base = switch (m.group(1)!.toLowerCase()) {
      'x' => 16,
      'o' => 8,
      _ => 2,
    };
    final n = int.tryParse(m.group(2)!, radix: base);
    return n?.toDouble();
  }
  return null;
}

/// JavaScript's `String(number)` for the values ST variables hold.
String formatJsNumber(double n) {
  if (n.isNaN) return 'NaN';
  if (n.isInfinite) return n > 0 ? 'Infinity' : '-Infinity';
  // `-0` prints as `0` in JS.
  if (n == 0) return '0';
  final text = n.toString();
  // Dart and JS print the same shortest digits and switch to exponent form at
  // the same point (1e21); only Dart adds `.0` to a whole number. Going
  // through `toInt()` instead would saturate past 2^63 (1e20 printed as
  // 9223372036854775807).
  if (n == n.truncateToDouble() && text.endsWith('.0')) {
    return text.substring(0, text.length - 2);
  }
  return text;
}

/// What ST's `getLocalVariable` returns for a stored value, as text.
String _normalize(String? raw) {
  if (raw == null) return '';
  if (raw.trim().isEmpty) return raw;
  final n = jsNumber(raw);
  return n == null ? raw : formatJsNumber(n);
}

/// [_normalize] for a value decoded from JSON (`getvarkey`).
String _normalizeJs(Object? value) => switch (value) {
  null => '0',
  true => '1',
  false => '0',
  num n => formatJsNumber(n.toDouble()),
  String s => _normalize(s),
  _ => value.toString(),
};
