# Window borders and pixel-perfect snapping: research

Written 2026-11-11 from source reading and documentation. **Nothing here was run on Windows**:
the VM was in use by the measuring agent. Every number about real windows (border thickness,
timing, what a given app does) is therefore a lead to measure, and is marked as such.

Evidence labels used throughout:

- **[source]** read in the named file at the named commit.
- **[docs]** stated in vendor documentation at the linked URL.
- **[reported]** a third party says so (issue, forum, gist); not checked.
- **[inferred]** my reasoning from the above; not checked.
- **[not measured]** needs a measurement on the VM before the design relies on it.

## 1. The short answer

1. `WinMove` and `WinGetPos` work on the **window rectangle** (`GetWindowRect` / `MoveWindow`).
   On Windows 10 and 11 that rectangle includes invisible resize borders. The visible frame is
   `DwmGetWindowAttribute(hwnd, DWMWA_EXTENDED_FRAME_BOUNDS = 9)`. The difference between the two
   is per window and per side, so it has to be **measured on the window being snapped, at snap
   time, in its restored state**. Every serious tool does exactly this; the popular AutoHotkey
   scripts do not, which is why they are a few pixels off.
2. AutoHotkey **v2.0 is only system-DPI aware**. The two rectangles can then be in different
   coordinate spaces. One `DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")` around the
   snap puts everything in physical pixels. The AutoHotkey documentation recommends this.
3. Setting a position is not enough. Windows can refuse or change the size, so the library must
   **move, re-measure, correct**, and have a stated policy for a window that will not take the
   size.
4. **No fork of AutoHotkey is needed.** Every call involved is an exported Win32 function
   reachable through `DllCall`. Section 8 lists what a fork would touch and why it buys nothing.
5. One risk that source reading cannot settle: FancyZones aligns windows by extended frame
   bounds and still has a six-year-old open issue about a visible 1-pixel line between windows
   (section 7.3). Whether "extended frame bounds flush" equals "no visible gap" on the VM is the
   first thing to confirm by screenshot.

## 2. What AutoHotkey v2 really does

Source: `github.com/AutoHotkey/AutoHotkey`, tag `v2.0.30` (commit `43e233e`), which is the
version installed on the VM. The default branch is `alpha` (v2.1, commit `c727bdf`,
2026-11-08) and differs where noted.

| Function | Win32 calls | File |
|---|---|---|
| `WinMove` | `GetWindowRect` to fill in omitted parameters, then `MoveWindow(hwnd, x, y, w, h, TRUE)`, then `DoWinDelay` | `source/lib/win.cpp:296-311` |
| `WinGetPos` | `GetWindowRect`; width and height are `right-left`, `bottom-top` | `source/lib/win.cpp:2144-2173` |
| `WinGetClientPos` | `GetClientRect` plus `MapWindowPoints(hwnd, NULL, …)` | `source/lib/win.cpp:2155-2161, 2175` |
| `WinGetMinMax` | `IsZoomed` → 1, `IsIconic` → -1, else 0 | `source/lib/win.cpp:1760-1769` |
| `WinRestore` | `ShowWindow(SW_RESTORE)`, skipped if the window is hung | `source/lib/win.cpp:123, 184` |
| `MonitorGetWorkArea` | `GetMonitorInfo(...).rcWork` | `source/lib/env.cpp:103, 172, 188` |

Facts that matter for snapping, all **[source]**:

- **No DWM call anywhere in the move or get path.** AutoHotkey never asks for the extended frame
  bounds. The only DWM use near windows is the cloak test below.
- **No arranged-state awareness.** `WinGetMinMax` cannot tell a Windows-snapped window from a
  normal one.
- **`WinMove` sleeps.** `DoWinDelay` (`source/application.h:55`) sleeps `A_WinDelay`, 100 ms by
  default **[docs]**, after every call. A three-step correct loop built on `WinMove` costs
  300 ms. Use `DllCall("SetWindowPos", …)` directly, or `SetWinDelay(-1)`.
- **`WinMove` throws `OSError` when `MoveWindow` fails**, and "success may be reported even if
  the window has not moved" **[docs]** (`WinMove.htm`). So a successful return proves nothing.
- **Cloaked windows are already hidden from window searches.** With `DetectHiddenWindows` off,
  a window must be visible and not cloaked (`source/window.cpp:1219-1231`,
  `source/window.h:35`). A pure HWND bypasses that check **[docs]**.
- **CoordMode "Window" uses `GetWindowRect` too** (`source/util.cpp:1808-1828`). Relevant only to
  the fork discussion.

### DPI awareness of the stock executable

`source/resources/AutoHotkey.exe.manifest` in v2.0.30 declares, at line 52:

```xml
<dpiAware>true</dpiAware>
```

and nothing else about DPI. That is **system DPI awareness**. The `alpha` branch manifest adds
`<dpiAwareness>PerMonitorV2</dpiAwareness>` (line 53) and `disableWindowFiltering` (line 57), so
upstream has already made this change for v2.1. v2.0 has no `WM_DPICHANGED` handling at all
(the string does not occur in the v2.0.30 source).

The AutoHotkey documentation says the same thing in words **[docs]**
(`https://www.autohotkey.com/docs/v2/misc/DPIScaling.htm`, read from the docs repository
`AutoHotkey/AutoHotkeyDocs`, branch `v2`, `docs/misc/DPIScaling.htm`):

> AutoHotkey v2.0 is not designed to perform per-monitor scaling, and therefore has not been
> marked as per-monitor DPI-aware. […] system functions such as MoveWindow and GetWindowRect
> automatically scale the coordinates that they accept or return. When AutoHotkey uses these
> functions to work with external windows, this often produces unexpected results if the
> coordinates are not on the primary screen.

