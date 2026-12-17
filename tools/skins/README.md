# App layouts (skins)

An app layout is what a theme picks with `"layout": {"app": {"base": "<id>"}}`.
The framework (`lib/shared/theme/app_skin.dart`) knows exactly one, Glaze's
own. Every other layout **registers itself**: the framework only offers the
registry (`AppSkins.register`) and reads it everywhere a layout matters —
the router, the first-run tour, translations, the tab lookup, the built-in
theme list and the theme editor's layout picker. Nothing in Glaze's core
names a skin.

User docs: `site/docs/themes-app-layout.*.md`; how the switches and
per-screen styling work: `docs/THEME_LAYOUTS.md` § App layout.

**Glaze R** (`lib/skins/glaze_r/`, the screens of RafiHDW's
[Glaze-R](https://github.com/RafiHDW/Glaze-R) fork) is the example skin: it
uses every hook the framework has. A fork's author maintains its screens;
Glaze only pulls them in with `sync.dart`. Keeping up with Glaze's current
version is on the fork.

## What a layout can bring

A layout is one `AppSkin`, declared as a top-level `skin` in
`lib/skins/<id>/skin.dart`:

| Field | What it does | Null / empty means |
|-------|--------------|--------------------|
| `id` | what a theme writes in `layout.app.base` (`^[a-z][a-z0-9_-]*$`) | — |
| `name`, `author`, `source` | the layout picker's label, credits | — |
| `layout` | the switches it starts from (tab bar, captions, sheet edge, errors, transitions) | — |
| `router` | its own route tree, built on the app's root navigator | Glaze's screens |
| `onboarding` | its own first-run tour | Glaze's tour |
| `translations` | a folder of `<lang>.json` with strings Glaze lacks | none |
| `shellBranches` | first path segment → tab index in its shell | no tabs of its own |
| `themes` | ready-made themes listed on the Built-In tab | none |

A light layout is only `layout` (plus maybe `themes`): Glaze's screens, drawn
with other switches. A heavy one also has `router`, and its screens replace
Glaze's while a theme picks it.

`lib/skins/installed_skins.dart` registers every `lib/skins/*/skin.dart` at
start (`main.dart` calls `registerInstalledSkins()`). It is generated:

```sh
dart run tools/skins/sync.dart --index
```

A sync rewrites it too. A theme whose base this build has not installed still
loads, with Glaze's layout, and keeps the id for a build that has it.

## Adding a layout

Light (switches only):

1. Create `lib/skins/<id>/skin.dart` with `final skin = AppSkin(...)`.
2. `dart run tools/skins/sync.dart --index`.

From a fork's screens:

1. Write `tools/skins/<id>/sync_config.json` (start from `glaze_r`'s:
   `forkName`, `forkUrl`, `include`, `exclude`, `rewrites`).
2. Write `lib/skins/<id>/skin.dart` and `lib/skins/<id>/compat/compat.dart`
   by hand (an empty library is a fine start).
3. Sync (below), add the asset folders it prints to `pubspec.yaml`, and fix
   what `flutter analyze lib/skins/<id>` reports.

## What is generated and what is not

| Path | Who writes it |
|------|---------------|
| `lib/skins/<id>/**` except `skin.dart` and `compat/` | `sync.dart` — never edit |
| `lib/skins/<id>/MANIFEST.json` | `sync.dart`: the fork commit and every file it wrote |
| `lib/skins/<id>/skin.dart`, `lib/skins/<id>/compat/` | by hand; the sync never touches them |
| `lib/skins/installed_skins.dart` | `sync.dart` (`--index`, and every sync) |
| `assets/chat_webview/skins/<id>/**` | `sync.dart`: the fork's chat page |
| `assets/skins/<id>/translations/*.json` | `sync.dart`: the fork's strings Glaze lacks |
| `tools/skins/<id>/sync_config.json` | by hand |

## Pulling a new fork version

```sh
git clone https://github.com/RafiHDW/Glaze-R ../glaze-r   # or git pull there
dart run tools/skins/sync.dart --skin glaze_r --fork ../glaze-r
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
2. Copies them to the same path under `lib/skins/<id>/`. Imports between
   copied files stay in the skin; every other import points at Glaze's own
   file. So the skin runs on Glaze's database, providers and services, and
   the fork's own changes to those are left behind.
3. Adds `import compat.dart` to every copied file and applies the
   `rewrites` in `sync_config.json`.
4. Copies the fork's chat page into `assets/chat_webview/skins/<id>/`, writes
   the fork's translation keys Glaze lacks, and rewrites the skin index.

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
