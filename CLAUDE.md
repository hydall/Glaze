# Glaze

Native LLM frontend for AI roleplay. Flutter rewrite of the original Vue + Capacitor
app, which is archived on the `legacy-vue` branch.
**Stack:** Flutter 3.44 + Riverpod 3 + Drift (SQLite) + GoRouter. **Language:** Dart only. **License:** AGPL-3.0.

Architecture: `docs/ARCHITECTURE.md`. Workflow (git, PRs, Trello): `docs/WORKFLOW.md`.

## Answering

- Write plainly and concisely. Plain language, no buzzwords, no jargon padding.
- Do not quote code or cite `file:line` references in answers unless the user
  asks for them. Describe what the code does in words instead.
- These rules apply to chat replies only, not to commit messages, PR bodies, or
  code comments.

## Commands

Flutter and Dart must be available on `PATH`. Alternatively, set
`FLUTTER_ROOT` to the local Flutter SDK directory.

```powershell
# Preferred — try PATH first:
flutter analyze

# Optional PowerShell fallback when FLUTTER_ROOT is set:
& "$env:FLUTTER_ROOT\bin\flutter.bat" <subcommand>
```

Full examples:

```powershell
flutter analyze                          # Lint + typecheck
flutter analyze lib/foo.dart             # Analyze single file
flutter test                             # Run all tests
flutter test test/bar_test.dart          # Run single test file
flutter build windows                    # Production build
dart run build_runner build              # Regenerate after editing freezed/drift models

# Same commands via FLUTTER_ROOT (fallback if Flutter is not on PATH):
& "$env:FLUTTER_ROOT\bin\flutter.bat" analyze
& "$env:FLUTTER_ROOT\bin\flutter.bat" test
& "$env:FLUTTER_ROOT\bin\flutter.bat" test test/bar_test.dart
& "$env:FLUTTER_ROOT\bin\flutter.bat" build windows
& "$env:FLUTTER_ROOT\bin\dart.bat" run build_runner build
```

For `flutter run` (dev server), see below — the agent cannot run it.

**`flutter run` is unavailable to the agent because it is long-running and
interactive.** Use only one-shot commands such as:

- `flutter analyze`
- `flutter test`
- `dart run build_runner build --delete-conflicting-outputs`
- `dart run easy_localization:generate -S assets/translations -s en.json -f keys -o locale_keys.g.dart`

Fall back to `& "$env:FLUTTER_ROOT\bin\flutter.bat"` if `flutter` is not on
`PATH`. If runtime or hot-reload verification is required, ask the user to run
`flutter run -d <platform>` in a separate terminal and report the result.

Web is **not** a target platform — `lib/` imports `dart:io` without conditional stubs, and Drift/`sqlite3_flutter_libs`, `photo_manager` and the WebView bridge have no web support. Target Windows, Android, iOS, macOS or Linux.

**Hot restart after JS asset changes:**
When files in `assets/chat_webview/` are modified, the user must **hot restart** (press `R`). Hot reload (`r`) doesn't rebuild the asset bundle.

## Diagnostic error capture commands (PowerShell — user terminal)

Run these from the project root in **your PowerShell terminal**. These are for the user's convenience; the agent runs `flutter analyze`/`flutter test` directly via the bat file.

These commands:
- Run `flutter analyze` / `flutter test`
- Keep **only build-crashing errors** (or test failures) — warnings/hints are filtered out
- Overwrite `analyze_errors.txt` / `test_failures.txt` on every run (the files are gitignored, see `.gitignore`)
- Print the result in the terminal so you can easily select & copy

**Analyze — only errors that would crash a build + final count:**

```powershell
flutter analyze 2>&1 | Select-String -Pattern '^(error|• error|\d+ errors)' | Set-Content -Path analyze_errors.txt -Encoding UTF8; Get-Content analyze_errors.txt
```

**Tests — failures + summary:**

```powershell
flutter test 2>&1 | Select-String -Pattern '(FAIL|error|failed|^\d+ tests? failed|^\d+ passing)' | Set-Content -Path test_failures.txt -Encoding UTF8; Get-Content test_failures.txt
```

After running the command, just tell the agent:
- "Прочитай analyze_errors.txt"
- "Прочитай test_failures.txt"

The agent will read the file from the workspace root using its tools and can then analyze/fix the issues.

If you ever want the **full** raw output (including warnings), use:

```powershell
flutter analyze 2>&1 | Tee-Object -FilePath analyze_full.txt -Encoding UTF8; Get-Content analyze_full.txt
```

(And the same pattern for `flutter test` → `test_full.txt`.)

## Code Conventions

