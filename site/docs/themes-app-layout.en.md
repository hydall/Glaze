## What the app layout is

A [chat layout](#info/themes-layouts) rearranges the chat page with HTML
templates. The app layout covers everything around the chat: the tab bar,
section captions, bottom sheets, error cards and the way screens change.
These screens are native Flutter, not HTML, so a theme cannot ship templates
for them. Instead it picks a built-in layout and can switch single parts of
it on or off.

A theme that says nothing about the app layout keeps the classic Glaze look.

## Stock layouts

| Name | What it looks like |
|------|--------------------|
| `glaze` | The classic look: a floating glass tab bar, captions in capitals, a hairline over sheets, red error cards with an `ERROR` strip, and the platform's own page transition. |
| `glaze-r` | The look of the [Glaze-R](https://github.com/RafiHDW/Glaze-R) fork by RafiHDW: a solid tab bar along the bottom edge with the active tab in an accent capsule, captions as written in the accent colour, the accent along the top of every sheet, calm error cards, and pages that fade into each other. |

The **Glaze R** theme on the **Built-In** tab of the theme list uses `glaze-r`
together with its own palette: pure black, warm amber and solid surfaces
instead of glass.

## Pick a layout in the editor

Open a theme in the editor. **General → Accent Color → App layout** switches
between `glaze` and `glaze-r`. Picking one there resets any single parts a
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
| `base` | `glaze`, `glaze-r` | The stock layout the other keys start from. Default `glaze`. |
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

## Hidden features

Which parts of the app show at all is not part of a theme. That is the
reader's choice under **More → Features**, or on the setup step of
onboarding.
