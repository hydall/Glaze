# Glaze R screens

`lib/skins/glaze_r/` holds the screens of RafiHDW's
[Glaze-R](https://github.com/RafiHDW/Glaze-R) fork, ported to run on Glaze's
own core. The app uses them while the active theme's app layout is `glaze-r`
(the stock **Glaze R** theme, or any theme with `"layout": {"app": {"base":
"glaze-r"}}`). Users docs: `site/docs/themes-app-layout.*.md`; how it is wired:
`docs/THEME_LAYOUTS.md` § App layout.

The fork's author maintains the screens. Glaze only pulls them in with
`sync.dart`; keeping up with Glaze's current version is on the fork.

## What is generated and what is not

| Path | Who writes it |
|------|---------------|
| `lib/skins/glaze_r/**` except `compat/` | `sync.dart` — never edit |
| `lib/skins/glaze_r/MANIFEST.json` | `sync.dart`: the fork commit and every file it wrote |
| `lib/skins/glaze_r/compat/compat.dart` | by hand |
| `assets/chat_webview/skins/glaze_r/**` | `sync.dart`: the fork's chat page |
| `assets/skins/glaze_r/translations/*.json` | `sync.dart`: the fork's strings Glaze lacks |
| `tools/glaze_r/sync_config.json` | by hand |

## Pulling a new fork version

```sh
git clone https://github.com/RafiHDW/Glaze-R ../glaze-r   # or git pull there
dart run tools/glaze_r/sync.dart --fork ../glaze-r
dart run build_runner build --delete-conflicting-outputs   # only if it says so
flutter analyze lib/skins
```

`sync.dart` finds where the fork branched off Glaze (it fetches Glaze's `main`
into the fork clone; pass `--base <sha>` to skip that), then:

1. Picks the fork's **interface** files that differ from that point: widget
   and screen files under `lib/features/` and `lib/shared/`, the router, and
   the helpers they lean on (sort orders, labels, colour maths) as long as
   they hold no app state and declare no type Glaze also declares. Files the
   fork added come along when a picked file imports them.
2. Copies them to the same path under `lib/skins/glaze_r/`. Imports between
   copied files stay in the skin; every other import points at Glaze's own
   file. So the skin runs on Glaze's database, providers and services, and
   the fork's own changes to those are left behind.
3. Adds `import compat.dart` to every copied file and applies the
   `rewrites` in `sync_config.json`.
4. Copies the fork's chat page into `assets/chat_webview/skins/glaze_r/` and
   writes the fork's translation keys Glaze lacks.

It prints asset folders missing from `pubspec.yaml` and rewrites that matched
nothing — the second means the fork changed that spot; fix or drop the rule.

## When the skin stops compiling

`flutter analyze lib/skins` tells you what the fork expects that Glaze's core
does not have. In order of preference:

- **A name the fork added to a shared file** (a getter on `ThemePreset`, a
  constant, a provider, a function): declare it in `compat/compat.dart`,
  usually as an extension mapped onto what Glaze has.
- **A call site that cannot work on Glaze's core** (a constructor argument
  Glaze's widget does not take, an enum case Glaze added): add a rewrite to
  `sync_config.json`. Literal or `"regex": true` with `$1`-style groups; give
  it a `why`.
- **A type both sides must share** (the skin hands it to its own copy of a
  file the fork left unchanged): add that file to `include`, which also takes
  files the fork did not change.
- **A file that must stay Glaze's** (it owns state the rest of the app
  reads): add it to `exclude`.

Sync again after each change: the tool owns every generated file.
