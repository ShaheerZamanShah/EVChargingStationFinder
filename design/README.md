# Volt design

![All screens](mockups/volt-screens-overview.png)

The app's frontend was designed in **Claude Design** before it was built in Flutter. Live canvas: <https://claude.ai/artifact/CWnAZPw9iR4SeeKKWqEjoq>

## Contents

| Path | What it is |
|---|---|
| `mockups/png/` | The five screens rendered at 2x (780×1688) |
| `mockups/volt-screens-overview.png` | All five screens side by side, as laid out on the canvas |
| `mockups/html/` | Standalone HTML versions of each screen; they open in any browser and link to each other |
| `claude-design/` | Original canvas source: `canvas.json` (artboard layout and notes) and one `.dc.html` per artboard |
| `brand/volt-logo.svg` | Vector logo |
| `../assets/brand/` | App icon (`icon.png`), adaptive-icon foreground and splash mark used by the build |

Screens: 1 Map home · 2 Enter remaining range · 3 Chargers in range · 4 Charger details · 5 Live navigation.

## Visual system

| Token | Value | Used for |
|---|---|---|
| Ground | `#0A0E13` | App background |
| Surfaces | `#121820` / `#19212B` / `#222C38` | Sheets, cards, inputs |
| Volt green | `#3CF2A0` (text on it `#04130C`) | Available, in range, the route, primary actions |
| Blue | `#5AA9FF` | User location, AC chargers |
| Amber | `#FFB547` | Busy / partly working / pending review |
| Red | `#FF6B6B` | End navigation, errors |
| Text | `#F3F6F9` / `#A3AEBB` / `#7D8898` | Primary / secondary / tertiary |

- **Type:** Space Grotesk for headings and numbers (tabular figures), Inter for body text. Both are bundled in `assets/fonts` under the SIL Open Font License.
- **Shape:** 12–28 px corner radii, pill-shaped chips and pins, and touch targets of 44 px or more.
- **Layout:** floating top bar over the map, draggable bottom sheets, and a single primary action per screen.

The shipped app differs from the mockups in a few places. Saved items and settings sit behind the heart button instead of a tab bar. Filters, GB/T support, community "add a charger" and owner tools were added after the mockups.

### Regenerating the PNGs

On Windows, render each HTML file with headless Edge:

```powershell
msedge --headless=new --hide-scrollbars --force-device-scale-factor=2 --window-size=390,844 --screenshot=out.png file:///path/to/design/mockups/html/01-map-home.html
```
