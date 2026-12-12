import 'st_macros.dart' show trimScopedContent;
import 'st_variable_ops.dart';

/// SillyTavern's variable and conditional macros, evaluated left to right the
/// way its macro engine does:
///
/// * `{{setvar::name::value}}`, `{{setglobalvar::…}}` and the scoped form
///   `{{setvar::name}}value{{/setvar}}`; the value's own macros are resolved
///   when it is set, so a later `{{getvar::name}}` returns finished text;
/// * `{{getvar::name}}`, `{{getglobalvar::name}}`, and the rest of ST's
///   variable macros: `addvar`, `incvar`, `decvar`, `hasvar`, `deletevar`,
///   `getvarkey`, `setvarkey` with their aliases and global versions;
/// * the shorthand `{{.name}}` (chat variable) / `{{$name}}` (global), with
///   the operators `++ -- = += -= || ?? ||= ??= == != > >= < <=`;
/// * `{{if condition}}…{{else}}…{{/if}}`, with `!` for negation and
///   `{{if .name}}` / `{{if $name}}` reading a variable. Only the chosen
///   branch is evaluated, so a `{{setvar}}` in the other one never runs.
///
/// `setchatvar` / `getchatvar` are aliases of `setvar` / `getvar` (session
/// variables are the chat's). Every other `{{…}}` is left as it is, with the
/// variable macros nested inside it resolved. Arithmetic and reads follow
/// [StVariableOps].
class VariableMacroEvaluator {
  final Map<String, String> sessionVars;
  final Map<String, String> globalVars;

  /// Values a bare `{{if name}}` condition resolves to (`description`,
  /// `persona`, …). A name missing here is a literal, hence truthy.
  final Map<String, String> conditionMacros;
  final void Function() onVarsChanged;

  /// Leaves an `{{if}}` block as it is when its condition still holds a macro
  /// this pass does not resolve (`{{user}}` at Studio build time), so it is
  /// decided later rather than on a placeholder.
  final bool deferUnresolvedConditions;

  /// Resolves any other macro by name, in reading order with the variable
  /// macros, so `{{setvar::x::{{lastMessage}}}}` stores the message. [args]
  /// evaluates and trims the arguments when called. Returns null for a name
  /// it does not know, which is then left as text.
  final String? Function(String name, List<String> Function() args)? extraMacro;

  VariableMacroEvaluator({
    required this.sessionVars,
    required this.globalVars,
    this.conditionMacros = const {},
    required this.onVarsChanged,
    this.deferUnresolvedConditions = false,
    this.extraMacro,
  });