### Flutter Widgets
- **Build on the Glaze UI kit** (`lib/shared/widgets/`) — `GlazeScaffold`, `SheetView` / `GlazeBottomSheet`, `GlazeTabBar`, `GlassSurface`, `MenuGroup`, `GlazeToast`… Reach for bare Material only when the kit has no equivalent. What-instead-of-what table: `docs/UI_KIT.md`
- **ConsumerWidget / ConsumerStatefulWidget** for anything that reads Riverpod
- **StatelessWidget / StatefulWidget** for pure UI with no state
- Keep widgets small — extract sub-widgets when > 200 lines
- Use `const` constructors everywhere possible

### State Management
- **Riverpod** only — no Provider, no BLoC, no GetX
- **AsyncNotifierProvider** for data from DB
- **StateProvider / NotifierProvider** for UI state
- **ref.watch** for rebuild, **ref.listen** for side effects, **ref.read** for callbacks
- Use `ref.watch(provider.select(...))` for granular rebuilds during streaming

### Navigation
- **GoRouter** for route definitions
- Named routes: `/`, `/chat/:charId`, `/settings/api`
- **Sub-screens need an explicit back button** — `leading: BackButton(onPressed: () => context.go('/parent'))` — GoRouter `go()` replaces the stack and won't add one automatically

### File Naming
| Type | Convention | Example |
|------|-----------|---------|
| Screens | snake_case + `_screen.dart` | `character_list_screen.dart` |
| Widgets | snake_case | `chat_bubble.dart` |
| Models | snake_case | `character.dart`, `chat_message.dart` |
| Providers | snake_case + `_provider.dart` | `character_provider.dart` |
| Repositories | snake_case + `_repo.dart` | `character_repo.dart` |
| Services | snake_case + `_service.dart` | `prompt_builder_service.dart` |

### Theme
- Material 3 with `colorSchemeSeed`
- Each theme preset has a manually set type (`themeMode`: dark / light / same as device) that sets its brightness
- "Follow device theme" (settings → Appearance) swaps between two user-picked presets as the device goes light or dark
- Colors in `lib/shared/theme/app_colors.dart`
- Theme in `lib/shared/theme/app_theme.dart`

## Storage

| Data | Backend | Pattern |
|------|---------|---------|
| Characters | Drift `Characters` table | Repository |
| Chat sessions | Drift `ChatSessions` table | Repository |
| Regular presets | Drift `presets` table | `PresetRepo` |
| Studio presets | Drift `studio_preset_rows` table | `StudioPresetRepo` |
| API config | Drift `ApiConfigs` table | Repository |
| Personas | Drift `Personas` table | Repository |
| Images | File system (`dart:io` Platform) | Image storage service |

### Runtime data location

- The SQLite database is `glaze.db` under the data root returned by
  `getAppDataDir()` in `lib/core/utils/platform_paths.dart`; do not assume it is
  inside the repository.
- On Windows, use these canonical environment-relative paths directly. Agents
  should not search the codebase merely to rediscover them:
  - local development, feature branches, and nightly: `%APPDATA%\Glaze-nightly\glaze.db`
  - stable: `%APPDATA%\Glaze\glaze.db`
  In PowerShell, resolve `%APPDATA%` through `$env:APPDATA`; never hard-code a
  user's profile directory.
- Desktop data roots are build-channel-specific: stable uses `Glaze`, while
  nightly uses `Glaze-nightly`. `buildChannel` defaults to `nightly`
  when no `BUILD_CHANNEL` dart define is supplied, so local development and
  feature-branch runs normally use the nightly data root. See
  `lib/core/constants/build_channel.dart`.
- Android and iOS separate channels by application/bundle ID and keep the
  inner data folder named `Glaze`.

### Preset storage and code

Regular roleplay presets and Studio presets are separate domains even though
both are stored in the same `glaze.db` database. Their IDs may overlap; never
read or write one through the other domain's table or repository.

| Domain | Drift table | Repository | Main code directories |
|--------|-------------|------------|-----------------------|
| Regular presets | `presets` | `lib/core/db/repositories/preset_repo.dart` | `lib/features/presets/`, `lib/core/models/preset.dart` |
| Studio presets | `studio_preset_rows` | `lib/core/db/repositories/studio_preset_repo.dart` | `lib/features/studio/`, Studio-specific files under `lib/features/presets/`, and `lib/core/models/studio_*` |

The table declarations for both domains live in
`lib/core/db/tables/studio_and_presets.dart`. Studio seed data lives separately
in `lib/core/db/studio_preset_seed.dart`.

## Architecture Layers

```
UI (screens/widgets)
  → Riverpod providers (state + business logic)
    → Repositories (DB abstraction)
      → Drift / SQLite (persistence)
    → Services (LLM, prompt builder, macro engine)
      → Dio (HTTP/SSE)
```

