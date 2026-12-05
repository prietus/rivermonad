# FAQ

## Is rivermonad a compositor?

No. river is the compositor: it draws, handles input devices, Xwayland
and the Wayland protocols. rivermonad is river's window manager: it
decides where windows go, which one has the focus and what the keys do,
through the `river-window-management-v1` protocol. If rivermonad crashes
or restarts, the windows stay.

## Which river version?

0.4 or newer; 0.5 for everything (`updatePointer` warps the pointer with
version 3 of the protocol).

## My configuration does not compile

`rivermonad --recompile` shows ghc's errors. `Super+Q` only restarts if
the file builds, so a typo never leaves you without a window manager. If
ghc cannot find the `Rivermonad` modules, the library is not installed
where ghc looks (`cabal install --lib rivermonad`, or a
[build script](configuration.md#building-against-a-checkout)).

## How do I find a window's app id?

Focus it and run `rivermonad --ipc '"EventStream"' | head -2`: the state
has its `app_id` and `title`.

## Screen sharing and file pickers

They go through xdg-desktop-portal, which picks its backends by
`XDG_CURRENT_DESKTOP`. The session's `init` sets it to `river` and passes
it to D-Bus; `~/.config/xdg-desktop-portal/river-portals.conf` then sends
screen sharing and screenshots to `xdg-desktop-portal-wlr` and the rest
(file pickers, settings) to `xdg-desktop-portal-gtk`. Do not set
`XDG_CURRENT_DESKTOP=GNOME` for the whole session.

What an application can share is up to `xdg-desktop-portal-wlr`: a whole
screen, or one window from version 0.8 (river has the protocols for it).
It asks which with a "chooser"; to pick from a menu of screens and windows,
in `~/.config/xdg-desktop-portal-wlr/config`:

```ini
[screencast]
chooser_type=dmenu
chooser_cmd=fuzzel --dmenu --prompt 'share › ' --width 80 --lines 12
```

Sharing a region of the screen, and remote control of the keyboard and
mouse, are not offered by that portal.

## Can I open GNOME Settings, Online Accounts...?

GNOME Settings refuses to run outside GNOME. For one process only:

```sh
XDG_CURRENT_DESKTOP=GNOME gnome-control-center online-accounts
```

## Urgency hints, "window demands attention"

On [river-fx](https://github.com/prietus/river-fx) 0.5.2.fx6 or newer: it
tells rivermonad when a client rings the system bell for a window
(`xdg-system-bell-v1`) or asks for it to be activated (`xdg-activation-v1`).
rivermonad keeps the window as urgent until it gets the focus and says so in
the state of the [IPC socket](ipc.md) (`"urgent"` on the window and on its
workspace), for a bar to mark it; `Rivermonad.Hooks.UrgencyHook` has
`focusUrgent`, to go to it with a key, and `withUrgencyHook`, to do
something when it happens. foot rings the system bell by default.

Plain river 0.5 ignores both requests and does not pass them to the window
manager. There, desktop notifications still reach you from any workspace;
foot can turn the terminal bell into a notification with `notify=yes` in
`[bell]`.

## HDR

river creates the color-management protocol, so applications can describe
HDR content, but it does not switch outputs into HDR mode: on river 0.5
content is shown in SDR.

## Animations, blur, rounded corners

rivermonad animates positions: windows slide when the layout changes and
workspaces slide in and out ([`animations`](configuration.md#animations)).
Fades, blur and rounded corners need the compositor: river's protocol lets
the window manager place, clip and decorate windows, but not change their
opacity or filter what is behind them, and river has no plugins. They are
available on river-fx, river built on SceneFX
([`effects`](configuration.md#effects-river-fx)); rivermonad uses them when
the compositor offers them.

## Hot corners

The window manager only learns where the pointer is when windows change,
not while it moves, so hot corners live in the bar:
[waymobar's `hotCorners`](https://github.com/prietus/waymobar#hot-corners).

## An Alt-Tab that cycles while Alt is held

river reports the keys that are bound, not when a modifier is released, so
[`MostRecentlyUsed`](modules/actions/MostRecentlyUsed.md) swaps between the
last two windows on each press and offers the rest in a menu.

## Virtual machines

In QEMU/UTM with virtio-gpu (virgl):

- the hardware cursor is drawn upside down and clicks miss:
  `river-session` turns on a software cursor (`WLR_NO_HARDWARE_CURSORS=1`)
  when it detects virtio-gpu;
- Firefox may draw text in the wrong colours or not at all with GPU
  rendering: set `gfx.webrender.software` to `true` in `about:config`;
- no VRR or HDR. Leave a fixed `mode` out of kanshi profiles if the VM
  window changes size: kanshi drops a whole profile when one setting
  fails.

## CPU use

rivermonad itself uses almost nothing (around 0.1% of a core when idle).
An animated wallpaper costs more, mostly in river, which composes every
frame: bgmonad's `busyFps` slows it down while windows cover it.