  String evaluate(String text) {
    if (!text.contains('{{')) return text;
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final open = text.indexOf('{{', i);
      if (open < 0) {
        out.write(text.substring(i));
        break;
      }
      out.write(text.substring(i, open));
      final end = _macroEnd(text, open);
      if (end < 0) {
        out.write(text.substring(open));
        break;
      }
      final body = text.substring(open + 2, end - 2);
      final parts = _splitArgs(body);
      final name = parts.first.trim().toLowerCase();

      if (_isIf(body)) {
        final block = _findIfBlock(text, end);
        if (block != null) {
          final taken = _ifTaken(body);
          if (taken == null) {
            out.write(text.substring(open, block.end));
          } else {
            // ST trims the branch (and its indentation) unless `{{#if}}`.
            final branch = evaluate(taken ? block.then : block.otherwise);
            out.write(
              _preserveWhitespace.hasMatch(body)
                  ? branch
                  : trimScopedContent(branch),
            );
          }
          i = block.end;
          continue;
        }
      } else if (_shorthand.firstMatch(body) case final m?
          when m.group(3) == null ||
              !_noValue.contains(m.group(3)) ||
              m.group(4)!.trim().isEmpty) {
        out.write(
          _ops(m.group(1) == r'$').operate(
            m.group(2)!,
            m.group(3),
            () => evaluate(m.group(4)!).trim(),
          ),
        );
        i = end;
        continue;
      } else if (_varMacros[name] case final macro?) {
        final written = _runVarMacro(macro, body, parts, text, end);
        if (written != null) {
          out.write(written.output);
          i = written.end;
          continue;
        }
      }

      if (_extra(body) case final value?) {
        out.write(value);
        i = end;
        continue;
      }

      out.write('{{${evaluate(body)}}}');
      i = end;
    }
    return out.toString();
  }

  /// `{{name}}`, `{{name::a::b}}`, `{{name: arg}}` or `{{name arg}}` through
  /// [extraMacro].
  String? _extra(String body) {
    final hook = extraMacro;
    if (hook == null) return null;
    final m = _callName.firstMatch(body);
    if (m == null) return null;
    final rest = body.substring(m.end);
    List<String> args() {
      final List<String> raw;
      if (rest.startsWith('::')) {
        raw = _splitArgs(rest.substring(2));
      } else if (rest.startsWith(':')) {
        raw = [rest.substring(1)];
      } else if (rest.trim().isEmpty) {
        raw = const [];
      } else {
        raw = [rest];
      }
      return [for (final a in raw) evaluate(a).trim()];
    }

    return hook(m.group(1)!, args);
  }

  StVariableOps _ops(bool global) =>
      StVariableOps(global ? globalVars : sessionVars, onVarsChanged);

  String _arg(String raw) => evaluate(raw).trim();

  /// Runs a named variable macro; null when its arguments do not fit, so the
  /// macro is left as text.
  ({String output, int end})? _runVarMacro(
    _VarMacro macro,
    String body,
    List<String> parts,
    String text,
    int end,
  ) {
    final ops = _ops(macro.global);
    final args = parts.length - 1;
    switch (macro.op) {
      case _VarOp.set || _VarOp.add:
        String? value;
        var to = end;
        if (args >= 2) {
          value = body.substring(_valueStart(body));
        } else if (args == 1) {
          final scoped = _findScopedEnd(
            text,
            end,
            parts.first.trim().toLowerCase(),
          );
          if (scoped == null) return null;
          value = text.substring(end, scoped.contentEnd);
          to = scoped.end;
        } else {
          return null;
        }
        final name = _arg(parts[1]);
        if (name.isEmpty) return null;
        if (macro.op == _VarOp.set) {
          ops.set(name, _arg(value));
        } else {
          ops.add(name, _arg(value));
        }
        return (output: '', end: to);
      case _VarOp.get:
        if (args < 1) return null;
        return (output: ops.get(_arg(parts.sublist(1).join('::'))), end: end);
      case _VarOp.inc || _VarOp.dec:
        if (args != 1) return null;
        final name = _arg(parts[1]);
        if (name.isEmpty) return null;
        final value = macro.op == _VarOp.inc ? ops.inc(name) : ops.dec(name);
        return (output: value, end: end);
      case _VarOp.has:
        if (args != 1) return null;
        return (output: '${ops.has(_arg(parts[1]))}', end: end);
      case _VarOp.delete:
        if (args != 1) return null;
        ops.delete(_arg(parts[1]));
        return (output: '', end: end);
      case _VarOp.getKey:
        if (args != 2) return null;
        return (output: ops.getKey(_arg(parts[1]), _arg(parts[2])), end: end);
      case _VarOp.setKey:
        if (args < 3) return null;
        final name = _arg(parts[1]);
        if (name.isEmpty) return null;
        ops.setKey(name, _arg(parts[2]), _arg(parts.sublist(3).join('::')));
        return (output: '', end: end);
    }
  }

  /// Whether the `{{if}}` branch is taken; null when the decision is deferred.
  bool? _ifTaken(String body) {
    var condition = body.substring(_ifKeyword.firstMatch(body)!.end);
    if (condition.startsWith('::')) condition = condition.substring(2);
    condition = condition.trim();
    var negate = false;
    if (condition.startsWith('!')) {
      negate = true;
      condition = condition.substring(1).trim();
    }
    final bare = RegExp(r'^[A-Za-z_]\w*$').hasMatch(condition);
    var value = bare && conditionMacros.containsKey(condition)
        ? conditionMacros[condition]!
        : evaluate(condition);
    // A bare macro name (`{{if charVersion}}`) is resolved, as in ST.
    if (bare && !conditionMacros.containsKey(condition)) {
      value = extraMacro?.call(condition, () => const []) ?? value;
    }
    // `{{if .name}}` / `{{if $name}}`: the variable, as `getvar` reads it.
    final variable = _conditionVariable.firstMatch(value.trim());
    if (variable != null) {
      value = _ops(variable.group(1) == r'$').get(variable.group(2)!);
    }
    if (deferUnresolvedConditions && value.contains('{{')) return null;
    return _truthy(value) != negate;
  }
}

