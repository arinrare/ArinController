# ArinController

Rear-paddle action panels and controller profiles for **WoW: Forever**, built
into the native gamepad crossbar. Designed for the Xbox Elite Series 2, the
PlayStation DualSense Edge, and any controller whose extra buttons can be
mapped to keys on PC.

ArinController is a modified and renamed fork of
[Backhand](https://github.com/snrn-Pontus/Backhand) plus a profile system.
See **Credits & License** at the bottom.

Forever's crossbar gives you the d-pad and face buttons on four layers (no
trigger, LT, RT, LT + RT). ArinController adds a 2 x 2 group for the P1-P4
paddles to each layer: 16 more actions without taking your thumbs off the
sticks. The panels use Blizzard's own crossbar art, expand and highlight
exactly like the native bars, and sit next to the bar that uses the same
trigger combination.

Built for **World of Warcraft: Forever** only (Interface 16001). It relies on
Forever's native crossbar and gamepad API and does nothing on other clients.

## Quick start

1. Map each paddle to a key WoW does not use. Xbox Elite with the Xbox
   Accessories app: paddle to F9, F10, F11, F12. Steam Input or reWASD (Xbox
   Elite, DualSense Edge, others): paddle to F13, F14, F15, F16.
2. In game open **Settings > AddOns > ArinController** (or type `/arincontroller`),
   choose **Assign P1-P4** (mouse click or controller A) and press each paddle in
   turn. **ArinController Profiles & Paddles** (a separate entry in the settings
   list, or the **Open Profiles & Paddles...** button) opens the page for
   switching profiles and assigning paddle keys one at a time.
3. Drag spells, items or macros onto the paddle slots. Hold LT, RT or both to
   fill the other layers.

Panels can be moved in WoW's normal Edit Mode, or with **Unlock panels outside
Edit Mode** in the settings. `/arincontroller reset` puts them back into the
crossbar.

When **Use Compact Action Bar** is enabled for the Gamepad Action Bar in Edit
Mode, ArinController follows it automatically: only the layer selected by the
held LT / RT combination is shown, in the BASE panel's position. Edit Mode and
Unlock still show all four panels so they can be positioned.

## Profiles

Profiles are saved **per character**. Each profile stores:

- the **native crossbar layout** — every d-pad and face-button slot across all
  four trigger layers and all three action-bar pages, **except the reserved
  base X/Y/A/B face buttons** (those are system buttons the game keeps; a
  profile never touches them);
- the **pet utility bar** and the **active stance/form bar** storage ranges;
- every bound action **by its true type**, including icons Forever allows on
  the crossbar beyond plain spells and items (pet utilities, stance icons,
  mounts/critters, flyout wheels) — nothing is dropped because its type is
  uncommon;
- the four **paddle inputs** (`P1`-`P4` keys);
- the 16 **paddle action slots** (4 layers x 4 paddles).

Macros are stored by **name** (plus a resolved index), because the client's
`GetActionInfo` returns a macro's item/spell association instead of its macro
index for item and spell macros. Storing the name makes those macros — like a
`/use ... Bandage` macro — copy and switch correctly, and it survives macro
indices shifting.

Switching profiles restores the whole layout, so a profile is a full controller
setup rather than just the paddles.

### Create
**Create new profile** makes a brand-new profile that is empty everywhere except
the reserved base X/Y/A/B buttons: every crossbar slot and paddle is unbound
until you assign it. Pick the controller type first:

- **Xbox Elite** — four back paddles.
- **Xbox Standard** — no back paddles. A Standard profile drops all paddle
  bindings and **hides the on-screen panels** while it is active, because the
  controller has nothing to assign them to. The paddle rows on the
  **ArinController Profiles & Paddles** page stay visible.

New profiles are named `Xbox Elite N` / `Xbox Standard N`, reusing the lowest
free number (deleting `Xbox Elite 2` lets the next create become `Xbox Elite 2`
again).