and gives the workaround:

> To enable per-monitor DPI awareness, call the following function prior to using functions
> that are normally affected by DPI scaling:
> `DllCall("SetThreadDpiAwarenessContext", "ptr", -3, "ptr")`
> On Windows 10 version 1703 and later, -3 can be replaced with -4 to enable the "Per Monitor
> v2" mode.

Two caveats from the same page:

- **The context is per thread and can change under you.** Hotkeys, hotstrings and timers start
  from AutoHotkey's message loop and keep whatever context was set. Script threads started from
  a window procedure (sent messages, GUI events during a modal loop) get the context of that
  window. So set the context **inside the snap function and restore the old value on the way
  out**; do not rely on a one-time call at startup.
- **GUIs created under -4 do not scale themselves.** If the library ever shows a GUI (an overlay,
  a picker), create it under -2 as the page shows, or handle `WM_DPICHANGED`.

## 3. Why snaps end up a few pixels off

In rough order of how often each one bites.

### 3.1 Invisible resize borders

`GetWindowRect` documentation **[docs]**
(`https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getwindowrect`):

> In Windows Vista and later, the Window Rect now may include invisible resize borders. To get
> the visible window bounds, not including the invisible resize borders, use
> DwmGetWindowAttribute, specifying DWMWA_EXTENDED_FRAME_BOUNDS. Note that unlike the Window
> Rect, the DWM Extended Frame Bounds are not adjusted for DPI.

For a standard resizable window the commonly reported difference at 100 % scale is 7 px on the
left, right and bottom and 0 on top (the top resize border sits inside the title bar)
**[reported]**, growing with DPI. Exact values per DPI and per app type are **[not measured]**
here; the VM agent's numbers replace this sentence.

What is established from source is that the difference is **not a constant**:

- FancyZones gives windows without `WS_SIZEBOX` separate treatment
  (`WindowUtils.cpp:387-392`) **[source]**.
- GlazeWM notes that a maximized window "temporarily" has zero shadow borders and keeps the
  previously cached value (`handle_window_moved_or_resized.rs:93-101`) **[source]**.
- komorebi had a global `invisible_borders` setting and **deprecated it in v0.1.22 in favour of
  measuring each window** (`komorebi/src/static_config.rs:490-493`) **[source]**. It also still
  carries a `border_overflow_applications` rule list for apps that do not fit the pattern.
- GlazeWM has an `adjust-borders` command for a manual per-window correction on top of the
  measured one (`packages/wm/src/wm.rs:234-246`) **[source]**.

### 3.2 Constant or symmetric compensation (the AutoHotkey script tradition)

The widely copied AutoHotkey scripts get this wrong in two distinct ways:

- **"Advanced Window Snap"** (Andrew Moore) and its forks compensate with system metrics:
  `SysGet, BorderX, 32` / `SysGet, BorderY, 33`, then `posX - BorderX`,
  `width + BorderX*2`, `height + BorderY` **[source]**
  (`https://gist.github.com/dusty-phillips/028bf4c63b538d3924aeb7f9a03ad5eb`, lines 75-84; the
  same block in `https://gist.github.com/Cerothen/b52724498da640873fa27052770ac10d`). One global
  number for every window, in the script's own DPI space. v1 syntax.
- **`WinGetPosEx`** (jballi, v1), the function most forum answers point to, does call
  `DwmGetWindowAttribute`, but then derives **one** X offset and **one** Y offset by halving the
  size difference: `Offset_X := (Width - GWR_Width)//2`, `Offset_Y := (Height - GWR_Height)//2`
  **[source]** (copy in `https://gist.github.com/th0th/5428836c4e8c75f674a43d4b3822576f`,
  lines 233-234). That assumes left = right and top = bottom. With 0 on top and 7 on the bottom
  it is wrong by construction, and the caller in that gist patches it with
  `height + (offsetY - 2) * -2` (line 42).

Forum threads confirm the problem is old and unresolved in the built-ins **[reported]**; the
forum blocks automated fetches (HTTP 403), so these were seen only as search results:
`https://www.autohotkey.com/boards/viewtopic.php?p=87343` ("WinMove is broken on Windows 10"),
`https://www.autohotkey.com/boards/viewtopic.php?p=87650`.

I found no AutoHotkey **v2** snapping script that measures all four sides, re-measures after the
move, and handles DPI. GitHub code search for AutoHotkey files combining
`DWMWA_EXTENDED_FRAME_BOUNDS` with `WinMove` returned nothing. Treat the existing AutoHotkey
material as a list of mistakes to avoid, not as a base.

### 3.3 Two rectangles in two coordinate spaces

