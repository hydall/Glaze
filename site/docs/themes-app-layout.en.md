## What the app layout is

A [chat layout](#info/themes-layouts) rearranges the chat page with HTML
templates. The app layout covers everything around the chat: the tab bar,
section captions, bottom sheets, error cards, the way screens change, and
whole screens. These screens are native Flutter, not HTML, so a theme works
with them on two levels:

- **Switches** pick how Glaze's own parts look: a floating or a solid tab
  bar, captions in capitals or as written, and so on.
- **Theme widgets** are screens of the theme's own. The theme describes them
  in a small widget language, and Glaze draws them natively, with the
  reader's characters and chats.

Glaze has no built-in layouts besides its own. Whatever a theme looks like
comes from its file, so any author can make an app that looks nothing like
Glaze and share it as one theme file.

A theme that says nothing about the app layout keeps the classic Glaze look.

## The `app` object

In a theme file the app layout lives under `layout.app`:

```json
{
  "name": "Amber night",
  "accentColor": "#FFB347",
  "layout": {
    "app": {
      "navBar": "bar",
      "transitions": "fade"
    }
  }
}
```

| Key | Values (first is the default) | What it changes |
|-----|--------|-----------------|
| `navBar` | `floating`, `bar` | The phone's tab bar: a floating glass pill, or a solid bar along the bottom edge with the active tab in a capsule. The side rail of a phone held sideways follows it. |
| `headers` | `upper`, `sentence` | Section captions in settings groups and sheets: in capitals, or as written in the accent colour. |
| `sheetEdge` | `hairline`, `accent` | The line along the top of a bottom sheet. |
| `errors` | `strip`, `calm` | Error cards and the error dialog: red with an `ERROR` strip, or the theme's error colour with an icon and a plain title. |
| `transitions` | `platform`, `fade` | How a pushed screen appears. `fade` has no effect on iOS, which keeps its swipe-back transition. |

Unknown keys and values are dropped on import, so a theme written for a newer
version still loads: the parts this version does not know keep the classic
look.

Export writes the same object as `appLayout` at the top level of the preset,
next to the other fields. Both spellings import.

In the editor, **General → Accent Color → Tab bar** switches `navBar`. The
other keys are set in the theme file.

## Style single screens

`screens` restyles single screens apart from the rest of the app. Each key is
a screen's route, each value says what changes there:

```json
"layout": {
  "app": {
    "screens": {
      "/characters": {
        "preset": { "accentColor": "#7FB3FF", "elementOpacity": 1 },
        "app": { "headers": "sentence" }
      },
      "/menu/settings": {
        "preset": { "bgColor": "#000000", "elementBlur": 0 }
      }
    }
  }
}
```

- `preset` takes theme values, spelled as at the top level of a theme file.
  Allowed: `themeMode`, `accentColor`, `uiColor`, `bgColor`, `uiTextColor`,
  `uiTextGrayColor`, `borderColor`, `bgBlur`, `elementOpacity`,
  `elementBlur`, `uiFontWeight`, `uiLetterSpacing`, `borderWidth`,
  `borderOpacity`, `cornerScale`, `noiseOpacity`, `noiseIntensity`,
  `bgNoiseOpacity`, `bgNoiseIntensity`, `bgDim`.
- `app` takes the switches from the table above.
- `widget` draws one of the theme's widgets in place of the screen (see
  below).

Fonts, the background picture and chat templates are app-wide, so a screen
cannot change them. A screen with no entry looks like the rest of the app.
Styles do not add up: a screen starts from the theme itself, not from the
screen it was opened from.

### Screen names

A screen's name is its route pattern. A sub-screen opened inside another one
(a sheet, a pushed editor) takes the style of the screen it belongs to.

| Route | Screen |
|-------|--------|
| `/` | Chats list |
| `/chat/:charId` | A chat |
| `/characters` | Character library |
| `/character/:charId` | A character's page |
| `/character/:charId/edit` | Character editor |
| `/tools` | Tools tab |
| `/tools/api` | API connections |
| `/tools/presets` | Presets |
| `/tools/lorebooks` | Lorebooks |
| `/tools/personas` | Personas |
| `/tools/regex` | Regex |
| `/menu` | More tab |
| `/menu/settings` | App settings |
| `/menu/themes` | Themes |
| `/menu/about` | About |
| `/t/:page` | The theme's own pages (see below) |

