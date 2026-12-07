# Menu Bar

Star your most important metrics into the menu bar strip.

## Right-clicking the icon

Right-click (or control-click) the menu bar icon for a menu with **Settings**, **Memory** (opens the [Memory Explorer](memory-explorer.md)), and **Quit**. Left-click opens the popover.

## Starring

Star a metric from any row's right-click menu, or from the star beside a metric in Customize.

- The app ships with a default set of stars (Antigravity Session and Weekly, Claude Session and Weekly, Codex Weekly, Cursor Models and Other Models, Copilot Credits, Muse Five-Hour Usage and Weekly Usage, OpenRouter Balance, Z.ai Session and Weekly) so the strip shows numbers right away. Each discovered Claude or Codex account card gets its family's default stars with its own values. A card discovered later receives them once and then keeps your changes. A provider's Reset restores its defaults, and Reset All restores the full set. Only providers that are on render in the strip, and a fresh install starts with just the providers detected on your Mac (see [Dashboard § First launch](dashboard.md#first-launch)).
- At most **2 stars per provider**. If an account or plan change makes a starred metric unavailable, Runway keeps the star for a future switch back, and the dormant star does not use one of the two slots. If a later switch makes more than two saved stars live at once, the strip renders the first two in Customize order without deleting the others.
- When a star is not allowed, the star button stays clickable. Clicking it shakes and shows the reason in a temporary pill at the bottom of Customize (for example, "Up to 2 stars per provider").

## Styles

Settings → Appearance → Icon Style:

- **Weekly** shows the first starred weekly reading that has data for each account (including Cursor's Grok Bot weekly allowance under the Grok mark when starred). Accounts share a provider icon and show a short name when more than one account for that provider is enabled. To choose a short name, rename the card in Customize. Without a rename, Runway uses Me for the default account and abbreviates login labels for other accounts. Hover a reading to see its full account name.
- **Bars** shows a compact glyph with the first four starred metrics that have a limit.

Claude, Codex, Antigravity, and Cursor use their original artwork in All Usage. The Weekly strip also uses the original marks for providers it shows. The marks come from [Claude](https://claude.ai/favicon.svg), [Google's Antigravity press assets](https://antigravity.google/press?app=antigravity), the Codex cloud in the ChatGPT desktop app, and the Cursor macOS app icon.

## Login unavailable

In Weekly style, an account with a starred weekly metric shows a key instead of a value while its login is unavailable. In Bars style, a starred account keeps a faded icon without values. Open All Usage for the login notice and More Details for recovery. A successful refresh restores the readings. Temporary network failures do not count as login failures or clear a known login failure.

## Exhausted quota

Weekly style keeps the weekly reading visible at its limit. If the corresponding five-hour window is exhausted, the strip adds a **5 h** badge. The five-hour reset time appears beside the five-hour reading in All Usage. Separate pools, such as Antigravity's Gemini and Claude & GPT, have separate windows.

In Bars style, a shared weekly limit replaces the account's bars with a faded icon. For independent pools, the icon fades when all rendered starred metrics belong to exhausted pools. Other usable starred pools retain their values.

## Hiding usage while screen sharing

Settings → General → Privacy → **Hide From Screen Share** (off by default). While your screen is shared or recorded (a Zoom, Meet, or Teams share, a screen recording, macOS Screen Sharing), the strip shows the Runway icon and wordmark instead of your numbers. When the capture ends, your starred metrics come back. Captures you start yourself count too.

Detection uses the system's own screen-capture signal, the one that lights the capture indicator in the menu bar. Runway checks it the instant it changes, and again every few seconds while the setting is on.

Normally:

![The menu bar strip showing usage values](assets/menu-bar-privacy-idle.png)

While the screen is shared or recorded:

![The menu bar strip concealed behind the Runway wordmark](assets/menu-bar-privacy-sharing.png)

## The notch

On MacBooks with a notch, a crowded menu bar can push the Runway item under the notch where you cannot see or click it. Runway watches for this and recovers:

1. **Move back into view.** The item's remembered position is rewritten so it lands just right of the notch. This is the normal outcome. The strip can hop visibly.
2. **Surrogate button.** If the move does not stick, a small round Runway button appears just below the menu bar next to the notch. Click it to open the dashboard, drag it anywhere, or right-click for Hide Until Relaunch.
3. Either way, the dashboard opens beside the notch, never centered under it.

Free up menu bar space (quit other menu bar apps, or use a menu bar manager) and everything returns to normal.

On macOS 27 and later this recovery is off. The system folds items that do not fit behind a chevron next to the notch.

## What the strip shows

The strip follows Customize order. Weekly shows only starred weekly readings that have data. A five-hour star remains available to Bars and does not add a second reading to Weekly. A provider without a starred weekly limit, such as a billing-cycle-only provider, shows its usage in All Usage and can still be starred for Bars. If there is nothing to display, the app shows the Runway icon.
