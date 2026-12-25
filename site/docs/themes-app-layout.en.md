## What the app layout is

A [chat layout](#info/themes-layouts) rearranges the chat page with HTML
templates. The app layout covers everything around the chat: the tab bar,
section captions, bottom sheets, error cards, the way screens change, and
whole screens. These screens are native Flutter, not HTML, so a theme works
with them on three levels:

- **Switches** pick how Glaze's own parts look: a floating or a solid tab
  bar, captions in capitals or as written, and so on.
- **Elements** redraw single parts, such as a settings row or a button,
  everywhere at once.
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
| `appBar` | `glass`, `flat` | The header of Glaze's screens: a floating glass bar with rounded corners, or a plain bar on the background with a back arrow, a large title and the actions on the right. |
| `groups` | `cards`, `quiet` | Settings groups everywhere: each a card, or quiet rows on the background with a faint line between them, icons in the accent and lighter headings. |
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

## Redraw single elements

`elements` replaces parts of Glaze's interface with widgets of your own,
wherever they appear. Draw a row once and every settings screen and sheet has
it, with no need to redraw the screens. The widgets are written in the
language from "Theme widgets" below.

```json
"layout": { "app": {
  "widgets": "layout/widgets.rfwtxt",
  "elements": { "group": "Group", "row": "Row1" },
  "screens": { "/menu/settings": { "elements": { "row": "glaze" } } }
} }
```

| Element | What it is | `data.element` | Parts | Events |
|---|---|---|---|---|
| `appBar` | Every screen's header | `title`, `back` | `leading`, `title`, `actions` (list) | `back`, `title` |
| `group` | A settings group | `header`, `description`, `caption`, `nested`, `framed` | `icon`, `help`, `trailing`, `items` (list) | — |
| `subheader` | A caption inside a group | `label` | — | — |
| `row` | A row of a settings group | `label`, `subtitle`, `value` | `icon`, `badge`, `trailing` | `tap` |
| `switchRow` | A row with a switch | `label`, `description`, `value`, `enabled` | `include`, `help`, `switch` | `change` |
| `switch` | The switch itself | `value`, `enabled` | — | `change` |
| `listItem` | A row of a preset, API or memory list | `title`, `subtitle`, `selected`, `framed` | `leading`, `content`, `badge`, `trailing` | `tap`, `longPress` |
| `button` | A button | `label`, `tone` (`primary`, `neutral`, `destructive`), `busy`, `expand`, `enabled` | `icon` | `tap` |
| `tabs` | The tab strip inside a screen | `style` (`pill`, `underline`), `current`, `tabs` (`index`, `label`, `active`) | `icons` (list) | `select {index}` |
| `error` | An error card | `label`, `message` | — | `copy` |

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

- `Part` places a piece Glaze handed the element: its icon, a switch, the
  rows of a group. A list without `index` is a column; to place the pieces
  one by one, go through `data.element.<list>` (`index`, `first`, `last`).
  `size` and `color` restyle an icon. `data.element.has.<part>` is true for
  parts that are there.
- `nested` marks a group inside another card, `framed` one inside a desktop
  window or side panel: neither needs a background of its own. `caption` marks
  a small accent heading.
- Besides the events in the table, an element can fire any event from
  "Events" below.
- An element reads `theme`, `strings`, `vars` and `screen`, not the library
  lists.
- `Original` draws Glaze's own look, so you can wrap an element instead of
  redrawing it.
- `appBar` is 56 high and fills its row edge to edge. Give it a background:
  content scrolls under it.
- `screens[route].elements` changes elements on one screen; `"glaze"` puts
  Glaze's own back.

An element Glaze does not know is dropped, and one that names a widget your
source does not have keeps Glaze's look.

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
- `elements` redraws elements there (see above).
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
| `widgets` | The widget source: one string, a list of lines, or in a theme archive the path of a `.rfwtxt` file (or a list of them). At most 512 KB. |
| `screens[route].widget` | Draws that widget in place of the screen at `route`. |
| `pages` | Pages of the theme's own, by name: `{"setup": "SetupPage"}` is opened at `/t/setup`. |
| `slots` | Parts of Glaze the theme draws itself: `navBar` (the phone's tab bar) and `characterPage` (a character's page). |
| `strings` | The theme's own strings by language (`en`, `ru`…), handed to its widgets as `data.strings` in the reader's language, English otherwise. |
| `tabs` | The tab bar's tabs, in order (see below). |
| `state` | The theme's own values and where they start (see "The theme's own state" below). |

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
| `Tr` | `key`, `args`, `count`, `style`, `textAlign`, `maxLines` | A Glaze string in the reader's language. With `count`, its plural form. |
| `GlazeScaffold` | `title`, `titleWidget`, `body`, `showBack`, `onBack`, `actions`, `hideHeader`, `header`, `flush` | A Glaze screen with its header and background. `flush` drops the body's padding. `header: false` draws no header and leaves no room for one: the body starts at the top edge, so a header of your own wraps itself in `SafeArea`. |
| `GlassSurface` | `child`, `radius`, `padding`, `onTap`, `onLongPress` | A glass card in the theme's look. |
| `MenuGroup` | `header`, `description`, `items` | A settings group. |
| `ListItem` | `title`, `subtitle`, `leading`, `trailing`, `selected`, `onTap` | A list row. |
| `CharacterAvatar` | `id`, `size`, `radius` | A character's picture. |
| `PersonaAvatar` | `id`, `size`, `radius` | A persona's picture. |
| `TextField` | `id`, `hint`, `label`, `value`, `lines`, `bare`, `autofocus`, `style`, `onChanged`, `onSubmitted` | A text field. Its text is kept under `id` (see below). `bare` draws it with no box. |
| `SearchField` | `id`, `hint`, `onSubmitted` | A search field, kept under `id` like `TextField`. |
| `GlazeIcon` | `name`, `size`, `color`, `shadow` | An icon by name: `add`, `back`, `search`, `settings`, `chat`, `chats`, `person`, `people`, `book`, `star`, `heart`, `edit`, `delete`, `image`, `palette`, `api`, `cloud`, `info`, `help`, `home`, `grid`, `list`, `tools`, `magic`, `memory`, `send`, `more`, `menu`, `close`, `check`, `chevron_right`, `filter`, `sort`, `folder`, `casino`, `select_all`, `variations`, `history`, `pin`, `tag`, `play` and more. |
| `TabIcon` | `index`, `size`, `color` | The icon of Glaze's tab `index`. |
| `Spinner` | `size`, `color` | A loading spinner. |
| `CharacterQuery` | `folder`, `favOnly`, `sort`, `dir`, `search`, `builder` | The library filtered and sorted as the Characters screen does it (see below). |
| `CharacterCover` | `id`, `width`, `full`, `fallback` | A character's art filling its box, or a panel in their card colour with their initial. `full` loads the art rather than its thumbnail; `fallback: false` draws nothing without art. |
| `FittedText` | `text`, `style`, `maxLines`, `minSize`, `growSize` | Text that shrinks to fit its lines, as card names do. |
| `Marquee` | `text`, `style`, `inset`, `lines`, `reducedMotionLines` | Text that stays still while it fits in `lines` (1 by default) and runs across when it does not. With reduced motion it wraps instead. |
| `Fmt` | `text`, `args`, `style`, `maxLines`, `textAlign` | Text with `{0}`, `{1}`… (from a list) or `{name}` (from a map) filled in. |
| `Pager` | `children`, `ids` and `current` (or `index`), `swipe`, `onChanged` | Pages side by side. A swipe reports the page it settles on as `value`; a new `current` slides there. |
| `Tap` | `child`, `onTap`, `onLongPress`, `radius` or `borderRadius` | A tap with a ripple that keeps the text style around it. A right click counts as a long press. |
| `IconButton` | `icon`, `size`, `color`, `tooltip`, `onPressed` | A round icon button. |
| `Fab` | `label`, `icon`, `onTap` | The floating add button. |
| `ActionButton` | `icon`, `label`, `tone` (`primary`, `neutral`), `expand`, `onTap` | A button in Glaze's style. |
| `SelectionBar` | `count`, `allSelected`, `onCancel`, `onSelectAll`, `onMore` | The bar shown while characters are selected. |
| `MenuItem` | `label`, `icon`, `subtitle`, `value`, `trailing`, `onTap` | A row of a `MenuGroup`. |
| `MenuSwitch` | `label`, `description`, `value`, `onChanged` | A switch row; `onChanged` gets the new `value`. |
| `Find` | `list`, `key`, `value`, `fields`, `builder` | The first item of `list` whose `key` (`id` by default) is `value`. The builder gets `found`, `index` and `item` with the listed `fields`. |
| `IfEqual` | `a`, `b`, `then`, `otherwise` | `then` when `a` equals `b`, else `otherwise`. |
| `IfEmpty` | `value`, `then`, `otherwise` | `then` when `value` is missing, blank text or an empty list, else `otherwise`. |
| `CharacterBio` | `text`, `panel`, `style` | A character's notes as markdown; HTML is converted. `panel` draws JanitorAI's dark panel behind it. |
| `Collapsible` | `child`, `maxHeight`, `color` | Holds its child to `maxHeight` with a fade, and a caret under it opens it. Nothing to open when it fits. |
| `AnimatedSize` | `child`, `duration` | Eases into its child's new size. |
| `FadeMask` | `child`, `colors`, `stops`, `begin`, `end` | Fades its child by the opacity of a gradient's colours. |
| `SelectableText` | `text`, `style` | Text the reader can select and copy. |
| `ScrollWithBar` | `child`, `bar`, `from`, `to` | A scrolling column with a bar drawn over it. The bar's builder gets `progress`: 0 until the scroll reaches `from`, 1 from `to`. |
| `GalleryQuery` | `id`, `builder` | A character's images: the builder gets `loaded`, `count` and `images` (`index`, `label`). |
| `GalleryTile` | `id`, `index` | One image of the gallery. A tap opens the viewer, a long press its actions. |
| `ChatList` | `search`, `padding`, `row`, `notice` | The chats, newest first, built as they scroll in (see below). |
| `ChatCover` | `sessionId`, `group` | The art of a chat's character filling its box, or a panel with their initial. `group` shows the group's original rather than the chat's variation. |
| `TypingDots` | `color`, `size` | Three dots that pulse in turn, for a reply being written. |
| `MessagePreview` | `text`, `style`, `maxLines` | A message with its bold, italic and colour marks applied. |
| `DateText` | `time`, `style` | The time for today, the month and day for this year, else the date. The full date shows as a tooltip. |
| `VariationChip` | `name`, `maxWidth` | A variation's name as a small pill. |
| `Disclosure` | `header`, `child`, `open`, `onLongPress` | A tap on the header shows `child` under it, or hides it. The header's builder gets `open`. |
| `BackGuard` | `active`, `onBack`, `child` | While `active` (true, or text that is not blank, such as `data.inputs.<id>` of a search field), the system back runs `onBack` instead of leaving the screen. |
| `AppScreen` | `name`, `title`, `below` | One of Glaze's screens drawn in yours (see below). |
| `MoreGroup` | `header`, `ids`, `details` | A settings group of Glaze's More entries, in your order (see below). |
| `MoreSearch` | `query`, `padding`, `child` | Search over the More entries and every setting; `child` while `query` is blank. |
| `Catalog` | `query`, `top`, `bottom` | Glaze's character catalog with its source, filter and sort controls, for a Browse tab of your own. `query` is searched 400 ms after it stops changing. |

### Data

| `data.` | What it holds |
|---------|---------------|
| `characters` | The library: `id`, `name`, `creator`, `tags`, `fav`, `groupFav`, `variations`, `hasArt`, `color`, `createdAt`, `updatedAt`. |
| `chats` | Chats, newest first: `sessionId`, `characterId`, `characterName`, `name`, `preview`, `time`, `messages`, `index`. |
| `presets` | Presets: `id`, `name`, `author`, `active`. |
| `personas` | Personas: `id`, `name`, `active` (the global persona). |
| `folders` | The reader's folders: `id`, `name`, `count`. |
| `selection` | Selected characters: `active`, `ids`, `count`. |
| `chatSelection` | Selected chats: `active`, `ids`, `count`. |
| `vars` | The theme's own state (see below). |
| `inputs` | The text of each field, by its `id`. |
| `matches` | For each field: `characters`, `chats`, `presets` and `personas` filtered by its text. |
| `theme` | The theme's colours: `accent`, `onAccent`, `background`, `surface`, `surfaceHigh`, `text`, `textMuted`, `border`, `error`, `surfaceContainer`, `surfaceHighest`, `accentDeep`, `accentSoft` (the accent at 16%, for a highlighted row), `outline`, and `dark`. |
| `route` | Where the widget is: `path`, `location`, `params`, `query`. |
| `screen` | `width`, `height`, `wide` (a tablet or a desktop window), `navHeight` (the tab bar's height, to leave room for it), `fabClearance` (room for the tab bar and a floating button), `size` (`compact` under 600, `medium` under 840, `expanded`), `top` and `bottom` (the system bars, or a sheet's handle, to keep clear of). |
| `strings` | The theme's own strings. |
| `tabs`, `currentTab` | In the `navBar` slot: each tab's `index`, `label` and `active`. |

### Events

A widget acts with `event "name" { ... }`:

| Event | Arguments | What it does |
|-------|-----------|--------------|
| `go` | `to`, `params`, `query` | Opens an app route in place: `/characters`, `/t/setup`. `:name` parts of `to` are filled from `params`. |
| `push` | `to`, `params`, `query` | Opens an app route on top, with a way back. |
| `back` | — | Closes the current page. |
| `openChat` | `characterId`, `session` (optional) | Opens a character's chat. |
| `selectPreset` | `id` | Makes a preset active (and turns Studio off). |
| `selectPersona` | `id` | Makes a persona the global one; without `id`, clears it. |
| `clearInput` | `id` | Empties a field. |
| `selectTab` | `index` | In the `navBar` slot: switches the tab. |
| `set` | `key` and `value`, or `values` | Changes the theme's state. With no value, puts the starting one back. |
| `toggle` | `key`, `values` (optional) | Flips a true/false, or moves to the next of `values`. |
| `do` | `events`: a list of `{event, args}` | Runs several events in order. A `value` the widget adds goes on to each. |
| `menu` | `title`, `items`: a list of `{label, icon, danger, event, args}` | Opens a menu from the bottom; a row runs its event. |
| `sheet` | `widget`, `title` | Opens one of the theme's widgets in a bottom sheet. |
| `toast` | `text` | Shows a short message. |
| `openCharacter` | `id` | Opens a character's card (or its variations). |
| `openRandom` | `ids` | Opens one of `ids` at random. |
| `editCharacter`, `characterVariations`, `updateFromFile` | `id` | Edits a character, lists its variations, updates it from a file. |
| `addCharacter`, `createCharacter`, `importCharacter`, `importUrl` | — | Glaze's add menu, or one of its choices. |
| `createFolder` | — | Asks for a name and makes a folder. |
| `renameFolder`, `deleteFolder` | `id` | Renames or deletes a folder (asking first). |
| `toggleFavorite`, `addToFolder`, `exportCharacters`, `hideCharacters`, `deleteCharacters`, `characterActions` | `ids` | Acts on those characters, asking first where Glaze does. `characterActions` opens Glaze's menu for them. |
| `removeFromFolder` | `ids`, `folder` | Takes them out of a folder. |
| `viewCharacterArt` | `id` | Shows the art full screen. |
| `setGroupFavorite` | `id`, `value` | Marks the character and its variations a favorite, or not. |
| `openGallery`, `addImage` | `id` | Opens all of the character's images, or adds one. |
| `viewImage` | `id`, `index` | Opens one image full screen. |
| `sessionActions` | `characterId`, `sessionId` | Export, rename or delete a chat. |
| `selectChat` | `id` | Adds a chat to the selection or takes it out. The first one starts selecting, the last one stops. |
| `clearChatSelection` | — | Stops selecting chats. |
| `chatActions` | `ids` | Export, rename or delete those chats. |
| `groupActions` | `sessionId` | The chat's character menu: a new chat, or editing them. |
| `refreshChats` | — | Loads the chat list again (after an error). |
| `select`, `selectOnly`, `clearSelection` | `ids` | Adds to the selection (toggling), replaces it, or clears it. |

Routes must be paths inside the app. A widget cannot open web pages, read
files or change settings: it shows what Glaze hands it and asks Glaze to
act. Ids are checked: an event about a character or folder that does not
exist does nothing.

### The theme's own state

A widget cannot keep values between screens by itself. The theme lists its
values and their starting points under `state`, reads them as `data.vars`,
and changes them with `set` and `toggle`:

```json
"state": { "libTab": "", "libSort": "date", "libSearch": false }
```

```
IconButton(icon: "search", onPressed: event "toggle" { key: "libSearch" }),
Pager(
  ids: ["", "__favorites__", ...for f in data.folders: f.id],
  current: data.vars.libTab,
  onChanged: event "set" { key: "libTab" },
  children: [...],
),
```

Values are text (up to 200 characters), numbers or true/false, at most 64 of
them. They last until the app closes and go back to the start when the
reader picks another theme.

### A character library

`CharacterQuery` hands its `builder` the library as Glaze's Characters
screen shows it: one card per variation group, filtered and sorted.

| Argument | Values |
|----------|--------|
| `folder` | A folder `id`, `"__favorites__"`, or empty for all. |
| `favOnly` | Favorites only. |
| `sort` | `name`, `date`, `lastChat`. |
| `dir` | `asc`, `desc`. |
| `search` | Text to look for. |

The builder gets `items` (as `data.characters`, plus `selected`), `ids`,
`count`, `empty` and `allSelected`:

```
CharacterQuery(
  folder: "",
  sort: data.vars.libSort,
  builder: (q) => GridView(
    gridDelegate: { type: "maxCrossAxisExtent", maxCrossAxisExtent: 200.0, childAspectRatio: 0.6667 },
    children: [
      ...for c in q.items:
        Tap(
          onTap: event "openCharacter" { id: c.id },
          onLongPress: event "select" { ids: [c.id] },
          child: CharacterCover(id: c.id),
        ),
    ],
  ),
),
```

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

### A character's page

```json
"slots": { "characterPage": "CharacterPage" }
```

The sheet the library opens for a character draws `CharacterPage` instead
of Glaze's page, in the same sheet. Catalog previews keep Glaze's own.
The widget gets `data.character`: what `data.characters` gives for it, and

| Field | What it holds |
|-------|---------------|
| `bio` | The creator's notes, for `CharacterBio`. |
| `nameLong` | The name runs past 40 characters. |
| `variationLabel` | This variation's name when it has others, else empty. |
| `hidden`, `tagCount` | Hidden from the library; how many tags. |
| `historyReady` | The chats have loaded. Until then "no chats" would be a guess. |
| `chatCount`, `sessions`, `moreSessions` | The latest five chats: `sessionId`, `index`, `title`, `preview`, `time`, `timeAgo`, `messages`, `generating`, `unread`; and whether there are more. |
| `prompts` | Each filled prompt field: `key`, `label` (a Glaze string for `Tr`), `text`. |
| `firstMessages`, `firstMessageCount` | The greetings, numbered as the editor numbers them (`number`, `text`). |
| `hasPrompts` | Any prompt or greeting. |

The page's own events:

| Event | Arguments | What it does |
|-------|-----------|--------------|
| `resumeChat` | — | Opens the latest chat, or starts the first. |
| `newChat` | — | Starts another chat. |
| `openSession` | `index` | Opens that chat. |
| `allChats` | — | Lists every chat to pick from. |
| `importChat` | — | Imports a chat file. |
| `characterMenu` | — | Glaze's menu for the character: export, update, hide, delete… |
| `editCharacter` | — | Opens the editor over the page. |

Widgets keep their own small state for what opens and closes, as rfw
allows: `widget Section { open: false } = ...` and
`onTap: set state.open = switch state.open { true: false, default: true }`.

### A chat list

`ChatList` hands its `row` builder one `entry` at a time: a character's
chats folded together when the reader groups chats by character (a
setting), else a single chat. An entry has `id`, `single`, `count`,
`variations`, `generating`, `unread`, `first` (its newest chat) and
`sessions`. A chat has `sessionId`, `characterId`, `characterName`,
`fullName`, `variant`, `title` (its name, or "Chat N"), `preview`, `time`,
`messages`, `index`, `generating`, `unread` and `selected`. While there is
nothing to list, `notice` is drawn instead with `loading`, `error` and
`searching`.

```
ChatList(
  search: data.inputs.chats,
  row: (r) => switch r.entry.single {
    true: ChatRow(chat: r.entry.first),
    default: Disclosure(
      header: (d) => GroupHeader(group: r.entry, open: d.open),
      child: Column(children: [...for s in r.entry.sessions: ChatRow(chat: s)]),
    ),
  },
  notice: (n) => Empty(searching: n.searching),
)
```

A builder's value can only be read by its fields (`r.entry`, not `r`), and
rfw's own `state` cannot be set from a row a builder made: `Disclosure`
keeps a group open instead.

### Glaze's screens inside yours

`AppScreen` draws one of Glaze's screens as part of yours: `api`,
`presets`, `personas`, `lorebooks`, `regex` or `embeddings`. Until the
reader steps into it (a folder, an editor) it shows your `title` and no back
button, and `below` goes under its header, for tabs of your own:

```
switch data.vars.setupTab {
  "api": AppScreen(name: "api", title: data.strings.setup, below: SetupTabs()),
  default: AppScreen(name: "presets", title: data.strings.setup, below: SetupTabs()),
}
```

### Your own More tab

`MoreGroup` draws a settings group of the places Glaze's More tab reaches,
picked by id and in the order you list them: `personas`, `presets`, `api`, `embeddings`, `lorebooks`, `regex`, `stats`, `image-gen`, `ext-blocks`, `plugins`, `appearance`, `settings`, `features`, `providers`, `backups`, `sync`, `guides`, `glossary`, `onboarding`, `logs`, `about`, `community`. A row opens what Glaze's
own row opens. An entry whose feature is switched off is left out, and a
group left with nothing draws nothing. `details` picks the line under each
label: `summary` (the default) shows the active persona, preset or theme
where a row has one, `hint` says what each row is for, `none` shows nothing.

`MoreSearch` searches those entries and every setting for `query`, best
match first, as a list of its own; while `query` is blank it shows `child`.
Put your groups there and the hits take their place as the reader types:

```
MoreSearch(
  query: data.inputs.more,
  child: ListView(children: [
    MoreGroup(header: "Roleplay", ids: ["personas", "presets", "lorebooks"]),
    MoreGroup(header: "Help", ids: ["glossary", "about"]),
  ]),
)
```

Register the screen for `/menu` and it replaces the More tab.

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