## Theme widgets

A theme can draw screens of its own. It cannot carry program code, so it
describes its widgets in the text format of
[Remote Flutter Widgets](https://pub.dev/packages/rfw) (rfw), Flutter's
language for widget trees loaded at run time. Glaze draws them as native
widgets, feeds them the reader's data and does what their buttons ask.

```json
"layout": {
  "app": {
    "widgets": [
      "import core.widgets;",
      "import glaze;",
      "",
      "widget Chats = GlazeScaffold(",
      "  title: data.strings.title,",
      "  showBack: false,",
      "  body: ListView(children: [",
      "    ...for chat in data.chats:",
      "      ListItem(",
      "        title: chat.characterName,",
      "        subtitle: chat.preview,",
      "        leading: CharacterAvatar(id: chat.characterId, size: 40.0),",
      "        onTap: event \"openChat\" { characterId: chat.characterId, session: chat.index },",
      "      ),",
      "  ]),",
      ");"
    ],
    "screens": { "/": { "widget": "Chats" } },
    "strings": {
      "en": { "title": "Recent" },
      "ru": { "title": "Недавние" }
    }
  }
}
```

| Key | What it does |
|-----|--------------|
| `widgets` | The widget source: one string, or a list of lines. At most 512 KB. |
| `screens[route].widget` | Draws that widget in place of the screen at `route`. |
| `pages` | Pages of the theme's own, by name: `{"setup": "SetupPage"}` is opened at `/t/setup`. |
| `slots` | Parts of Glaze's chrome the theme draws itself. Today: `navBar`, the phone's tab bar. |
| `strings` | The theme's own strings by language (`en`, `ru`…), handed to its widgets as `data.strings` in the reader's language, English otherwise. |
| `tabs` | The tab bar's tabs, in order (see below). |

A source with a mistake in it is ignored as a whole: Glaze draws its own
screens and notes the error in **More → Logs & crashes**. Numbers that are sizes are
written with a decimal point (`40.0`), as rfw expects.

### What a widget can use

A widget imports these libraries:

- `core.widgets`: layout and text (`Column`, `Row`, `Stack`, `ListView`,
  `GridView`, `Padding`, `Container`, `Text`, `GestureDetector`, `Image`…).
  `Image` shows a picture the theme carries as a `data:` URI; it never loads
  from the internet or the reader's disk.
- `core.material`: Material widgets (`Scaffold`, `AppBar`, `ElevatedButton`,
  `Divider`…).
- `glaze`: Glaze's own pieces.

| `glaze` widget | Arguments | What it is |
|-----------------|-----------|------------|
| `Original` | — | Glaze's own screen (or tab bar) the widget replaces, so a theme can wrap it instead of redrawing it. |
| `Tr` | `key`, `args`, `style`, `textAlign`, `maxLines` | A Glaze string in the reader's language. |
| `GlazeScaffold` | `title`, `body`, `showBack`, `actions`, `hideHeader` | A Glaze screen with its header and background. |
| `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` | A glass card in the theme's look. |
| `MenuGroup` | `header`, `description`, `items` | A settings group. |
| `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap` | A list row. |
| `CharacterAvatar` | `id`, `size`, `radius` | A character's picture. |
| `PersonaAvatar` | `id`, `size`, `radius` | A persona's picture. |
| `TextField` | `id`, `hint`, `label`, `value`, `lines`, `onChanged`, `onSubmitted` | A text field. Its text is kept under `id` (see below). |
| `SearchField` | `id`, `hint`, `onSubmitted` | A search field, kept under `id` like `TextField`. |
| `GlazeIcon` | `name`, `size`, `color` | An icon by name: `add`, `back`, `search`, `settings`, `chat`, `chats`, `person`, `people`, `book`, `star`, `heart`, `edit`, `delete`, `image`, `palette`, `api`, `cloud`, `info`, `help`, `home`, `grid`, `list`, `tools`, `magic`, `memory`, `send`, `more`, `menu`, `close`, `check`, `chevron_right` and more. |
| `TabIcon` | `index`, `size`, `color` | The icon of Glaze's tab `index`. |
| `Spinner` | `size`, `color` | A loading spinner. |

### Data

| `data.` | What it holds |
|---------|---------------|
| `characters` | The library: `id`, `name`, `creator`, `tags`, `fav`, `updatedAt`. |
| `chats` | Chats, newest first: `sessionId`, `characterId`, `characterName`, `name`, `preview`, `time`, `messages`, `index`. |
| `presets` | Presets: `id`, `name`, `author`, `active`. |
| `personas` | Personas: `id`, `name`, `active` (the global persona). |
| `inputs` | The text of each field, by its `id`. |
| `matches` | For each field: `characters`, `chats`, `presets` and `personas` filtered by its text. |
| `theme` | The theme's colours: `accent`, `onAccent`, `background`, `surface`, `surfaceHigh`, `text`, `textMuted`, `border`, `error`, and `dark`. |
| `route` | Where the widget is: `path`, `location`, `params`, `query`. |
| `screen` | `width`, `height`, `wide` (a tablet or a desktop window), `navHeight` (the tab bar's height, to leave room for it). |
| `strings` | The theme's own strings. |
| `tabs`, `currentTab` | In the `navBar` slot: each tab's `index`, `label` and `active`. |

### Events

A widget acts with `event "name" { ... }`:

| Event | Arguments | What it does |
|-------|-----------|--------------|
| `go` | `to` | Opens an app route in place: `/characters`, `/t/setup`. |
| `push` | `to` | Opens an app route on top, with a way back. |
| `back` | — | Closes the current page. |
| `openChat` | `characterId`, `session` (optional) | Opens a character's chat. |
| `selectPreset` | `id` | Makes a preset active (and turns Studio off). |
| `selectPersona` | `id` | Makes a persona the global one; without `id`, clears it. |
| `clearInput` | `id` | Empties a field. |
| `selectTab` | `index` | In the `navBar` slot: switches the tab. |

Routes must be paths inside the app. A widget cannot open web pages, read
files or change settings: it shows what Glaze hands it and asks Glaze to
navigate.

### Fields and search

A field keeps its text under its `id`. Glaze hands it back as
`data.inputs.<id>`, and the lists filtered by it as `data.matches.<id>`:
names, tags, creators and last messages are searched, case aside. An empty
field matches everything.

```
widget Library = Column(children: [
  SearchField(id: "q", hint: "Search"),
  Expanded(child: ListView(children: [
    ...for c in data.matches.q.characters:
      ListItem(
        title: c.name,
        leading: CharacterAvatar(id: c.id, size: 40.0),
        onTap: event "openChat" { characterId: c.id },
      ),
  ])),
]);
```

Presets and personas are picked the same way:

```
...for p in data.personas:
  ListItem(
    title: p.name,
    leading: PersonaAvatar(id: p.id, size: 32.0),
    selected: p.active,
    onTap: event "selectPersona" { id: p.id },
  ),
```

### Your own tabs

`tabs` replaces the tab bar's tabs. Each is a Glaze tab (`chats`,
`characters`, `tools`, `menu`) or one of the theme's `pages`, with an
optional `label` (a theme string or plain text) and `icon` (a `GlazeIcon`
name). A theme lists 2 to 6 tabs, at most 4 of them pages; Glaze tabs it
leaves out are hidden from the bar.

```json
"pages": { "setup": "SetupPage" },
"tabs": [
  { "glaze": "chats" },
  { "page": "setup", "label": "setup", "icon": "tools" },
  { "glaze": "menu", "label": "More" }
]
```

On a desktop the sidebar keeps Glaze's own navigation.

### The tab bar

```json
"slots": { "navBar": "Tabs" }
```

```
widget Tabs = Row(children: [
  ...for tab in data.tabs:
    Expanded(child: GestureDetector(
      onTap: event "selectTab" { index: tab.index },
      child: Column(mainAxisSize: "min", children: [
        TabIcon(index: tab.index),
        Text(text: tab.label),
      ]),
    )),
]);
```

## Colours are separate

The app layout decides shapes and arrangement, not colour. For a solid,
flat look, combine `navBar: "bar"` with these preset fields
(see [The theme file](#info/themes-json)):

| Field | Value | Why |
|-------|-------|-----|
| `elementOpacity` | `1` | Solid cards and bars instead of glass. |
| `elementBlur` | `0` | No blur behind them. |
| `noiseOpacity`, `bgNoiseOpacity` | `0` | No grain. |
| `uiFontMode` | `geist` | Geist, a bundled open font with Cyrillic. |

## Hidden features

Which parts of the app show at all is not part of a theme. That is the
reader's choice under **More → Features**, or on the setup step of
onboarding.