enum _VarOp { set, add, get, inc, dec, has, delete, getKey, setKey }

typedef _VarMacro = ({_VarOp op, bool global});

/// SillyTavern's variable macros and their aliases. `setchatvar` /
/// `getchatvar` are Glaze's names for the chat (local) scope.
const Map<String, _VarMacro> _varMacros = {
  'setvar': (op: _VarOp.set, global: false),
  'setchatvar': (op: _VarOp.set, global: false),
  'addvar': (op: _VarOp.add, global: false),
  'getvar': (op: _VarOp.get, global: false),
  'getchatvar': (op: _VarOp.get, global: false),
  'incvar': (op: _VarOp.inc, global: false),
  'decvar': (op: _VarOp.dec, global: false),
  'hasvar': (op: _VarOp.has, global: false),
  'varexists': (op: _VarOp.has, global: false),
  'deletevar': (op: _VarOp.delete, global: false),
  'flushvar': (op: _VarOp.delete, global: false),
  'getvarkey': (op: _VarOp.getKey, global: false),
  'getvarindex': (op: _VarOp.getKey, global: false),
  'setvarkey': (op: _VarOp.setKey, global: false),
  'setvarindex': (op: _VarOp.setKey, global: false),
  'setglobalvar': (op: _VarOp.set, global: true),
  'addglobalvar': (op: _VarOp.add, global: true),
  'getglobalvar': (op: _VarOp.get, global: true),
  'incglobalvar': (op: _VarOp.inc, global: true),
  'decglobalvar': (op: _VarOp.dec, global: true),
  'hasglobalvar': (op: _VarOp.has, global: true),
  'globalvarexists': (op: _VarOp.has, global: true),
  'deleteglobalvar': (op: _VarOp.delete, global: true),
  'flushglobalvar': (op: _VarOp.delete, global: true),
  'getglobalvarkey': (op: _VarOp.getKey, global: true),
  'getglobalvarindex': (op: _VarOp.getKey, global: true),
  'setglobalvarkey': (op: _VarOp.setKey, global: true),
  'setglobalvarindex': (op: _VarOp.setKey, global: true),
};

/// A variable name in ST's shorthand: a letter, then letters, digits, `_`
/// or `-`, not ending in `-`.
const _varName = r'[A-Za-z](?:[\w-]*\w)?';

/// `{{.name}}` (chat variable) or `{{$name}}` (global), optionally followed
/// by an operator and its value: `++ -- = += -= || ?? ||= ??= == != > >= <
/// <=`. Longer operators come first so `+=` is not read as `+` and `=`.
final _shorthand = RegExp(
  '^\\s*([.\$])($_varName)\\s*'
  r'(?:(\+\+|--|\|\|=|\?\?=|\+=|-=|==|!=|>=|<=|\|\||\?\?|=|>|<)([\s\S]*))?$',
);

/// Shorthand operators that take no value.
const _noValue = {'++', '--'};

/// A macro's name at the start of its body, followed by its arguments, if
/// any, after `::`, `:` or whitespace.
final _callName = RegExp(r'^\s*([A-Za-z_]\w*)(?=$|\s|:)');

final _preserveWhitespace = RegExp(r'^\s*#');

final _conditionVariable = RegExp('^([.\\\$])($_varName)\$');

bool _truthy(String value) {
  final v = value.trim();
  return v.isNotEmpty && !isFalseBoolean(v);
}

bool _isIf(String body) => _ifOpen.hasMatch(body);

final _ifOpen = RegExp(r'^\s*#?\s*if(?:\s|::)');
final _ifKeyword = RegExp(r'^\s*#?\s*if');