`GetWindowRect` "is virtualized for DPI"; the extended frame bounds "are not adjusted for DPI"
**[docs]** (same page as 3.1). Under v2.0's system-DPI awareness the two agree only while the
window is on a monitor whose scale equals the system DPI (the primary monitor's scale at
sign-in). On a second monitor with a different scale, or after the scale is changed without
signing out, subtracting one from the other gives garbage. `MoveWindow` is scaled the same way,
so the request itself lands off **[docs]** (`DPIScaling.htm`, `WinMove.htm`: "the final position
and size of the window may differ from the requested values due to OS DPI scaling").

Under a per-monitor-aware thread context "the application sees all displays in physical pixels"
**[docs]**
(`https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows`).
Then `GetWindowRect`, `SetWindowPos`, `GetMonitorInfo` and the extended frame bounds share one
space.

### 3.4 Cell edges rounded independently

Computing each cell as `x = L + i*W/n`, `w = W/n` and rounding both gives neighbours whose edges
differ by a pixel whenever `W` is not a multiple of `n`. FancyZones computes cumulative
boundaries once and uses the same number as one cell's end and the next cell's start
(`LayoutConfigurator.cpp:107-140`; and lines 352-360 build the percentages as
`C_MULTIPLIER*(i+1)/n - C_MULTIPLIER*i/n` "to make the sum of all percents exactly
C_MULTIPLIER") **[source]**. The lead in the brief is confirmed.

### 3.5 The window does not take the size

Minimum track sizes, step sizes, and apps that resize themselves a moment later. See section 5.

### 3.6 Measuring in the wrong state

Margins measured while the window is maximized, minimized, or not yet rendered are not the
margins it will have once restored. jballi's own notes say "the true size, position, and offset
of a window cannot be determined until the window has been rendered" **[reported]**, and a
second report says the extended frame bounds equal `GetWindowRect` before the first draw
**[reported]**.

### 3.7 Crossing to a monitor with a different DPI

The first move puts the window on the new monitor; the app receives `WM_DPICHANGED` and resizes
itself, and its invisible borders change thickness. Both FancyZones and GlazeWM set the position
**twice** for this reason: FancyZones unconditionally ("Do it again, allowing Windows to resize
the window and set correct scaling. This fixes Issue #365", `WindowUtils.cpp:267-269`), GlazeWM
when a DPI adjustment is pending (`platform_sync.rs:449-456`) **[source]**.

## 4. How the serious tools do it

Commits read: PowerToys `37bdbbc` (2026-11-11), komorebi `72aa4c9` (2026-10-30), GlazeWM
`5709ad0` (2026-04-08). Paths are relative to each repository.

| | FancyZones | komorebi | GlazeWM |
|---|---|---|---|
| Process DPI awareness | `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)` (`FancyZones/FancyZonesApp.cpp:19` → `src/common/Display/dpi_aware.cpp:130-132`) | `SetProcessDpiAwarenessContext(PER_MONITOR_AWARE_V2)` (`komorebi/src/windows_api.rs:1170`) | PerMonitorV2 in manifest (`packages/wm/build.rs:48`) |
| Border measurement | frame bounds minus window rect, **left, right, bottom only** (`FancyZonesLib/WindowUtils.cpp:364-385`) | all four sides, at every move (`windows_api.rs:789-821`, `shadow_rect`) | all four sides, cached per window, refreshed on move/resize unless maximized (`wm-platform/.../windows/native_window.rs:353-363`) |
| Move call | `SetWindowPlacement` with `rcNormalPosition`, `showCmd = SW_RESTORE`, `WPF_ASYNCWINDOWPLACEMENT`, **called twice** (`WindowUtils.cpp:213-274`) | `SetWindowPos` with `SWP_NOACTIVATE | SWP_NOSENDCHANGING | SWP_NOCOPYBITS | SWP_FRAMECHANGED`, optionally `SWP_ASYNCWINDOWPOS` (`windows_api.rs:501-553`) | `SetWindowPos` with `SWP_NOACTIVATE | SWP_NOCOPYBITS | SWP_NOSENDCHANGING | SWP_ASYNCWINDOWPOS | SWP_FRAMECHANGED`; twice when DPI is pending (`wm/src/commands/general/platform_sync.rs:424-456`) |
| Un-maximize | folded into the placement call; clears `WPF_RESTORETOMAXIMIZED` | n/a here | `SetWindowPlacement(SW_RESTORE, rect)` first, "doesn't cause a flicker" (`native_window.rs:435-463`) |
| Re-measure and correct | **no** | skips the move when the frame already equals the layout (`window.rs:394-406`); min-width handled only in the scrolling layout (`docs/usage/scrolling-layout.md:189`) | **no** loop; relies on move/resize events |
| Non-resizable windows | keeps the window's own size, moves only (`WindowUtils.cpp:387-392`) | — | — |
| Rounded corners | optional `DWMWCP_DONOTROUND` on the snapped window, old value saved in a window property, restored when the user drags it (`WindowUtils.cpp:403-459`) | sets `DWMWCP_ROUND` (`windows_api.rs:1295-1307`) | `set_corner_style` with all four values (`native_window.rs:641-663`) |
| Elevated windows | detects and warns (`WindowMouseSnap.cpp:37-45`, `WindowDrag.cpp:41-44`) | — | — |

Three points worth lifting:

- **`SWP_NOSENDCHANGING`.** Both tiling managers pass it on every move. The flag "prevents the
  window from receiving the WM_WINDOWPOSCHANGING message" **[docs]**
  (`https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowpos`), and
  that message is where the default window procedure "sends the WM_GETMINMAXINFO message to the
  window […] to validate the new size and position" **[docs]**
  (`https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-windowposchanging`). So the flag
  bypasses the usual minimum-size enforcement and any app code that edits the requested
  rectangle. It is a lever for stubborn windows, with the obvious cost that an app can be made
  smaller than it was written to handle. komorebi's own docs still say "many apps will not make
  a window narrower than some width, whatever they are asked" **[source]**, so it is not a
  guarantee. How well it works on the VM's apps is **[not measured]**.
- **`SetWindowPlacement` uses workspace coordinates**, not screen coordinates, for a top-level
  window without `WS_EX_TOOLWINDOW` **[docs]**
  (`https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-windowplacement`).
  FancyZones converts by subtracting `rcWork.left - rcMonitor.left` and
  `rcWork.top - rcMonitor.top` (`WindowUtils.cpp:65-106`). Forget this and a window drifts by
  the taskbar's thickness when the taskbar is on the top or left.
- **FancyZones is not the gold standard on pixels.** It ignores the top margin, never
  re-measures, and has had issue `https://github.com/microsoft/PowerToys/issues/2151`
  ("1-pixel gap between adjacent windows") open since April 2020 with comments through December
  2025. A maintainer's comment there (crutkas, 2021-12-21): "2 WinWords cause no gap but
  calculator next to anything will […] Terminal and our settings apps are Islands and we get the
  pixel gap. But so does Github Desktop and Microsoft Teams." See 7.3.

## 5. Windows that will not take the size

| Case | What the source or docs say | Status |
|---|---|---|
| Minimum track size | Enforced through `WM_GETMINMAXINFO` during `WM_WINDOWPOSCHANGING` **[docs]**. The result is a window **larger** than the cell. | which VM apps, and their minimums: **[not measured]** |
| Windows Terminal | Cell-grid snapping lives in the `WM_SIZING` handler, which runs only while the user drags an edge (`src/cascadia/WindowsTerminal/IslandWindow.cpp:234-300`, `microsoft/terminal` `main`, fetched 2026-11-11) **[source]**. A programmatic `SetWindowPos` does not pass through it, so Terminal should accept any size and pad the remainder **[inferred]**. Its `WM_GETMINMAXINFO` handler sets a minimum only (`IslandWindow.cpp:425-470`). The `snapToGridOnResize` setting is documented as applying "on resize" **[docs]** (`https://learn.microsoft.com/windows/terminal/customize-settings/interaction`). | **[not measured]** |
| Classic console (conhost) | `WM_WINDOWPOSCHANGING` clamps to a **maximum** window computed for the monitor, and only when the request exceeds it (`src/interactivity/win32/windowproc.cpp:384-490`) **[source]**. Halves and smaller should pass; a full-height or full-width request may be clamped **[inferred]**. Whether the client area then snaps to whole cells is not visible in that handler. On Windows 11 `cmd.exe` normally opens inside Windows Terminal, so conhost is the rarer case **[inferred]**. | **[not measured]** |
| Other terminals (mintty, PuTTY, WezTerm) | Not read. | **[not measured]** |
| Non-resizable windows (no `WS_THICKFRAME`) | FancyZones moves them and keeps their size. | policy decision, section 9 step 9 |
| DPI-virtualized target (a DPI-unaware or system-aware app on a monitor at another scale) | Windows bitmap-stretches the window **[docs]**. Its real size is an integer in its own space times the scale factor, so some physical sizes are unreachable **[inferred]**. FancyZones special-cases such windows (`WindowUtils.cpp:96-105`). | **[not measured]** |
| Apps that re-layout after the move | Known for cross-DPI moves (3.7). Others are anecdotal. | **[not measured]** |

There is no supported way to ask another process for its minimum size in advance. Try, measure,
and apply the policy.

## 6. Awkward cases

### 6.1 Maximized

`SetWindowPos` on a maximized window moves it but leaves it maximized in the window manager's
books: wrong caption button, no resize borders, different margins **[inferred]**. All three
tools un-maximize first (table in section 4). `IsZoomed`, or `WinGetMinMax() = 1`, detects it.
Measure margins **after** restoring.

### 6.2 Minimized

`GetWindowRect` reports about -32000, -32000 **[docs]** (`WinGetPos.htm`) and `WinMove` "cannot
move minimized windows" **[docs]** (`WinMove.htm`). FancyZones deliberately does not restore a
minimized window; it only rewrites the placement so the window restores into the zone
(`WindowUtils.cpp:234-243`). For a hotkey acting on the active window this case hardly arises.
Recommended: refuse, or restore then snap; do not try to measure a minimized window.

### 6.3 Arranged (snapped by Windows itself)

`IsWindowArranged(hwnd)` in `user32.dll`, Windows 10 1903 and later **[docs]**
(`https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-iswindowarranged`):

> A snapped window is considered to be arranged. You should treat arranged as a window state
> similar to maximized. Arranged, maximized, and minimized are mutually exclusive states. […]
> the showCmd member on the returned WINDOWPLACEMENT can have a value of SW_SHOWNORMAL even if
> the window is arranged.

So `GetWindowPlacement` and `WinGetMinMax` both report an arranged window as normal. The
function has no header; call it by name with `DllCall` and guard with `try` for older builds.
None of the three tools special-cases arranged windows. What `SetWindowPos` does to the arranged
state, whether the margins differ, and whether the squared corners persist are all
**[not measured]**.

### 6.4 Desktop and taskbar

FancyZones' list (`src/common/utils/window.h:95-116`): the handles `GetDesktopWindow()` and
`GetShellWindow()`, and the classes `Progman`, `WorkerW`, `Shell_TrayWnd`,
`Shell_SecondaryTrayWnd`, `SysListView32` **[source]**. It also excludes
`Windows.UI.Core.CoreWindow`, anything under a `SystemApps` folder, and `SearchUI.exe`
(`WindowUtils.cpp:17-21, 167-189`).

Its style rules (`FancyZonesWindowProcessing.cpp:9-69`) are a good eligibility filter:

- must have `WS_VISIBLE`;
- must not have `WS_EX_TOOLWINDOW`;
- must be its own root (`GetAncestor(hwnd, GA_ROOT) = hwnd`);
- a `WS_POPUP` window qualifies only with `WS_THICKFRAME` **and** (`WS_CAPTION` or a minimize or
  maximize box), which keeps Calculator and Telegram in and menus, flyouts and the Start menu
  out;
- a window with a visible owner is skipped by default.

GlazeWM additionally skips `WS_CHILD` and `WS_EX_NOACTIVATE` windows
(`packages/wm/src/commands/window/manage_window.rs:116-132`).

### 6.5 Cloaked windows

`DWMWA_CLOAKED = 14` returns non-zero with a reason: 1 app, 2 shell, 4 inherited **[docs]**
(`https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute`).
Windows on another virtual desktop and suspended Store apps are cloaked. AutoHotkey v2.0 already
filters them out of title searches (section 2), but a raw HWND from `WinExist("A")` or a saved
handle is not filtered. Check explicitly.

### 6.6 UWP / ApplicationFrameHost

A Store app's top-level window has class `ApplicationFrameWindow` and belongs to
`ApplicationFrameHost.exe`; the app's own `Windows.UI.Core.CoreWindow` is a child or a separate
cloaked window **[inferred from the FancyZones exclusions and general knowledge]**. Snap the
frame window, which is what `WinExist("A")` returns. Consequences: `WinGetProcessName` says
`ApplicationFrameHost.exe` for every such app, so per-app rules need the child window; and
suspended apps leave cloaked frame windows behind (6.5). Margins and minimum sizes for these
windows are **[not measured]**. A commenter on PowerToys #2151 reports the 1-pixel gap "mostly
[with] UWP apps and apparently only when using scaling other than the recommended one"
**[reported]**.

### 6.7 Elevated windows

A script at medium integrity cannot move a window of an elevated process; User Interface
Privilege Isolation blocks it and `SetWindowPos` fails with error 5, access denied
**[reported]** (`https://www.autoitscript.com/forum/topic/183516-_winapi_setwinowpos-access-denied`;
FancyZones has an explicit "can't drag elevated" notice, `WindowMouseSnap.cpp:37-45`). Reading
(`GetWindowRect`, `DwmGetWindowAttribute`) is expected to still work **[inferred]**. Exactly
which calls fail and with what error on the VM is **[not measured]**.

Fix without a fork **[docs]** (`https://www.autohotkey.com/docs/v2/Program.htm`, section "Run
with UI Access"): the standard installer creates `AutoHotkey64_UIA.exe` and friends, with
`uiAccess="true"` in the manifest and a self-signed certificate. A script run with one of those
"is able to interact with windows of programs that run as admin, without the script itself
running as admin". Limits from the same page: only effective under Program Files; cannot be
started with `CreateProcess` (use `Run '*UIAccess "Script.ahk"'`); the file cannot be modified
afterwards. The alternative is to run the script as administrator.

Library behaviour: detect the failure (`A_LastError = 5` after the `DllCall`), do not retry, and
return a clear "window is elevated; run with UI Access" result.

### 6.8 Mixed-DPI monitors

Covered in 3.3 and 3.7. Design consequences: per-monitor-v2 context for the whole operation;
work area taken from `GetMonitorInfoW` inside that context; margins re-measured after the window
has landed on the target monitor; a second positioning pass when the monitor changed.

## 7. Corners, shadows, and the 1-pixel border

### 7.1 Rounded corners (Windows 11)

- Windows does not round "when maximized, snapped, running in a Virtual Machine (VM), running in
  an Azure Virtual Desktop (AVD) session" **[docs]**
  (`https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/ui/apply-rounded-corners`).
  This confirms that Windows squares its own snapped windows. **It also means the VM may show
  square corners on every window, so corner behaviour may not be testable there at all.** Check
  that first; if corners are square on a floating Notepad, corner results from the VM say
  nothing about a real machine.
- `DWMWA_WINDOW_CORNER_PREFERENCE = 33`, values `DWMWCP_DEFAULT 0`, `DONOTROUND 1`, `ROUND 2`,
  `ROUNDSMALL 3`, supported from Windows 11 build 22000 **[docs]**. The documentation describes
  it as something an app does to its own window and says nothing about other processes.
- **In practice it works on another process's window**: FancyZones ships it as the setting
  `fancyzones_disableRoundCornersOnSnap` (`Settings.cpp:38`, `LayoutAssignedWindows.cpp:18-20`,
  `WindowUtils.cpp:403-435`), and GlazeWM and komorebi call the same API on managed windows
  **[source]**. Not confirmed on the VM **[not measured]**, and not for elevated targets.
- The attribute is documented as set-only. FancyZones reads it anyway to save the old value and
  falls back to `DWMWCP_DEFAULT`. Restoring to `DWMWCP_DEFAULT` is the safe choice.
- The change is sticky for the life of the window. FancyZones restores the old value when the
  user starts dragging the window (`WindowMouseSnap.cpp:134`, `WindowDrag.cpp:133`). A script
  can do the same with `SetWinEventHook(EVENT_SYSTEM_MOVESIZESTART)` through `DllCall` and
  `CallbackCreate`, or accept that a once-snapped window stays square until closed.
- On Windows 10 the call fails; ignore the failure.

### 7.2 Drop shadow

The shadow lies outside the extended frame bounds and is drawn over neighbouring windows. It is
not part of either rectangle and is not an overlap. Leave it alone.

### 7.3 The 1-pixel border: the main open risk

`DWMWA_VISIBLE_FRAME_BORDER_THICKNESS = 37` "retrieves the width of the outer border that the
DWM would draw around this window. The value can vary depending on the DPI" (Windows 11 22000+)
**[docs]**. `DWMWA_BORDER_COLOR = 34` sets its colour; `DWMWA_COLOR_NONE` (`0xFFFFFFFE`)
"will suppress the drawing of the window border" **[docs]**. komorebi sets that colour on other
processes' windows (`windows_api.rs:1309`) **[source]**.

PowerToys issue #2151 is the evidence that this border matters. Users report a 1-pixel line of
wallpaper between windows that FancyZones has placed edge to edge, on Windows 10 and 11, at 100 %
scale, varying by app. One commenter's analysis (oaledo, 2023-04-22): "Every window has a 1px
border, however some windows' borders are (partially) transparent." Another found on Windows 10
that the gap appears only with coloured window borders switched off. Several say Windows' own
Snap looks the same. All **[reported]**; I could not check any of it.

If that analysis is right, two windows can be flush by extended frame bounds, exactly as the
brief defines success, and still show a faint line where both translucent borders meet. Whether
the border lies inside the extended frame bounds is **[not measured]**.

Options for the designer once the VM screenshots settle it:

1. Define success as extended-frame-bounds flush and accept the border as Windows' own look.
   This is what Windows Snap and every tool above do.
2. Offer an optional overlap of `DWMWA_VISIBLE_FRAME_BORDER_THICKNESS` pixels on shared interior
   edges only (never on work-area edges, where it would spill onto another monitor: the
   complaint FancyZones users have about the negative-spacing workaround).
3. Offer an option to set `DWMWA_BORDER_COLOR` on snapped windows to an opaque colour or to
   none. Windows 11 only, changes the app's look, needs the same restore logic as corners.

## 8. Verdict on forking AutoHotkey

**Do not fork. A fork can do nothing here that a script cannot do through `DllCall`.**

| Need | Script route | Would a fork help? |
|---|---|---|
| Physical-pixel coordinates | `SetThreadDpiAwarenessContext(-4)` around the operation; documented by AutoHotkey | Only by making it the default. Upstream already did in the `alpha` branch manifest. |
| Visible frame | `dwmapi\DwmGetWindowAttribute`, attribute 9 | No |
| Move and size | `SetWindowPos`, `SetWindowPlacement` | No |
| State | `IsZoomed`, `IsIconic`, `IsWindowArranged`, `GetWindowLongPtrW` | No |
| Work area | `MonitorFromWindow` + `GetMonitorInfoW` | No |
| Corners, border colour | `dwmapi\DwmSetWindowAttribute`, attributes 33 and 34 | No |
| Cloak test | attribute 14 (the built-in search already applies it) | No |
| Elevated windows | `AutoHotkey64_UIA.exe` from the stock installer | No. UI Access is a manifest flag plus a signature and a trusted location, not code. The installer already produces it. |
| Drag-start notification to undo corner changes | `SetWinEventHook` + `CallbackCreate` | No |
| Speed | `DllCall` overhead is microseconds; skip `WinMove` to avoid `WinDelay` | No |

What **nothing** in AutoHotkey, forked or not, can do: change how another process answers
`WM_GETMINMAXINFO` or `WM_SIZING`. That needs code inside the target process (a native DLL
injected with a hook). It is a different project with real stability and anti-cheat risk, and is
not recommended.

For the record, if someone forked anyway to make the built-ins frame-aware, these are the
changes and what else they would disturb (v2.0.30 paths):

- `source/lib/win.cpp:296-311` (`WinMove`) and `:2144-2178` (`WinGetPos`): switch to visible-frame
  coordinates. Breaks every existing script that hard-codes offsets, and any script that mixes
  these with the items below.
- `source/util.cpp:1808-1828` (`CoordToScreen`): CoordMode "Window" is relative to the
  `GetWindowRect` corner. It feeds `Click`, `MouseMove`, `MouseGetPos`, `PixelSearch`,
  `ImageSearch`, `ToolTip`, `Menu.Show`, caret coordinates. Left alone, window-relative
  coordinates stop matching `WinGetPos`; changed, every recorded click position shifts.
- `source/script_gui.cpp` (46 uses of `GetWindowRect`/`MoveWindow`): `Gui.Move`, `Gui.GetPos`,
  `Gui.Show` positioning would disagree with `WinMove` on the same window unless changed too.
- `source/lib/InputBox.cpp`, `source/script2.cpp`, `source/error.cpp`: dialog and tooltip
  placement.
- `source/resources/AutoHotkey.exe.manifest`: adding `dpiAwareness` changes the whole process:
  GUI scaling and `A_ScreenDPI` semantics (v2.0 has no `WM_DPICHANGED` handling), `MsgBox`,
  `InputBox`, tooltips, menus, tray, and every coordinate from `MouseGetPos`, `MonitorGet`,
  `SysGet`, `PixelGetColor`, `ImageSearch`, `ControlGetPos` on mixed-DPI systems. The AutoHotkey
  docs explain this trade-off as the reason v2.0 was left system-aware.
- Ongoing cost: rebasing on every upstream release, and the UIA executables must be re-signed
  for a custom build.

## 9. Recommended algorithm

Plain steps. The designer chooses names and structure. Constants are Win32 values. The
`DllCall` lines are **untested sketches** written from the documentation, not code that has run.

**Setup, once per snap call**

1. **Enter physical-pixel space.**
   `old := DllCall("SetThreadDpiAwarenessContext", "ptr", -4, "ptr")`. If it returns 0, try -3.
   If the function does not exist (before Windows 10 1607), carry on without it. Restore `old`
   in a `finally` block at the end. Everything below runs inside this context.

2. **Resolve the target window to one HWND**, then reject, with a reason the caller can show, if:
   - it is `GetDesktopWindow()` or `GetShellWindow()`, or its class is `Progman`, `WorkerW`,
     `Shell_TrayWnd`, `Shell_SecondaryTrayWnd`;
   - it lacks `WS_VISIBLE` (0x10000000), or has `WS_CHILD` (0x40000000) or `WS_EX_TOOLWINDOW`
     (0x80);
   - it is not its own root: `DllCall("GetAncestor", "ptr", hwnd, "uint", 2, "ptr") != hwnd`;
   - it is `WS_POPUP` (0x80000000) without `WS_THICKFRAME` (0x40000) and a caption or min/max
     box (section 6.4);
   - it is cloaked: attribute 14 returns non-zero;
   - it is hung: `DllCall("IsHungAppWindow", "ptr", hwnd)`. A synchronous `SetWindowPos` on a
     hung window blocks the script.

3. **Normalise the state.**
   - Minimized (`IsIconic`): refuse, or restore first. Pick one and document it.
   - Maximized (`IsZoomed`): restore. Either `ShowWindow(hwnd, 9)` (SW_RESTORE), or, to avoid the
     visible jump to the old restored position, `SetWindowPlacement` with `showCmd = 9` and
     `rcNormalPosition` set to the target converted to workspace coordinates (section 4). The
     simple route is fine for a first version.
   - Arranged (`IsWindowArranged`, in `try`): no known need to change it. Record it, because the
     VM results may show a need.

4. **Pick the monitor and read its work area.** `MonitorFromWindow(hwnd, 2)`
   (MONITOR_DEFAULTTONEAREST), or the monitor the caller names, then `GetMonitorInfoW` with a
   40-byte `MONITORINFO` whose first DWORD is 40; `rcWork` is at offset 20. Do not reuse a work
   area read outside the per-monitor context.

5. **Compute the target visible rectangle from shared edges.** With work area
   `L, T, R, B`, `W = R - L`, `H = B - T`, and a grid of `cols` by `rows`:

   ```
   xEdge(i) = L + (i * W) // cols      for i = 0 .. cols
   yEdge(j) = T + (j * H) // rows      for j = 0 .. rows
   ```

   A cell at column `c`, row `r`, spanning `cs` by `rs`, is
   `[xEdge(c), xEdge(c+cs))` by `[yEdge(r), yEdge(r+rs))`. One function, integer arithmetic, no
   separate width calculation. `xEdge(0) = L` and `xEdge(cols) = R` exactly, so outer cells are
   flush with the work area; neighbours share the identical edge; cells differ in size by at
   most one pixel. Right and bottom are exclusive, as in every Win32 `RECT` **[docs]**. Halves,
   thirds, two-thirds, quarters and sixths are all calls to this one function.

**Place, measure, correct**

6. **Measure the margins of this window now.** Read both rectangles:

   ```ahk
   wr := Buffer(16), fr := Buffer(16)
   DllCall("GetWindowRect", "ptr", hwnd, "ptr", wr)
   hr := DllCall("dwmapi\DwmGetWindowAttribute", "ptr", hwnd, "uint", 9, "ptr", fr, "uint", 16, "int")
   ```

   If `hr` is not 0, treat the margins as zero. Otherwise, per side:

   ```
   mL = fr.left   - wr.left        mT = fr.top    - wr.top
   mR = wr.right  - fr.right       mB = wr.bottom - fr.bottom
   ```

   Four independent numbers. Never halve a size difference, never assume the top is zero, never
   use `SysGet`.

7. **Ask for the window rectangle that puts the visible frame on the target.**

   ```
   x  = target.left - mL                    y  = target.top - mT
   cx = target.width  + mL + mR             cy = target.height + mT + mB
   ```

   ```ahk
   ok := DllCall("SetWindowPos", "ptr", hwnd, "ptr", 0, "int", x, "int", y, "int", cx, "int", cy, "uint", 0x0014)
   ```

   `0x0014` is `SWP_NOZORDER | SWP_NOACTIVATE`. Call it synchronously (no
   `SWP_ASYNCWINDOWPOS`) so the result can be read straight away; step 2 already excluded hung
   windows. If `ok` is 0 and `A_LastError` is 5, stop and report "elevated window" (6.7).

8. **Re-measure and compare.** Read both rectangles again and recompute the margins. The window
   is placed when the visible frame equals the target on all four edges.
   - Treat `GetWindowRect` as the truth about whether the window took the size, and the frame
     bounds as the truth about margins. Whether the frame bounds are already current the instant
     `SetWindowPos` returns is **[not measured]**; if the VM shows them lagging, compare
     `GetWindowRect` inset by the fresh margins instead.
   - **Margins changed** (the window crossed to another DPI, or changed state): go back to
     step 7 with the new margins. This is the "set it twice" that FancyZones and GlazeWM do.
   - **Margins unchanged but the size is not what was asked**: the window refused. Go to step 9.
   - Allow at most three passes through steps 7 and 8. Never loop until equal; two programs
     correcting each other will fight forever.

9. **Policy for a window that refuses the size.** In order:
   1. **Retry once with `SWP_NOSENDCHANGING`** (flags `0x0414`). This is what komorebi and
      GlazeWM always pass; it skips the minimum-size check (section 4). Make it an option that is
      on by default, so it can be turned off for an app that misbehaves when squeezed.
   2. **If it still differs, keep the actual size and choose where the error goes.** Reposition
      with `SWP_NOSIZE` so that, on each axis:
      - a cell touching exactly one work-area edge keeps that edge flush and puts the whole
        error on its inner edge;
      - a cell touching both edges, or neither, keeps its left or top edge on the target.

      A window larger than its cell (minimum size) then overlaps inward and never leaves the
      work area. A window smaller than its cell (step size) leaves its gap on the inner side.
   3. **Non-resizable windows** (no `WS_THICKFRAME`): skip the resize, apply the same anchoring.
   4. **Report, do not hide.** Return what was achieved: the target, the actual visible frame,
      the per-edge difference, and a reason (`ok`, `min-size`, `step-size`, `not-resizable`,
      `elevated`, `rejected:<why>`). The test suite asserts on this, and a caller can show a
      tooltip instead of failing silently.

   Closing such a gap properly means resizing the **neighbour**, which requires the library to
   remember which windows it placed in which cells. That is the "one window a pixel longer"
   idea from the brief, generalised. It is a sound later feature (komorebi's scrolling layout
   does the equivalent) and should not be in the first version.

10. **Check once more a moment later.** Some apps re-layout after the move. Schedule a single
    re-check with `SetTimer` (not `Sleep`, so the hotkey returns at once), compare, and run one
    more pass of steps 6 to 8 if the frame moved. The delay is a guess, 50 to 150 ms, to be
    tuned from VM observations. One re-check only.

**Optional finish**

11. **Corners.** If enabled, on Windows 11 only:
    `DllCall("dwmapi\DwmSetWindowAttribute", "ptr", hwnd, "uint", 33, "int*", 1, "uint", 4, "int")`
    and ignore failure. Remember the HWND; set it back to 0 (default) when the user next drags
    that window, or accept square corners until it closes (7.1).

12. **Restore the DPI context** saved in step 1, in `finally`.

**Rules that hold throughout**

- Never use `WinMove` or `WinGetPos` in this path: wrong rectangle, and 100 ms of `WinDelay`
  per call.
- Load `dwmapi` once (`#DllLoad "dwmapi"`), so `DllCall` does not load and unload it per call.
- Measure margins per window, per snap, after restoring, and again after the move.
- All rectangles are left, top, right, bottom with exclusive right and bottom. Convert to width
  and height only at the `SetWindowPos` call.
- Success means **the visible frame equals the target**, not "the call returned true".

## 10. What the VM must settle

These are the claims the design leans on that this document could not verify. In priority order:

1. **Does extended-frame-bounds flush look flush?** Two different apps side by side, plus one
   against the work-area edge; zoom the screenshot at the seam and count wallpaper-coloured
   pixel columns (7.3). Then the same with Windows' own Snap as the reference.
2. **Margins per window type and per scale**: Notepad, Explorer, a Chromium browser, an Electron
   app, Windows Terminal, a Store app, a non-resizable dialog, a borderless window; at 100 %,
   125 %, 150 %; restored, maximized, arranged.
3. **Does the script's DPI context behave as documented?** Compare `GetWindowRect` with the
   frame bounds before and after `SetThreadDpiAwarenessContext(-4)` at a scale that differs from
   the sign-in scale.
4. **Are the frame bounds current immediately after `SetWindowPos` returns?** (step 8)
5. **Which windows refuse sizes, and does `SWP_NOSENDCHANGING` change that?** Include Windows
   Terminal and a conhost window at full height.
6. **Elevated target**: which call fails, with which error, and does the same script under
   `AutoHotkey64_UIA.exe` succeed?
7. **Are corners rounded on the VM at all?** If not, corner work cannot be validated there
   (7.1).
8. **Arranged windows**: margins, and what `SetWindowPos` does to the arranged state.
9. **Mixed-DPI monitors**: only if the VM can present two displays at different scales;
   otherwise this stays unverified and should be listed as such in the library's README.

## 11. Sources

Source code (shallow clones, read 2026-11-11):

- AutoHotkey v2.0.30, `https://github.com/AutoHotkey/AutoHotkey/tree/v2.0.30` (commit `43e233e`);
  `alpha` branch at `c727bdf`.
- AutoHotkey documentation source, `https://github.com/AutoHotkey/AutoHotkeyDocs/tree/v2/docs`:
  `misc/DPIScaling.htm`, `lib/WinMove.htm`, `lib/WinGetPos.htm`, `lib/SetWinDelay.htm`,
  `Program.htm`.
- PowerToys, `https://github.com/microsoft/PowerToys` at `37bdbbc`:
  `src/modules/fancyzones/FancyZonesLib/`, `src/common/utils/window.h`.
- komorebi, `https://github.com/LGUG2Z/komorebi` at `72aa4c9`.
- GlazeWM, `https://github.com/glzr-io/glazewm` at `5709ad0`.
- Windows Terminal, `https://github.com/microsoft/terminal` `main`:
  `src/cascadia/WindowsTerminal/IslandWindow.cpp`, `src/interactivity/win32/windowproc.cpp`.

Microsoft documentation:

- `https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-getwindowrect`
- `https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute`
- `https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowpos`
- `https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-windowposchanging`
- `https://learn.microsoft.com/en-us/windows/win32/api/winuser/ns-winuser-windowplacement`
- `https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-iswindowarranged`
- `https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setthreaddpiawarenesscontext`
- `https://learn.microsoft.com/en-us/windows/win32/hidpi/high-dpi-desktop-application-development-on-windows`
- `https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/ui/apply-rounded-corners`
- `https://learn.microsoft.com/windows/terminal/customize-settings/interaction`

Reports and scripts:

- `https://github.com/microsoft/PowerToys/issues/2151` (1-pixel gap, open since 2020-04-15)
- `https://gist.github.com/th0th/5428836c4e8c75f674a43d4b3822576f` (Advanced Window Snap with
  `WinGetPosEx`, v1)
- `https://gist.github.com/dusty-phillips/028bf4c63b538d3924aeb7f9a03ad5eb`,
  `https://gist.github.com/Cerothen/b52724498da640873fa27052770ac10d` (`SysGet` variants, v1)
- `https://www.autohotkey.com/boards/viewtopic.php?p=87343`,
  `https://www.autohotkey.com/boards/viewtopic.php?p=87650` (forum threads; search results only,
  the site returned HTTP 403 to automated fetches)
- `https://www.autoitscript.com/forum/topic/183516-_winapi_setwinowpos-access-denied` (access
  denied on an elevated window; search result only)
