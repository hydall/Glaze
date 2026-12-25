# Theme layouts

A theme can bring its own layout, not just its colors: HTML templates that
rearrange the messages, the chat header, the message box (composer) and the
drawer's cards and tabs, plus stylesheets for the chat page and for the chrome.

The layout lives in the theme preset, travels with it in export/import, and is
read from a theme file's `layout` object. There is no in-app code editor —
themes are written outside the app and imported.

The engine is `assets/chat_webview/chrome/template.js`; the message side is
`assets/chat_webview/renderer/theme_layout.js`, the chrome side
`assets/chat_webview/chrome/skin.js`.

## File format

```json
{
  "name": "Cards",
  "accentColor": "#C42A4A",
  "layout": {
    "message": "layout/message.html",
    "css": "layout/chat.css",
    "settings": "settings.json",
    "chrome": {
      "header": "layout/header.html",
      "composer": "layout/composer.html",
      "card": "layout/card.html",
      "tab": "layout/tab.html",
      "css": "layout/chrome.css"
    }
  }
}
```

Every value is either the path of a file inside the theme archive (`.zip` /
`.gtheme`) or the markup/CSS itself. A path that is not in the archive is
ignored, not treated as inline text. `elements` holds the theme's own reusable
pieces — see [Own elements](#own-elements). The flat spelling also works when a
`chrome` object is inconvenient:

```json
"layout": {
  "message": "...", "css": "...",
  "header": "...", "composer": "...",
  "drawerCard": "...", "drawerTab": "...", "chromeCss": "..."
}
```

Missing parts keep the built-in look for that surface. Each part is capped at
256 KiB. `settings` is the theme's own Chat screen in the editor — see
[Settings](#settings).

## Template syntax

```
{{ name }}                     a value, or part of an attribute value
g-if="cond"                    draw the element only when cond holds
g-else-if="cond" g-else        branches of the g-if right before them
g-each="pins" g-as="pin"       repeat the element for each item
<g-part name="content">        where one of the app's pieces goes
<g-icon name="search">         a named glyph from chrome/icons.js
<g-icon value="{{icon}}">      a glyph the data carries
g-action="regenerate"          a tap on it does that action
<g-use element="chip" …>       one of the theme's own elements
<g-slot>                       in an element: what was written inside g-use
```

Expressions are paths (`swipe.total`), string and number literals, `!`,
`==`, `!=`, `<`, `<=`, `>`, `>=`, `&&`, `||` and `a ? b : c`. Inside
`g-each` the item's fields are in scope bare (`{{label}}`) and under its name
(`{{pin.label}}`); `{{index}}` is the position.

`g-icon name` takes any name exported by `assets/chat_webview/chrome/icons.js`;
a message's own icons come as data instead (`<g-icon value="{{swipeIcon}}">`).

Allowed markup: common text and layout elements (`div`, `span`, `p`, headings,
lists, `table`, `button`, `img`, `svg` and its shapes, …). A `script`,
`style`, `iframe`, `a`, event handler or `id` is dropped, and so is anything
inside it. Inline `style` may only load `data:` images.

### Own elements

`layout.elements` names pieces of markup of the theme's own (inline or a path
in the archive, like any part), for every template of the theme to draw:

```json
"elements": {
  "panel": "<section class=\"panel {{tone}}\"><h4>{{title}}</h4><g-slot></g-slot></section>",
  "chip": "layout/chip.html"
}
```

```html
<g-use element="panel" title="{{name}}" tone="hot">
  <g-use element="chip" g-each="pins" g-as="pin" icon="{{pin.icon}}"></g-use>
  <g-part name="content"></g-part>
</g-use>
```

- Every attribute of `g-use` but `element` is data inside the element. A
  single `{{expr}}` keeps its value (a list, a yes/no, an icon); anything else
  is text. Write names without a dash (`iconSize`). An element also reads the data of the template around it.
- `<g-slot>` draws what is inside the `g-use`, which reads the data where it
  was written; the slot's own content shows when there is nothing.
- `g-if`, `g-else` and `g-each` work on `g-use`; `g-action` goes on an element
  inside. Pieces and actions work inside elements as anywhere else.
- Elements may use each other. One that uses itself, or a template that comes
  to more than 5000 nodes, is dropped. A theme has at most 64; names are
  letters, digits, `-` and `_`.
- An image `src` accepts an attribute only when it was handed down as a bare
  path to the app's own URL (`lookupUrl` in `template.js`), so an element
  cannot put a message into an address.

## Data and pieces

### Messages

`message` lays out each message. The app still builds the header, the body and
the footer; the template chooses where they go and what to show around them.

| Piece      | What it is                                                   |
|------------|--------------------------------------------------------------|
| `header`   | the whole header (avatar + name + time)                      |
| `avatar`   | the avatar                                                   |
| `name`     | the name, with the message index and memory badge            |
| `time`     | the time (and the hidden-message eye)                        |
| `guidance` | the guidance block, if the message has one                   |
| `content`  | the content stack: reasoning, body, image, footer            |
| `footer`   | the footer with the swipe arrows, regenerate and menu        |

A piece the template does not place is kept out of sight, not removed, so
live updates (a new swipe, a token count, a name change) keep working.

| Field | |
|---|---|
| `id`, `role`, `isUser`, `isChar`, `isSystem` | identity of the message |
| `name`, `initial`, `avatarUrl`, `avatarColor`, `persona` | who sent it |
| `text`, `reasoning` | as sent by the app (already formatted for display) |
| `timestamp`, `time`, `date` | timestamp and ready-made labels |
| `index` | 1-based message number (`null` when unknown) |
| `swipe.index`, `swipe.total` | 1-based current variation |
| `tokens`, `genTime`, `model` | generation stats (`''` when absent) |
| `isLast`, `isError`, `isHidden`, `isTyping` | state flags |

`g-action` on a message element uses the app's own message actions, with the
message id filled in: `open-actions`, `regenerate`, `translate`, `swipe-left`,
`swipe-right`, `greeting-prev`, `greeting-next`, `agent-swipe-left`,
`agent-swipe-right`, `memory-click`, `inject-click`, `toggle-hidden`,
`output-limit-click`, `macro-limit-click`, `rerun-cleaner`, `toggle-guided`, `edit-save`,
`edit-cancel`, `stop`.

### Header

Pieces: `back`, `title` (the whole title box, the character block inside it),
`character` (just the character block, with the inline search field on
desktop), `avatar`, `name`, `session`, `search` (the search button). The
mobile search field lives inside `title`, so a layout that wants a working
search places `title`.

| Field | |
|---|---|
| `title`, `session` | what the character block shows |
| `avatar.url`, `avatar.initial` | the picture, or the letter |
| `search.available`, `search.open`, `search.desktop` | the search control |
| `flush`, `hidden` | desktop edge-to-edge, hidden-on-scroll |

Actions: `back`, `character`, `avatar`, `search`, `closeSearch`, and three
the built-in bar does not have: `presets` and `api` (the quick preset and
connection switchers, `chat_quick_switchers.dart`) and `drawer` (opens or
closes the tools drawer).

### Composer

Pieces: `attachments`, `pill` (the whole input surface), `guidance`,
`input` (the text field), `row`, `pins`, `send`.

| Field | |
|---|---|
| `placeholder`, `hasText`, `readOnly` | the field |
| `guidance`, `attachments` | presence, and the attachment count |
| `pins` | `[{ key, icon }]` — the pinned buttons |
| `send.icon`, `send.enabled` | the send button |
| `send.kind` | what it does now: `idle` (the empty field's action, impersonation by default), `send`, `confirm` (a guided impersonation), `stop`; also the button's class, `.gc-send-<kind>` |

The text stays in the field the template placed: it is still the app's
textarea, so the keyboard, draft and send behave as before. Actions: `send`,
`focus`, `pin` (inside `g-each="pins"`: taps that pin, so a layout can draw
the pinned buttons its own way) and `attach` (picks images, pinned or not).

### Drawer

`card` replaces the inside of every drawer card; `tab` replaces the inside of
a tab. The card and tab themselves stay the drawer's, so taps, long-press
drags and the edit badges work as before.

| Card field | |
|---|---|
| `label`, `status`, `icon`, `statusIcon` | what the card shows |
| `kind`, `add`, `editing`, `tab` | what it is (`tools` / `actions`) |

| Tab field | |
|---|---|
| `label`, `icon`, `active`, `index` | the tab |

## Stylesheets

- `css` is added to the chat page: messages, separators, the scroll area. It
  cannot reach the chrome (the chrome lives in a closed shadow root).
- `contentCss` is added inside every message's shadow root — the only way to
  style what the markdown renderer writes (code blocks, headings, quotes,
  tables, links). It is injected into each message separately, so its
  selectors apply per message body and nowhere else.
- `chrome.css` is added inside the chrome: use it to style what the header,
  composer and drawer templates drew, together with the chrome's own
  `--gc-*` variables (accent, text, corner radius, …), among them
  `--gc-accent-container`, `--gc-on-accent-container`,
  `--gc-error-container` and `--gc-on-error-container` for a send button
  that changes with `.gc-send-<kind>`.

Both go through the same sanitizer: `url()` may load `data:` images only, and
`@import`, `@font-face`, `expression()` and any escape that could hide a
`url()` are dropped, together with the rule they are in. A theme is a shared
file, so it must not be able to send what it is shown anywhere.

An image `src` is either a `data:` URL written in the template or one bare
`{{path}}` that the app provides (an avatar). Nothing else loads.

## Settings

A theme can declare its own settings for the theme editor's **Chat** screen
in `layout.settings` — the declaration itself, or the path of a JSON file in
the archive. A declaration replaces the built-in Chat screen as a whole: its
tabs (picked from the dropdown under the editor's header), the groups in each
tab and the rows in each group. A theme without one gets the built-in screen,
which is itself such a declaration (`lib/shared/theme/default_chat_settings.dart`).

```json
{
  "tabs": [
    {
      "id": "theme", "label": { "en": "Theme", "ru": "Тема" }, "icon": "brush",
      "groups": [
        {
          "header": "Cards",
          "items": [
            { "type": "color", "key": "card-edge", "label": "Card edge", "default": "#C42A4A" },
            { "type": "slider", "key": "card-pad", "label": "Padding", "min": 4, "max": 24, "step": 1, "unit": "px", "default": 12 },
            { "type": "switch", "key": "compact", "label": "Compact header" },
            { "type": "select", "key": "edge", "label": "Edge side",
              "options": [{ "value": "left", "label": "Left" }, { "value": "top", "label": "Top" }] },
            { "field": "userBubbleColor", "when": "chatLayout == 'bubble'" }
          ]
        }
      ]
    }
  ]
}
```

A row is one of:

- `{"field": …}` — one of the preset's own chat fields, drawn exactly as the
  built-in screen draws it. The fields a theme may use: `chatLayout`,
  `chatBgMode`, `chatBgColor`, `chatBgImage`, `chatFontMode`, `chatFontSize`,
  `chatLetterSpacing`, `userMessageFontWeight`, `charMessageFontWeight`,
  `userBubbleColor`, `charBubbleColor`, `userBubbleRadius`,
  `charBubbleRadius`, `avatarStyle`, `avatarScale`, `showUserAvatar`, `showCharAvatar`, `showUserName`,
  `showCharName`, `hideMessageId`, `hideGenerationTime`, `hideTokenCount`,
  `hideTps`, `userQuoteColor`, `charQuoteColor`, `userTextColor`, `charTextColor`,
  `userItalicColor`, `charItalicColor`, `textBgOpacity`. Without a `label` it
  keeps the app's own.
- A value of the theme's own: `type` is `color`, `slider` (`min`, `max`,
  `step`, `unit` — one of `px % em rem deg s ms` — and `percent` to show it
  ×100), `switch` or `select` (`options`), with a `key` (letters, digits, `-`
  and `_`) and a `default`.
- `{"type": "subheader"}` or `{"type": "note"}` with a `label`.

Labels are a string, one string per language (`{"en": …, "ru": …}`), or
`"@key"` for one of the app's own translations. Tab icons are one of
`text_fields palette tune chat image brush star layers person auto_awesome`.
`description` adds a line under a row.

`when` on a group or a row shows it only while the condition holds. It reads
the preset's fields by name (`chatLayout`, `chatBgMode`, …), the theme's own
values by key (or `theme.key`), and `desktop` / `mobile`; it has `!`, `==`,
`!=`, `<`, `<=`, `>`, `>=`, `&&`, `||`, parentheses, strings, numbers,
`true`, `false` and `null`. A condition that does not parse holds.

The theme's own values reach it three ways, on the chat page and in the
chrome alike:

| | |
|---|---|
| `--theme-<key>` | a CSS variable: the colour, the number with its unit, `1`/`0` for a switch, the option of a select |
| `theme-<key>` | a class, while a switch is on |
| `theme-<key>-<value>` | a class for the chosen option of a select |

On the page the variables are on the document and the classes on
`#chat-container`; in the chrome both are on its root (`.gc`), so `chrome.css`
reads them there. A message template also gets them as `theme.<key>`
(`g-if="theme.compact"`). Only colours, numbers and plain words get through, so
a value can never carry a `url()` into a stylesheet.

## Template

`docs/theme_template/` is a theme to start from: `theme.json`, a message
template with an element of its own (`chip`) and stylesheets in `layout/`, and `settings.json` — the built-in Chat
screen's declaration (the Font, Colors and General tabs) with one more tab of
the theme's own settings, used by its stylesheets. Zip the folder's contents
(so `theme.json` is at the root of the archive) and import it.

The editor's preview (the eye button in its header) is the chat page itself
(`assets/chat_webview/theme_preview.html`): the same renderer, stylesheet,
chrome and theme layout, fed a few sample messages — what it shows is what a
chat will show.

## Tavo themes

A Tavo `.thm` (a ZIP with `theme.json` and `assets/`) imports through the same
dialog. The base colors, fonts, bubbles, avatars, background and its image are
mapped onto the preset. The theme's `custom_css` is kept as well:

- selectors that style `.tavo-message-content` itself, bubbles, avatars,
  speaker names, reasoning, attachments and action buttons go to the page
  stylesheet; the page carries the public `.tavo-*` names as aliases next to
  its own classes (`lib/shared/theme/tavo_theme_css.dart`);
- selectors that reach the text inside a message (`.tavo-message-content p`,
  `q::after`, `blockquote > *`) go to each message's shadow root, with the
  user/character distinction kept as `:host(.user)` / `:host(.char)`;
- composer selectors go to `chrome.css`, where `gc-pill`, `gc-input` and the
  send button carry the matching `.tavo-composer-*` aliases;
- `url("theme/assets/…")` is replaced with the file from the archive as a
  `data:` image. External URLs and fonts are not fetched.

Only Tavo's documented public selectors are translated; private classes may
match by accident but are not covered. Visual-novel display mode has no Glaze
equivalent and is imported as a normal chat. The result is an ordinary Glaze
preset: it can be edited, exported and shared like any other.

## Worked example

`layout/message.html`:

```html
<div class="card {{role}}">
  <div class="who">
    <g-part name="avatar"></g-part>
    <span class="nm">{{name}}</span>
    <span class="idx" g-if="index">#{{index}}</span>
    <span class="sw" g-if="swipe.total > 1">{{swipe.index}}/{{swipe.total}}</span>
  </div>
  <g-part name="content"></g-part>
  <div class="tools">
    <button g-action="swipe-left"><g-icon name="arrow_back_ios_new_rounded"></g-icon></button>
    <button g-action="swipe-right"><g-icon name="north_east"></g-icon></button>
    <button g-action="open-actions"><g-icon name="menu_book_outlined"></g-icon></button>
  </div>
</div>
```

`layout/chat.css`:

```css
.card { border-radius: 18px; padding: 12px; background: var(--char-bubble-bg); }
.card.user { background: var(--user-bubble-bg); }
.who { display: flex; gap: 8px; align-items: baseline; }
.tools { display: flex; gap: 6px; justify-content: flex-end; }
```

`layout/header.html`:

```html
<div class="bar">
  <button g-action="back"><g-icon name="arrow_back_ios_new_rounded"></g-icon></button>
  <g-part name="title"></g-part>
  <button g-action="search"><g-icon name="search"></g-icon></button>
</div>
```

## App layout

Everything around the chat — the tab bar, section captions, sheets, error
cards, page transitions, whole screens — is native Flutter, so a theme cannot
template it with HTML. `layout.app` (exported as the preset's top-level
`appLayout`) works on three levels instead: switches, elements and screens. Glaze itself names no layout and no
theme: whatever a theme looks like comes from its own file.

### Switches

Named switches Glaze's own widgets read. A theme sets any of them; the rest
keep the classic look.

```json
"layout": { "app": { "navBar": "bar", "transitions": "fade" } }
```

| Key | Values (first is the default) | Read by |
|-----|--------|---------|
| `navBar` | `floating`, `bar` | `GlassNavBar`, `GlassNavRail`, `NavTabButton` |
| `appBar` | `glass`, `flat` | `GlazeAppBar` (every screen's header, the shell's, `SheetView`'s); `GlazeFlatBarFrame` gives a flat bar floating over content its background |
| `groups` | `cards`, `quiet` | `MenuGroup` and its rows (`menuGroupsQuiet`): quiet drops the card, puts a faint hairline between rows, labels in the text colour, icons in the accent and lighter headings |
| `headers` | `upper`, `sentence` | `MenuGroup` accent captions, sheet section labels |
| `sheetEdge` | `hairline`, `accent` | `glazeSheetBorder` |
| `errors` | `strip`, `calm` | `GlazeErrorBlock`, `GlazeErrorDialog` |
| `transitions` | `platform`, `fade` | `ThemeData.pageTransitionsTheme` (MaterialPage routes) |

The model is `lib/shared/theme/app_layout.dart`. It rides on the `ThemeData` as
a `ThemeExtension`, so a kit widget reads it with `GlazeAppLayout.of(context)`
and needs no provider. Import keeps only known keys with allowed values
(`GlazeAppLayout.sanitize`). To add a switch: add the enum and key there, read
it in the kit widget, and document it here and in
`site/docs/themes-app-layout.*.md`.

### Elements

`layout.app.elements` replaces parts of the UI kit with the theme's widgets
(see [Theme screens](#theme-screens-remote-flutter-widgets) for the language)
wherever Glaze draws them: draw a row once, and every settings screen, sheet
and theme screen has it. Prefer this over a new switch: a switch is a look
Glaze has to know, an element is the theme's own.

```json
"layout": { "app": {
  "widgets": "layout/widgets.rfwtxt",
  "elements": { "group": "Group", "row": "Row1" },
  "screens": { "/menu/settings": { "elements": { "row": "glaze" } } }
} }
```

| Element | Kit widget | `data.element` | Parts | Events |
|---|---|---|---|---|
| `appBar` | `GlazeAppBar` | `title`, `back` | `leading`, `title`, `actions` (list) | `back`, `title` |
| `group` | `MenuGroup` | `header`, `description`, `caption`, `nested`, `framed` | `icon`, `help`, `trailing`, `items` (list) | — |
| `subheader` | `MenuSubHeader` | `label` | — | — |
| `row` | `MenuItem` | `label`, `subtitle`, `value` | `icon`, `badge`, `trailing` | `tap` |
| `switchRow` | `MenuSwitchItem` | `label`, `description`, `value`, `enabled` | `include`, `help`, `switch` | `change` |
| `switch` | `GlazeSwitch` | `value`, `enabled` | — | `change` |
| `listItem` | `GlazeListItem` | `title`, `subtitle`, `selected`, `framed` | `leading`, `content`, `badge`, `trailing` | `tap`, `longPress` |
| `button` | `GlazeActionButton` | `label`, `tone` (`primary`, `neutral`, `destructive`), `busy`, `expand`, `enabled` | `icon` | `tap` |
| `tabs` | `GlazeTabBar` | `style` (`pill`, `underline`), `current`, `tabs` (`index`, `label`, `active`) | `icons` (list) | `select {index}` |
| `error` | `GlazeErrorBlock` | `label`, `message` | — | `copy` |

```
widget Row1 = Tap(
  onTap: event "tap" {},
  child: Padding(padding: [16.0, 12.0], child: Row(children: [
    Part(name: "icon", size: 20.0, color: data.theme.accent),
    SizedBox(width: 12.0),
    Expanded(child: Text(text: data.element.label)),
    Text(text: data.element.value),
    Part(name: "trailing"),
  ])),
);

widget Group = Column(crossAxisAlignment: "stretch", children: [
  Text(text: data.element.header),
  ...for i in data.element.items:
    Container(
      margin: [0.0, 4.0],
      color: data.theme.surfaceHigh,
      child: Part(name: "items", index: i.index),
    ),
]);
```

- `Part {name, index, size, color}` places a piece the kit widget was handed.
  A list without `index` is a column; `data.element.<list>` has an entry
  (`index`, `first`, `last`) per piece. `size` and `color` are for icons. A
  part that is not there draws nothing, and `data.element.has.<part>` is true
  for those that are.
- `nested` is a group inside another card and `framed` one inside a desktop
  window or side panel: neither needs a surface of its own. `caption` is a
  group whose header is a small accent caption.
- Events not in the table are the common ones (`push`, `set`, `menu`…).
- Besides `element`, the widget reads `theme`, `strings`, `vars` and `screen`;
  the library lists are for screens.
- `Original` is Glaze's own look of that very widget. A kit widget used inside
  its own element is Glaze's (a `row` built from `MenuItem` does not loop),
  while what comes in through `Part` is themed as usual.
- `appBar` is 56 high and fills its row, gutters included; over scrolling
  content it needs a background of its own.
- `screens[route].elements` changes them on one screen; `"glaze"` puts
  Glaze's own back.

Code: `ThemeElement` (`theme_widgets/theme_element.dart`). A kit widget wraps
its build in one, with its usual look as `classic`, and lists the element in
`kThemeElements`. A theme without elements costs it a map lookup and no
provider.

### Per-screen styling

`layout.app.screens` maps a route pattern (GoRouter `fullPath`:
`/characters`, `/menu/settings`, `/chat/:charId`) to overrides for that screen:
`preset` (theme values from `kScreenPresetKeys`), `app` (switches),
`elements` (above) and `widget` (below). `GlazeAppLayout.sanitize` keeps only those keys;
`GlazeAppLayout` carries them as `screens`.

`ScreenStyleScope` (`lib/shared/theme/screen_style.dart`) applies them: it
builds a `ThemeData` from the active preset merged with the screen's values
(fonts stay app-wide) and puts the merged preset in a `ScreenPreset`
inherited widget for widgets that read look values off the preset instead of
the theme (`GlassSurface`). Two places wrap screens in one, so screens need
nothing: `GlazeScaffold` (route read from the enclosing page) and the tab
shell (`ScreenStyleScope.router`, route read from the router's current
match, for tab pages that have no scaffold). Styles never stack; a widget
that reads `themeProvider.activePreset` for a look value should ask
`ScreenPreset.maybeOf(context)` first.

### Theme screens (Remote Flutter Widgets)

A theme can bring screens of its own. It cannot ship Dart code (the app is
compiled, and iOS forbids loading code), so it ships widget descriptions in
the text format of [`package:rfw`](https://pub.dev/packages/rfw), and Glaze
draws them natively. Code: `lib/shared/theme/theme_widgets/`.

```json
"layout": { "app": {
  "widgets": "import core.widgets; import glaze; widget Home = ...;",
  "screens": { "/": { "widget": "Home" } },
  "pages":   { "setup": "SetupPage" },
  "slots":   { "navBar": "TabBar" },
  "tabs":    [ { "glaze": "chats" }, { "page": "setup", "label": "setup", "icon": "tools" } ],
  "strings": { "en": { "hello": "Hello" }, "ru": { "hello": "Привет" } }
} }
```

| Key | What it does |
|-----|--------------|
| `widgets` | The rfw library (`widget Name = ...;`): inline, a list of lines, or in an archive the path of a `.rfwtxt` file or a list of them. At most 512 KiB; source that names a URL scheme (`https:`, `file:`…) is dropped whole. |
| `screens[route].widget` | Draws that widget in place of the screen at `route`. |
| `pages` | The theme's own pages, opened at `/t/<name>` (`kThemePageRoute`). |
| `slots` | Parts of Glaze the theme draws itself (`kThemeSlots`): `navBar`, `characterPage`. |
| `strings` | The theme's strings by language, handed over as `data.strings`. |
| `state` | The theme's own values and their starting points, read as `data.vars`. |
| `tabs` | The tab bar: Glaze tabs (`chats`, `characters`, `tools`, `menu`) and theme pages, in order, each with an optional `label` and `icon`. 2–6 tabs, at most 4 pages. |

How it is wired:

- `ThemeWidgetsSpec` (`theme_widgets_spec.dart`) is the model and its import
  rules; `GlazeAppLayout.widgets` carries it. `ThemePreset.appLayoutValue`
  parses once per map.
- `ThemeWidgetRuntime` (`theme_widget_runtime.dart`) parses the source once
  per text into an rfw `Runtime` with the libraries a theme imports:
  `core.widgets` (rfw's, with `Image` limited to `data:` URIs and app
  assets), `core.material`, and `glaze` (`glaze_widget_catalog.dart`). A
  source that does not parse is logged and draws nothing of its own.
- Tabs: `resolveShellTabs` (`lib/shared/shell/shell_tabs.dart`) turns
  `tabs` into the bar's tabs; `GlassNavBar` and `GlassNavRail` draw them.
  The shell has four extra branches (4–7) at `/tab/0` … `/tab/3` for theme
  page tabs; `shellBranchForLocation` maps them, `themeTabPage` finds the
  page. Glaze tabs a theme leaves out are hidden, their routes still open.
  The desktop sidebar keeps Glaze's own navigation.
- `ThemeScreen` (`theme_widget_view.dart`) wraps every page the router builds
  (the page helpers in `router.dart` and the tab builders). It draws the
  theme's widget for the page's route, or Glaze's screen when there is none.
  `ThemeSlot` does the same for a chrome part (`GlassNavBar` uses it for
  `navBar`).
- `ThemeWidgetView` hands the widget its data (`theme_widget_data.dart`:
  `characters` (`themeCharacterItem`), `chats`, `presets`, `personas`,
  `folders`, `selection`, `chatSelection`, `vars`, `theme` colours (with
  `accentSoft`, the accent at 16%), `route`, `screen` (with
  `navHeight` and `fabClearance`), `strings`, `inputs`, `matches`, plus a
  slot's own, e.g. `tabs`). It answers `clearInput {id}` and a slot's own
  events (`selectTab {index}`) itself and hands every other event to
  `ThemeWidgetActions` (`theme_widget_actions.dart`):
  - navigation: `go {to, params?, query?}`, `push` (same), `back`,
    `openChat {characterId, session?}`. `themeRoute` fills `:name` segments
    from `params` and adds `query`; the result must be a path inside the app
    (`appRouteOrNull`).
  - theme state: `set {key, value}` or `set {values: {...}}` (no value puts
    the theme's starting one back), `toggle {key, values?}` (flips a bool,
    or moves to the next of `values`).
  - flow: `do {events: [{event, args}]}` runs up to 16 events in order; what
    the widget added to `do` (a field's or a pager's `value`) goes on to
    each. `menu {title, items: [{label, icon, danger, event, args}]}` opens
    a bottom sheet of rows; `sheet {widget, title}` opens one of the theme's
    widgets in a bottom sheet; `toast {text}`.
  - setup: `selectPreset {id}` (turns Studio off, as the preset list does),
    `selectPersona {id}` (the global persona; no id clears it).
  - library (`lib/features/character_list/library_actions.dart`, shared with
    Glaze's own Characters screen): `openCharacter {id}`, `openRandom {ids}`,
    `editCharacter {id}`, `characterVariations {id}`, `updateFromFile {id}`,
    `addCharacter`, `createCharacter`, `importCharacter`, `importUrl`,
    `createFolder`, `renameFolder {id}`, `deleteFolder {id}`, and on `ids`:
    `toggleFavorite`, `addToFolder`, `removeFromFolder {folder}`,
    `exportCharacters`, `hideCharacters`, `deleteCharacters`,
    `characterActions`, `select`, `selectOnly`; `clearSelection`. Ids are
    checked against the real characters and folders.
- Character page: `CharacterDetailScreen` (a library character, not a
  catalog preview) wraps itself in `ThemeCharacterPage`
  (`theme_character_page.dart`). With a `characterPage` slot the theme's
  widget is drawn in the same sheet (`ThemeSlot.frame`), with
  `data.character` (`themeCharacterPageData`: the card fields, `bio`,
  prompts, greetings, the latest chats with their unread and typing
  flags). The screen answers the page's own events (`resumeChat`,
  `newChat`, `openSession {index}`, `allChats`, `importChat`,
  `characterMenu`, `editCharacter`) and closes the sheet with the chat's
  route (`character_chat_routes.dart`). Art, gallery and chat actions that
  work anywhere are `ThemeCharacterActions`: `viewCharacterArt {id}`,
  `setGroupFavorite {id, value}`, `openGallery {id}`, `viewImage {id,
  index}`, `addImage {id}`, `sessionActions {characterId, sessionId}`.
- Chat list: `ChatList` (`glaze_history_widgets.dart`) lists the chats
  lazily, one `entry` per character's variation group when the user groups
  chats (`themeChatGroups`), with unread, typing and selected flags; its
  `notice` builder covers loading, errors and empty results. The list's
  multi-select is `chatHistorySelectionProvider`, read as
  `data.chatSelection`. `ThemeHistoryActions` (`theme_history_actions.dart`)
  answers `selectChat {id}`, `clearChatSelection`, `chatActions {ids}`
  (export, rename, delete), `groupActions {sessionId}` (a new chat with the
  character or editing them, `history_group_actions.dart`, shared with
  Glaze's own list) and `refreshChats`.
- Glaze's screens inside a theme's: `AppScreen {name, title, below}`
  (`glaze_screen_widgets.dart`) draws one of `kThemeAppScreens` (`api`,
  `presets`, `personas`, `lorebooks`, `regex`, `embeddings`) in place,
  under a `SheetViewEmbed`: while the screen's `SheetView` has nothing of its
  own to step back from (`canPop`), it shows `title` and no back button,
  and `below` goes under its header. A sheet inside it is not embedded.
- The More tab by entry: `moreEntries` (`features/menu/more_entries.dart`)
  lists every place the More tab reaches as a `MoreEntry` with a stable id
  (`kMoreEntryIds`), its label, hint, live summary (persona, preset, theme)
  and `open`; a switched-off feature's entry is left out. Tools open through
  `launchToolsTile` (`tools_screen.dart`), shared with the Tools grid.
  `MoreGroup {header, ids, details}` and `MoreSearch {query, padding, child}`
  (`glaze_more_widgets.dart`) lay them out, so a theme's More screen is any
  grouping of Glaze's entries and its search covers them and every setting.
- Theme state: `state` in the widgets spec holds the theme's starting
  values (strings up to 200 characters, numbers, booleans; at most 64).
  `themeWidgetVarsProvider` (`theme_widget_state.dart`) keeps the current
  ones for the session, shared by every screen and sheet the theme draws,
  and goes back to the starting values when the theme changes. Widgets read
  it as `data.vars`. This is how a theme keeps a picked tab, sort or open
  search bar, which rfw's own `state` cannot share between widgets.
- Fields: `TextField` and `SearchField` keep their text in the view under
  their `id` (`ThemeInputs`). The view hands it back as `data.inputs.<id>`
  and the lists filtered by it as `data.matches.<id>` (`themeWidgetMatches`:
  case-insensitive, on names, tags, creator, last message). rfw cannot pass
  an event's value into its own state, so filtering lives in Glaze.
- The `glaze` library: `Original` (the screen being replaced, so a theme can
  wrap rather than redraw it), `Tr` (a Glaze string), `GlazeScaffold`
  (`titleWidget`, `onBack`, `flush` besides the title), `GlassSurface`,
  `MenuGroup`, `ListItem`, `CharacterAvatar`, `PersonaAvatar`, `GlazeIcon`
  (by name), `TabIcon`, `Spinner`, `TextField` (`bare` for a borderless
  one), `SearchField`; and from `glaze_library_widgets.dart`:
  `CharacterQuery` (the library filtered and sorted as the Characters screen
  does it, handed to a `builder`; it reads its arguments while rfw builds
  it, never inside its Consumer), `CharacterCover`, `FittedText`,
  `Marquee`, `Pager` (reports a page only when a swipe settles, so pages it
  slides past to follow `current` are not reported), `Fab`,
  `ActionButton`, `SelectionBar`, `Tap` (a ripple that keeps the text style:
  rfw's `Material` resets it), `IconButton`, `MenuItem`, `MenuSwitch`,
  `Find` (an item of a list by key), `IfEqual`, `IfEmpty`, `Fmt` (`{0}` / `{name}`
  placeholders); and from `glaze_character_widgets.dart`: `CharacterBio`
  (the creator's notes as markdown), `Collapsible` (held to a height with a
  fade and a caret to open it), `AnimatedSize`, `FadeMask` (a gradient
  mask), `SelectableText`, `ScrollWithBar` (a scrolling column with a bar
  whose builder gets the scroll `progress`), `GalleryQuery`, `GalleryTile`;
  from `glaze_history_widgets.dart`: `ChatList`, `ChatCover`, `TypingDots`,
  `MessagePreview` (a message with its inline markdown), `DateText` (the
  time today, the month and day this year, else the date), `VariationChip`,
  `Disclosure` (a header that opens a child under it; rfw's own `state`
  cannot be set from inside a builder-made widget such as a `ChatList`
  row), `BackGuard` (the system back fires an event instead of leaving,
  while `active` is true or text that is not blank); `AppScreen`; and
  `MoreGroup`, `MoreSearch`; and from `glaze_catalog_widgets.dart`:
  `Catalog` (the character catalog of the Characters screen's Discover tab,
  with its source, filter and sort controls; `query` is debounced 400 ms).
  `Tr` takes `count` for plural strings; `data.screen` has `size`
  (`compact`, `medium`, `expanded`), `top` and `bottom`. rfw has no arithmetic, string joins or list indexing, so
  these cover what a screen needs of them.

To give themes more: make a kit widget an element (above), add a widget to `glaze_widget_catalog.dart`, a value to
`theme_widget_data.dart`, an event to `ThemeWidgetActions`, or a slot to
`kThemeSlots` and the widget that draws it. Keep data plain (ids, names,
numbers) and actions behind events, and document it here and in
`site/docs/themes-app-layout.*.md`.