/// Index just past the `}}` closing the macro that opens at [open], counting
/// nested `{{…}}`; -1 when it never closes.
int _macroEnd(String text, int open) {
  var depth = 0;
  var i = open;
  while (i + 1 < text.length) {
    if (text[i] == '{' && text[i + 1] == '{') {
      depth++;
      i += 2;
    } else if (text[i] == '}' && text[i + 1] == '}') {
      depth--;
      i += 2;
      if (depth == 0) return i;
    } else {
      i++;
    }
  }
  return -1;
}

/// [body] split on its top-level `::` (a nested macro's own `::` stays put).
List<String> _splitArgs(String body) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  var i = 0;
  while (i < body.length) {
    if (body.startsWith('{{', i)) {
      depth++;
      i += 2;
    } else if (body.startsWith('}}', i)) {
      depth--;
      i += 2;
    } else if (depth == 0 && body.startsWith('::', i)) {
      parts.add(body.substring(start, i));
      i += 2;
      start = i;
    } else {
      i++;
    }
  }
  parts.add(body.substring(start));
  return parts;
}

/// Where the value of `setvar::name::value` starts in [body].
int _valueStart(String body) {
  final first = _splitArgs(body);
  return first[0].length + 2 + first[1].length + 2;
}

/// The next macro after [from]: its body, start and end; null when none.
({String body, int start, int end})? _nextMacro(String text, int from) {
  final open = text.indexOf('{{', from);
  if (open < 0) return null;
  final end = _macroEnd(text, open);
  if (end < 0) return null;
  return (body: text.substring(open + 2, end - 2), start: open, end: end);
}

/// The branches of the `{{if}}` whose opening tag ends at [from].
({String then, String otherwise, int end})? _findIfBlock(
  String text,
  int from,
) {
  var depth = 1;
  int? elseStart;
  int? elseEnd;
  var pos = from;
  while (true) {
    final macro = _nextMacro(text, pos);
    if (macro == null) return null;
    final tag = macro.body.trim().toLowerCase();
    if (_isIf(macro.body)) {
      depth++;
    } else if (tag == '/if') {
      depth--;
      if (depth == 0) {
        return (
          then: text.substring(from, elseStart ?? macro.start),
          otherwise: elseEnd == null
              ? ''
              : text.substring(elseEnd, macro.start),
          end: macro.end,
        );
      }
    } else if (tag == 'else' && depth == 1 && elseStart == null) {
      elseStart = macro.start;
      elseEnd = macro.end;
    }
    pos = macro.end;
  }
}

/// The closing `{{/name}}` of a scoped `{{name::var}}` whose tag ends at
/// [from], counting scoped openers of the same macro in between.
({int contentEnd, int end})? _findScopedEnd(
  String text,
  int from,
  String name,
) {
  var depth = 1;
  var pos = from;
  while (true) {
    final macro = _nextMacro(text, pos);
    if (macro == null) return null;
    final parts = _splitArgs(macro.body);
    final tag = parts.first.trim().toLowerCase();
    if (tag == name && parts.length == 2) {
      depth++;
    } else if (tag == '/$name') {
      depth--;
      if (depth == 0) return (contentEnd: macro.start, end: macro.end);
    }
    pos = macro.end;
  }
}

/// Raw payloads of every `{{keyword::name::value}}` and scoped
/// `{{keyword::name}}value{{/keyword}}` in [text], without evaluating
/// anything. Used for preset token accounting.
List<String> extractSetvarPayloads(String text, String keyword) {
  final values = <String>[];
  var pos = 0;
  while (true) {
    final macro = _nextMacro(text, pos);
    if (macro == null) break;
    final parts = _splitArgs(macro.body);
    pos = macro.end;
    if (parts.first.trim().toLowerCase() != keyword) continue;
    String? value;
    if (parts.length >= 3) {
      value = macro.body.substring(_valueStart(macro.body));
    } else if (parts.length == 2) {
      final scoped = _findScopedEnd(text, macro.end, keyword);
      if (scoped != null) {
        value = text.substring(macro.end, scoped.contentEnd);
        pos = scoped.end;
      }
    } else {
      continue;
    }
    final trimmed = value?.trim() ?? '';
    if (trimmed.isNotEmpty) values.add(trimmed);
  }
  return values;
}
