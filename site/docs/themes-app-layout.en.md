## What the app layout is

A [chat layout](#info/themes-layouts) rearranges the chat page with HTML
templates. The app layout covers everything around the chat: the tab bar,
section captions, bottom sheets, error cards and the way screens change.
These screens are native Flutter, not HTML, so a theme cannot ship templates
for them. Instead it picks one of the layouts installed in the app and can
switch single parts of it on or off.

A theme that says nothing about the app layout keeps the classic Glaze look.

## Installed layouts

Glaze itself knows one layout, `glaze`. Every other layout is a plug-in:
it ships in its own folder of the app and registers itself at start, with
its look, its author and, if it wants, a whole set of screens of its own.
The editor lists whatever this build has installed. A theme that names a
layout your build does not have still loads, with the classic look, and
keeps the name, so it picks that layout up in a build that has it.

Glaze R, below, is the layout that ships with Glaze and the example of
everything a layout can do. Authors who want to add one: see
`tools/skins/README.md` in the repository.

| Name | What it looks like |
|------|--------------------|
| `glaze` | The classic look: a floating glass tab bar, captions in capitals, a hairline over sheets, red error cards with an `ERROR` strip, and the platform's own page transition. |
| `glaze-r` | The look of the [Glaze-R](https://github.com/RafiHDW/Glaze-R) fork by RafiHDW: a solid tab bar along the bottom edge with the active tab in an accent capsule, captions as written in the accent colour, the accent along the top of every sheet, calm error cards, and pages that fade into each other. |

The **Glaze R** theme on the **Built-In** tab of the theme list uses `glaze-r`
together with its own palette: pure black, warm amber, solid surfaces instead
of glass, and the Geist font.

## `glaze-r` brings its own screens

`glaze-r` is more than a set of switches. While a theme with that base is
active, Glaze swaps in the whole screen set of the Glaze-R fork:

- five tabs: **Chats**, **Characters**, **Setup**, **Browse** and **More**;
- the fork's own chat page, with the composer and message menu drawn in
  Flutter;
- its own Appearance page, settings, character library, catalog and
  onboarding tour.

Your characters, chats, presets and settings are the same in both layouts:
only the screens change. Pick any theme without `glaze-r` (in the theme list,
or the **Theme library** on the Glaze R Appearance page) to go back to the
Glaze screens. Switching layouts returns you to the start page.

These screens are ported from the fork as its author publishes them, so they
can lag behind new Glaze features: a feature Glaze adds after the last port
shows up in the Glaze layout first.

## Pick a layout in the editor

Open a theme in the editor. **General → Accent Color → App layout** lists
every installed layout (`glaze` and `glaze-r` out of the box). Picking one there resets any single parts a
theme file overrode.

## The `app` object

In a theme file the app layout lives under `layout.app`:

```json
{
  "name": "Amber night",
  "accentColor": "#FFB347",
  "layout": {
    "app": {
      "base": "glaze-r",
      "transitions": "platform"
    }
  }
}
```

`base` names the stock layout to start from. Every other key overrides one
part of it. This example keeps everything from `glaze-r` except the page
transition.

| Key | Values | What it changes |
|-----|--------|-----------------|
| `base` | `glaze`, `glaze-r` or any other installed layout | The layout the other keys start from. Default `glaze`. |
| `navBar` | `floating`, `bar` | The phone's tab bar: a floating glass pill, or a solid bar along the bottom edge with the active tab in a capsule. The side rail of a phone held sideways follows it. |
| `headers` | `upper`, `sentence` | Section captions in settings groups and sheets: in capitals, or as written in the accent colour. |
| `sheetEdge` | `hairline`, `accent` | The line along the top of a bottom sheet. |
| `errors` | `strip`, `calm` | Error cards and the error dialog: red with an `ERROR` strip, or the theme's error colour with an icon and a plain title. |
| `transitions` | `platform`, `fade` | How a pushed screen appears. `fade` has no effect on iOS, which keeps its swipe-back transition. |

Unknown keys and values are dropped on import, so a theme written for a newer
version still loads: the parts this version does not know keep the base's
value.

Export writes the same object as `appLayout` at the top level of the preset,
next to the other fields. Both spellings import.

## Style single screens

`screens` restyles single screens apart from the rest of the app. Each key is
a screen's route, each value says what changes there:

```json
"layout": {
  "app": {
    "base": "glaze",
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
- `app` takes the switches from the table above, except `base`.

Fonts, the background picture and chat templates are app-wide, so a screen
cannot change them. A screen with no entry looks like the rest of the app.
Styles do not add up: a screen starts from the theme itself, not from the
screen it was opened from.

### Screen names

A screen's name is its route pattern. A sub-screen opened inside another one
(a sheet, a pushed editor) takes the style of the screen it belongs to.

| Glaze layout | Glaze R layout | Screen |
|--------------|----------------|--------|
| `/` | `/` | Chats list |
| `/chat/:charId` | `/chat/:charId` | A chat |
| `/characters` | `/characters` | Character library |
| `/character/:charId` | `/character/:charId` | A character's page |
| `/character/:charId/edit` | `/character/:charId/edit` | Character editor |
| `/tools` | `/setup` | Tools / Setup tab |
| `/tools/api` | — | API connections |
| `/tools/presets` | — | Presets |
| `/tools/lorebooks` | `/settings/lorebooks` | Lorebooks |
| `/tools/personas` | `/settings/personas` | Personas |
| `/tools/regex` | `/settings/regex` | Regex |
| `/menu` | `/settings` | More tab |
| `/menu/settings` | `/settings/app` | App settings |
| `/menu/themes` | `/settings/appearance` | Themes / Appearance |
| `/menu/about` | `/settings/about` | About |
| — | `/browse` | Catalog |

A theme can list routes of both layouts; the ones the active layout does not
have are ignored.

## Colours are separate

The app layout decides shapes and arrangement, not colour. To get the solid
look of Glaze R in another palette, combine `glaze-r` with these preset fields
(see [The theme file](#info/themes-json)):

| Field | Value | Why |
|-------|-------|-----|
| `elementOpacity` | `1` | Solid cards and bars instead of glass. |
| `elementBlur` | `0` | No blur behind them. |
| `noiseOpacity`, `bgNoiseOpacity` | `0` | No grain. |
| `uiFontWeight` | `500` | The medium weight Glaze-R uses. |
| `uiFontMode` | `geist` | Geist, the open font Glaze R uses for the interface. |

## Hidden features

Which parts of the app show at all is not part of a theme. That is the
reader's choice under **More → Features**, or on the setup step of
onboarding.
