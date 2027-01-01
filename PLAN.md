# ArinController — Paddle bind targets (implemented notes)

## What is implemented here

- `PaddleBind.lua`
  - Detects a bind pending from:
    - native bind mode: `GamepadActionBarEditFramePageUnit:IsVisible()` with the
      focused spell/item cached from `SmartNavigation.currentButton` parent
      fields (`spellBookItemInfo`, `slotIndex`, `spellBank`, bag fields);
    - a bindable cursor payload (drag/drop, any pickup/cursor flow) via
      `GetCursorInfo()`;
    - an API bind from another addon via `ArinControllerAPI`.
  - Out of combat and with Settings closed, temporarily removes the secure
    action attributes from all 16 paddle action buttons and the focus-routing
    routers so a paddle press cannot cast. The four slots of the active visual
    layer are highlighted while a bind is pending, and native bind mode raises
    the panels to the `DIALOG` strata so they draw above
    `GamepadActionBarEditFramePageUnit` (restored when bind mode ends).
  - A paddle press while pending places the pending/cursor action into the
    active layer's paddle slot through the normal native/fallback storage paths.
  - Restores normal secure attributes when the pending source clears, via a
    per-frame watcher used only for bind state, and combat-end refresh. Combat
    defers restoration through `pendingSecureRefresh`.
- `Buttons.lua`
  - Exports `PutCursorIntoButton`, `ConfigureSecureAction`,
    `ConvertCursorToFallbackAction` and `SetFallbackAction`.
  - `PutCursorIntoButton` now returns true/false.
  - Adds a `bindHighlight` texture and routes `PostClick` through
    `ns.HandlePaddleBindPress`.
- `FocusRouting.lua`
  - Router `PostClick` also routes through `ns.HandlePaddleBindPress`.
- `ArinController.lua`
  - Calls `UpdatePaddleBindMode()` after combat (the per-frame watcher in
    `PaddleBind.lua` handles suppression during normal play).
  - Adds `/arincontroller bindprobe`.
- `Diagnostics.lua`
  - Adds a `Paddle bind:` diagnostic line.

## Public API (global `ArinControllerAPI`)

```lua
ArinControllerAPI.SetPendingBindAction(getPickup, onPlaced)
ArinControllerAPI.ClearPendingBindAction()
ArinControllerAPI.IsBindPending()
```

- `getPickup()` returns `pickupFunc, pickupArgs` (a pickup function and a table
  of arguments), or nil when nothing is pending. It is called fresh on demand,
  so addons that swap the pending action (for example PadBag's carry/swap) do
  not need to re-register.
- `onPlaced(panelIndex, paddleIndex)` runs after a successful paddle bind.
  `panelIndex` is 1=BASE, 2=LT, 3=RT, 4=LT+RT.
- `IsBindPending()` is the synchronous gate for other addons:
  - true immediately while a valid API pending bind exists,
  - true immediately while a bindable cursor payload is held,
  - true while ArinController's paddle suppression is still active,
  - true for `BIND_TAIL_SECONDS` (0.2 s) after a paddle bind is applied, so a
    consumer whose input handler runs after ArinController has already consumed
    the cursor still sees the bind as pending for that press.
  - It is not gated by Settings or combat; consumers that act inside Settings
    should keep their own UI guards.
- Suppression is applied immediately from `SetPendingBindAction` (subject to
  combat/Settings guards), so API consumers do not wait a poll tick.

## Consumer requirements (EmoteWheel, PadBag, other addons)

- PadBag already registers its bind state through `SetPendingBindAction` and
  clears it in `ExitBindMode`.
- Any addon that listens for the same physical paddle input (keyboard key,
  polled gamepad button, or native gamepad event) must treat
  `ArinControllerAPI.IsBindPending()` as a blocking gate on its own activation
  path while a paddle shortcut would fire, and latch "blocked until released"
  for that input so holding it through the bind does not open/activate after.
- Paddle bind overwrites the target action slot (via
  `C_ActionBar.PutActionInSlot` in native storage mode or the SavedVariables
  fallback). Slot-owning addons must detect the replacement
  (`ACTIONBAR_SLOT_CHANGED` plus lazy validation before activation/picker
  rendering), compare the slot content against their own action (not their
  cached metadata), and drop only their own shortcut metadata when it no longer
  matches. Never clear or delete a foreign action from the slot.
- ArinController does not suppress the game's native crossbar bind flow or
  native crossbar shortcuts; addons with their own crossbar listeners should
  decide separately whether to gate on `IsBindPending()` too.

## Diagnostics

- `/arincontroller bindprobe` prints the current bind state to chat.
- `/arincontroller bindwatch` arms a 45 s recorder saved to
  `ArinControllerDB.bindWatch` in account SavedVariables (entries + global and
  visible-frame scans); run `/reload` afterwards to persist. The same snapshot
  is appended to `/arincontroller diag` while the watch is active.

## Known limits

- While the Settings window is open, ArinController deliberately does not touch
  secure action-bar state, so bind suppression/highlights wait until Settings
  closes. Do not route Settings-based bind pickers through
  `SetPendingBindAction`.
- Binding is unavailable in combat; combat cancels pending and restores paddle
  attributes after combat ends.
- Fallback storage (SavedVariables mode) supports the same pickup kinds as
  `ConvertCursorToFallbackAction`: spell, item, macro (and cursor actions that
  resolve to one of those).

## Verification checklist

1. Spellbook: highlight spell, press X (bind), press P1 with no trigger ->
   BASE P1. Repeat with LT/RT/LT+RT held for the other layers.
2. Bags item bind and action-bar pickup drag bound to a paddle.
3. PadBag: Y on item -> Bind to Action Bar -> paddle binds and PadBag reports
   success; B/Esc cancels; swap/carry binds the carried action.
4. EmoteWheel shortcut on a paddle: normal press opens wheel; during a pending
   bind the wheel does not open and the shortcut metadata clears after the slot
   is replaced; reload does not re-place the macro over the new action; Clear
   removes only its own macro.
5. `/arincontroller bindprobe` shows cursor/API source, `suppressed`,
   `isBindPending` and tail age.
6. Esc/ClearCursor restores normal paddle casting; combat entry and Settings
   open/close leave paddles working afterwards.