## Context-Sensitive Rules

When editing files matching a pattern below, READ the corresponding rule file FIRST:

| When editing... | Read this |
|----------------|-----------|
| Generation, transport, streaming, abort | `docs/rules/generation.md` |
| Any async boundary, DB writes | `docs/rules/race-conditions.md` |
| Drift reads/writes, repositories | `docs/rules/database.md` |
| Architecture details, full flow | `docs/ARCHITECTURE.md` |
| Formal invariants with code references | `docs/INVARIANTS.md` |
| Message rendering — `assets/chat_webview/formatter/`, `renderer/`, `useVirtualScroll.js` | `docs/rules/message-rendering.md` + `docs/INVARIANTS.md` (INV-MR1–9) |
| A theme's own layout (templates for messages and chrome, theme CSS) | `docs/THEME_LAYOUTS.md` |
| App layout, a theme's own elements and screens (`lib/shared/theme/app_layout.dart`, `screen_style.dart`, `theme_widgets/`) | `docs/THEME_LAYOUTS.md` § App layout |
| Custom `==...==` markdown markers | `docs/markdown-markers.md` |
| Windows/build failures, dependency overrides | `docs/BUILD_NOTES.md` |
| Class/file organization, decomposition | `docs/CODE_STYLE.md` |
| Any screen, sheet or dialog — which widget to reach for | `docs/UI_KIT.md` |
| JS extension bridge (`glaze.*`), panel iframe, headless engine, capability permissions, periodic/afterUser triggers, `executeCommand`, audio, connection profiles | `docs/ARCHITECTURE.md` § 9 + `docs/INVARIANTS.md` (INV-EG1–8, INV-JS1–6) |
| Plugins (`.glzp`, `plugin.json`), `glaze.*` bridge, consent, plugin frames and hooks, Tavo `.tpg` compatibility — `lib/features/plugins/`, `assets/chat_webview/plugins/` | `docs/ARCHITECTURE.md` § 9.1 |
| Variable storage (`chat` / `character` / `global` / `message` scopes) | `docs/rules/database.md` (atomic repo methods) |
| Build channels, dev-mode / watermark defaults, `--dart-define` wiring | `docs/RELEASE_CHANNELS.md` |
| Windows installer (`windows/installer/`), in-app updates (`lib/core/services/installer_update/`) | `docs/WINDOWS_INSTALLER.md` |

## Workflow

- Branch (`feat/xxx`) off `main`, push to `origin`, open a PR — see `docs/WORKFLOW.md` for branching, Trello, and cleanup checklists.
- **Feature branches are based on `main`** — all development happens there; there is no `nightly` branch any more.
- Open PRs only against upstream repository `hydall/Glaze` (base: `hydall/Glaze:main`), not against fork repos.
- PR title and body are **in English**, and the body lists the changes as bullets (one bullet per change, `##` headings when a PR carries several independent fixes) plus how it was verified. Full rules: `docs/WORKFLOW.md` § PR title and body.
- PRs are squash-merged and gated on CI (`.github/workflows/ci.yml` — `flutter analyze` + `flutter test` + the WebView render suite in `test/webview_js`); a red check blocks the merge.
- Releases are cut from `main` (the `stable` channel) by `.github/workflows/auto-release.yml` once a week, leaving out the last 24 hours of commits; the release then gets its site article and Discord/Telegram posts. Channel semantics: `docs/RELEASE_CHANNELS.md`, release flow: `docs/WORKFLOW.md`.
- Run `dart run build_runner build` after changing any freezed/drift model.
- Single responsibility: split a class before it grows past ~200-250 lines (thin orchestrators, fat specialists, constructor injection). Details: `docs/CODE_STYLE.md`.

## Do NOT

- Add Provider/BLoC/GetX — Riverpod only
- Use WebSocket for LLM streaming (SSE only)
- Break SillyTavern V2 format compatibility for character cards
- Store API keys in plain text in Drift
- Mutate state directly — use immutable patterns with freezed
- Forget `ref.watch` select for streaming UI (causes full rebuild per chunk)
- Build a screen or sheet on bare Material (`TabBar`, `Card`, `OutlinedButton`, `Chip`, `SnackBar`, `AlertDialog`…) when `lib/shared/widgets/` has the Glaze equivalent — check `docs/UI_KIT.md` first
- Commit directly to `main` — always use a feature branch
- Bypass `_requireCapability` in the JS bridge — every `glaze.*` method must enforce the matching capability (default-deny)
- Run user JS in a same-origin iframe — panel/sandbox scripts go in `sandbox="allow-scripts"` (no `allow-same-origin`)
- Read-modify-write a `ChatSession` / `Character` from outside the dedicated atomic repo methods (chat/character variable scopes)