### Copy
On **ArinController Profiles & Paddles**, select a profile with **Target**, then use
**Copy active into target**. It overwrites the target's data with the active
profile's, without changing its **name** or its controller type. Copying into a
Standard target keeps the paddles dropped; a Standard target simply has no
paddles to keep. The base X/Y/A/B buttons are never copied.

### Delete
**Delete** next to a profile removes it. The active profile and the last
remaining profile cannot be deleted.

Slash equivalents: `/arincontroller profile list|new <elite|standard>|switch
<id or name>|delete <id or name>|copy <id or name>|slots|actioninfo [n]`.

## Settings

Open with **Settings -> AddOns -> ArinController**, or type `/arincontroller`.
The page uses Forever's native vertical Settings layout, so it is fully
navigable with a controller: adjust sliders, checkboxes, dropdowns and buttons
without the mouse, and close with B.

Panel, profile and paddle-input changes are applied when you close Settings.
The page deliberately does not touch the protected action bars while it is
open (see **Known client issue**), so the panels update on close.

The main page has static rows:

- **Open Profiles & Paddles...** — opens the separate top-level Profiles &
  Paddles page.
- Controller type (for new profiles) and **Create**.
- Unlock panels outside Edit Mode.
- Only show in gamepad mode (panels hide in mouse-and-keyboard mode, stay
  visible while unlocked or in Edit Mode).
- Assign P1-P4 and Setup guide (both assign by pressing).
- HUD scale.
- Inactive panel opacity (1.00 = native, no fading).
- Focus highlight and strength.
- LT / RT modifier icons (off by default; the native crossbar shows the same
  prompts).
- Paddle prompts on the focused panel.
- Diagnostics.

**ArinController Profiles & Paddles** is a separate top-level canvas page with:

- the profile list — click a name to switch, click **Target** to choose the
  copy target, click **Delete** to remove that profile;
- **Copy active into target**;
- four paddle rows showing the current input, each with **Assign** (press the
  paddle) and **Clear**.

### Known client issue

Searching the game's Options window can show an `AddOn ... has been blocked
from an action only available to the Blizzard UI` popup for
`C_Discord.IsUserOAuthed()`. This is a WoW: Forever client bug (the Options
search reads addon-written settings fields and then runs the Social panel's
protected Discord call), not an ArinController error, and it is not a crash.
ArinController avoids the patterns that trigger it:

- profile names and paddle key labels — the only runtime addon text — live on
  a separate **canvas category**, which the Options search skips entirely; the
  vertical Settings page contains only static labels;
- no dynamic-text dropdown rows in the vertical Settings list;
- no proxy settings, custom initializers, function tooltips, addon search tags,
  shown predicates, or `SetParentInitializer` rows;
- no addon-triggered `RepairDisplay` or post-registration row/button writes;
- no protected-panel, action-bar or secure-driver work while the Settings
  window is open; that work is queued and flushed when Settings closes.

## Paddle inputs

On Windows the Xbox Elite Series 2 does not report its paddles to games, and
the DualSense Edge's back buttons arrive as copies of the face buttons. WoW only
sees whatever the Xbox Accessories app, Steam Input or reWASD maps a paddle to,
so ArinController listens for a configurable input per paddle instead of
assuming the native `PADPADDLE1-4` keys.

ArinController never takes over a button the native gamepad UI uses. Accepted
inputs are only ones WoW does not use:

- physical keyboard keys with no WoW binding (F9-F12 on a compact keyboard;
  also F6-F8, Page Up/Down, Scroll Lock, Pause, or Numpad keys), for the Xbox
  Accessories app's keyboard key mapping;
- the Share button (unused by the native UI, if Xbox Accessories offers it for
  your controller);
- keyboard F13-F24, for Steam Input or reWASD sending keys that are not on the
  keyboard;
- the native paddle keys, for controllers that actually report paddles.

**Assign by pressing** opens a prompt and assigns each paddle to whatever the
controller sends when you press it. If that is A, B, X, Y, a stick click, or
any other native button, the prompt refuses it, explains that the controller
profile is mirroring the paddle, and keeps waiting. Keyboard keys that already
have a binding are refused too. **Setup guide** opens an in-game window with
step-by-step instructions for both routes and a live "last input detected"
line.

Two routes:

1. **Xbox Accessories keyboard mapping**: map each paddle to a real key WoW
   leaves unbound (F9-F12 on a compact keyboard; also F6-F8, Page Up/Down,
   Scroll Lock, Pause, or Numpad keys), then use Assign by pressing. Share also
   works for one paddle if the app offers it.
2. **Steam Input or reWASD**: install Steam's Xbox Extended Feature Support
   driver (or use reWASD), map the paddles to F13-F16, leave them unassigned in
   Xbox Accessories, and select Keyboard F13-F16 in the addon. All four paddles
   work and the native layout stays intact. If a paddle press flips the UI to
   mouse-and-keyboard mode, pin the interface style to gamepad in the game's
   controls settings.

**PlayStation DualSense Edge**: Sony has no PC app for the Edge, and without a
profile the back buttons and Fn buttons just repeat face buttons (Steam shows
them as Circle and Cross, so the addon refuses them). Steam Input and reWASD do
see the back buttons as their own inputs: add WoW as a non-Steam game, enable
PlayStation controller support in Steam's controller settings, bind the two
back buttons (and, if you like, the two Fn buttons) to F13-F16, and use route 2
above. A PS5 is not needed for this.

The client's own default config for the Elite Series 2 (vendor 1118, product
767) maps raw buttons 16-19 to PADPADDLE1-4, but the controller never sends
them on Windows. `/arincontroller test` shows raw presses; `/arincontroller
learn` is only useful for controllers whose paddles arrive on other raw
indices.

## Usage

Drag a spell, item, macro, or supported action-bar action onto any paddle slot.
Press P1-P4 to activate the corresponding action in the currently active
controller layer.

### Binding with the native bind flow

The paddle slots are valid bind targets in Forever's own bind mode: open the
spellbook or bags, highlight the spell or item, press **X** to bind, then press
a paddle (hold LT, RT, or both first to choose the layer). Native bind mode is
detected through Forever's `GamepadActionBarEditFramePageUnit` overlay; the
focused spell/item is cached from SmartNavigation before bind mode starts.
Anything that leaves an action on the cursor (drag and drop from the spellbook,
action bars or bags, or another addon using pickup) also binds into the active
layer's paddle slot when you press a paddle. While a bind is pending, the four
slots of the active layer are highlighted, the panels are raised and moved
above the expanded native crossbar and its page navigation, and paddles do not
cast; leaving bind mode restores the saved panel positions and normal
activation. This works in both native gamepad storage and SavedVariables
fallback storage.

Addons with their own bind overlay can call the shared API when they enter bind
mode:

```lua
ArinControllerAPI.SetPendingBindAction(getPickup, onPlaced)
ArinControllerAPI.ClearPendingBindAction()
```

`getPickup()` returns the pickup function and an argument table (for example
`PickupBagItem` plus `bag, slot`); `onPlaced(panelIndex, paddleIndex)` is called
after a paddle binds it. PadBag's **Bind to Action Bar** item-menu action uses
this API, so Y -> Bind -> paddle works there too. PadBag still works without
ArinController installed.

`ArinControllerAPI.IsBindPending()` is a synchronous gate for other addons that
listen for the same paddle input (for example an addon's controller shortcut):
it returns true immediately while a bindable cursor payload or API pending bind
exists, while paddle suppression is active, and for a short 0.2 s tail after a
paddle bind is applied. Suppression itself is applied by a per-frame watcher as
soon as the cursor holds a bindable action or an API pending bind is set, so
consumers can check `IsBindPending()` in their input handlers and skip
activating their own shortcut for that press. Crossbar/keyboard shortcuts that
this addon does not touch should still check their own collision rules.

Paddle actions, native crossbar layout and profiles are saved per character.
Paddle keys, panel positions and the appearance settings are shared by every
character on the account.

## Slash commands

- `/arincontroller` (or `/arincontroller options`) — open native settings.
- `/arincontroller unlock` — move panels outside WoW Edit Mode.
- `/arincontroller lock` — lock panels outside WoW Edit Mode.
- `/arincontroller reset` — reset all four panel positions to the nested
  crossbar layout.
- `/arincontroller reset <base|lt|rt|both>` — reset one panel.
- `/arincontroller clear <base|lt|rt|both> <1-4>` — clear one paddle action.
- `/arincontroller guide` — open the setup guide window.
- `/arincontroller assign [1-4]` — assign one paddle (or all four in order) by
  pressing it.
- `/arincontroller keys [P1 P2 P3 P4 | reset]` — show or set the paddle inputs,
  e.g. `/arincontroller keys F13 F14 F15 F16`.
- `/arincontroller profile list|new <elite|standard>|switch <id or name>|delete
  <id or name>|copy <id or name>` — manage controller profiles.
- `/arincontroller profile slots` — list the crossbar/stance/pet storage ranges
  and the action type in every tracked slot (used to validate the ranges).
- `/arincontroller profile actioninfo [n]` — print the raw GetActionInfo (type /
  id / subType) of the tracked slots; useful for reporting bindings that are
  unusual or not copying.
- `/arincontroller diag` — open gamepad integration diagnostics in a selectable
  copy/paste window.
- `/arincontroller test` — for 30 seconds, print the raw controller button
  index of anything you press and what the client maps it to.
- `/arincontroller bindprobe` — print bind-mode state (cursor payload, pending
  source, active layer, `GamepadActionBarBindingUtil` members) for
  troubleshooting paddle bind targets.
- `/arincontroller bindwatch` — arm a 45-second diagnostic recorder that saves
  snapshots to `ArinControllerDB.bindWatch` (cursor, layers, panel state,
  SmartNavigation, `InputBindingManager`, `GamepadActionBarBindingUtil`), then
  run `/reload` to write them; run the command again to stop early.
- `/arincontroller learn [force|cancel|clear]` — press P1-P4 in order to map
  them to PADPADDLE1-4 in the client's gamepad config.
- `/arincontroller glowtest` — toggle the proc glow on every filled slot.
- `/arincontroller help` — print command help.

## Diagnostics

`/arincontroller diag` reports the addon version and client build, native
storage status and slots, storage scope, LT / RT bindings, modifier-emulation
CVars, LT / RT mapped button indices and values, visual detection method,
secure panel, native compact action-bar state, native style CVars, native art
availability, secure panel-driver mode, and Edit Mode integration state. **View
Diagnostics** in the Settings Diagnostics section (or `/arincontroller diag`)
opens it as selectable plain text you can Ctrl+C into a bug report.

## Credits & License

- **Backhand** — the addon ArinController is forked and renamed from, by
  SillyNameRandomNumber (`https://github.com/snrn-Pontus/Backhand`). MIT.
- **InterfacePanelLib-1.0** — the shared Settings-API wrapper bundled in
  `Libs/` that builds the native settings page. The same library is embedded
  by ArinBurnInPrevention!.
- ArinController modifications copyright (c) 2026 Arinrare, also MIT.

See `LICENSE` for the full license and attribution text. ArinController is an
unofficial fan project and is not affiliated with or endorsed by Blizzard
Entertainment.

## Releasing

Releases are automated with the BigWigs packager via GitHub Actions
(`.github/workflows/release.yml`). Pushing a tag builds the addon, uploads it
to CurseForge, and creates a GitHub Release.

```bash
git add -A
git commit -m "Describe your change"
git tag -a v0.0.2 -m "v0.0.2"
git push origin main --follow-tags
```

- The tag name (e.g. `v0.0.2`) becomes the addon version, via
  `## Version: @project-version@` in the TOC.
- Tags **must start with `v`** to trigger the workflow.
- Use `alpha`/`beta` in the tag (e.g. `v0.0.2-beta1`) for a pre-release build.
- Requires the `CF_API_KEY` repository secret (Settings -> Secrets and variables
  -> Actions).
- If a tag push doesn't start the workflow, re-push that tag:
  `git push origin :refs/tags/<tag> && git push origin <tag>`.