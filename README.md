# Dekka

An old iPad becomes a personal dashboard and keypad on the desk, and a spare phone
(probably Android) becomes an "am I in a meeting?" light for whoever is around.

The iPad shows:

- the time, the date and the weather
- upcoming meetings and events, with a countdown and progress through the current one
- pending iPhone notifications (and the Mac's own)
- whether Claude Code is waiting on you
- the active Focus mode
- a keypad of buttons that run actions on the Mac, including switching Focus

The phone shows one thing, full screen: **free**, **in a meeting** or **on a call**.

## How it works

Nearly everything worth showing can only be read on the Mac: the calendar, the
notifications, Claude's state, whether the microphone is live. So the Mac is the
hub and the devices are thin clients.

```
┌───────────────────── Mac: Dekka.app (menu bar) ─────────────────────┐
│ EventKit ──────────────── upcoming events                           │
│ Notification Center DB ── pending notifications (iPhone via Mirroring) │
│ CoreAudio / CoreMediaIO ─ mic or camera in use → "on a call"        │
│ DoNotDisturb DB ───────── active Focus                              │
│ Claude Code hooks ─────── sessions waiting on you                   │
│ Open-Meteo ────────────── weather                                   │
│ Buttons ───────────────── shortcuts run / open / zsh / osascript    │
│ HTTP + Server-Sent Events on :8787                                  │
└───────────────┬──────────────────────────────────┬──────────────────┘
       iPad: /  (dashboard + keypad)       Phone: /status  (full-screen colour)
```

The hub polls its sources, builds one state object and pushes it to every
connected client whenever something changes; idle periods send nothing. Clients
render it and send button presses back.

## Design decisions

**The hub is a native Swift app.** It needs EventKit, CoreAudio, the Notification
Center database and macOS privacy permissions, all native. A Node or Bun server
would have ended up shelling out to Swift helpers anyway, and privacy permissions
attach reliably to a signed `.app` bundle, not to a loose binary under launchd.

**The clients are web pages, not apps.** Two reasons:

- With a free Apple signing account, a sideloaded iPad app stops launching every
  7 days until it is re-signed from Xcode. A dashboard that dies weekly defeats
  the point.
- The iPad is old. Current Xcode cannot target old iOS versions, but Safari will
  still open a page.

So the pages are plain ES5 and flexbox, with no build step and no framework: no
`let`/`const`, arrow functions, template literals, `fetch`, Promises, CSS grid,
CSS variables or flex `gap`. They work on whatever Safari the iPad is stuck on.

**Server-Sent Events, not WebSockets.** `EventSource` exists on every iOS version
an old iPad can run and reconnects by itself. If it keeps failing, the page falls
back to polling `/api/state` every 3 s.

**A small hand-rolled HTTP server** on Network.framework instead of a web
framework: a few LAN clients, no dependencies, full control over streaming.

**Dates travel as epoch milliseconds**, because old Safari parses ISO 8601
strings inconsistently.

## What each feature relies on

### Notifications

iOS does not let any app read another app's notifications. The workable route:
turn on **iPhone Mirroring**, so the iPhone's notifications land in the Mac's
Notification Center, then read the Mac's notification database:

```
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

It is SQLite (tables `record` and `app`, a binary plist per row, the text under
`req.titl`, `req.subt` and `req.body`) and needs **Full Disk Access**. Clearing a
notification deletes its row, so the table is exactly "pending". The Mac's own
notifications (Slack, Mail…) come from the same place.

The format is undocumented and Apple changes it between macOS releases. This is
the riskiest part of the project. `GET /api/debug/notifications` (from the Mac
only) dumps the raw keys of the newest records, to adapt the parser when it breaks.

### Meetings and "on a call"

Two signals, live use first:

1. **Microphone or camera in use** → *on a call*. The microphone check is per
   process (CoreAudio `kAudioProcessPropertyIsRunningInput`, macOS 14.4+), so music
   playing through AirPods does not count; the camera check uses CoreMediaIO. This
   catches unscheduled calls too. `ignoredMicApps` in the config excludes apps such
   as dictation tools.
2. **A busy calendar event happening now** → *in a meeting*.

All-day events, events marked "free" and invitations you declined never count.
Video-call links (Meet, Zoom, Teams, Webex, Whereby, FaceTime) are detected in an
event's URL, location or notes.

### Claude Code

Claude Code hooks call `scripts/claude-hook.sh`, which posts the event JSON to the
hub with a 1 s timeout and always exits 0, so it can never slow Claude down or
make it fail.

| Hook event | Shown as |
|---|---|
| `Notification` (permission prompt, question, idle) | **Te necesita** (amber, the panel lights up) |
| `Stop` (turn finished) | **Tu turno** |
| `UserPromptSubmit`, `PostToolUse` | **Trabajando…** |
| `SessionEnd` | removed |

Sessions untouched for 8 h are dropped, because closing a terminal never sends
`SessionEnd`.

### Buttons

A tap on the iPad sends a request to the hub, which runs the button's action:

| Type | Runs | Speed |
|---|---|---|
| `shortcut` | `shortcuts run "<name>"` | ~0.5–1 s (the Shortcuts CLI is slow) |
| `open` | `open <target>` (app, file, folder, URL) | instant |
| `shell` | `zsh -lc "<command>"` | depends |
| `applescript` | `osascript -e "<script>"` | fast |

The button turns green or red afterwards, and errors show on screen.

**Focus** has no public API for changing it. The reliable route is one Shortcut per
mode using the "Set Focus" action, run by a button. Reading the active Focus
works (best-effort, from `~/Library/DoNotDisturb/DB/`, behind Full Disk Access).

Conditions: the Mac must be awake, the devices on the same network, and requests
carry the token, so another device on the network cannot run commands on the Mac.

### Weather

[Open-Meteo](https://open-meteo.com): free, no API key. Give a place name (geocoded
once) or coordinates.

## Name and icon

The name comes from the **dekatron**, a 1950s counting tube: a ring of ten
cathodes inside a glass tube, with a neon glow stepping round them. It is a device
built to show a count, which fits.

The icon is a dekatron seen from above, with the orange glow on one cathode and a
fading trail behind it, so it reads as moving. The menu bar glyph is the same ring
in monochrome, and the number of lit cathodes is your status: **one** when free,
**three** in a meeting, **the whole ring** on a call.

The artwork is code (`Sources/DekkaCore/DekatronArt.swift`). `swift run IconGen`
renders the macOS `.icns`, the iOS and Android home-screen icons and a preview sheet
at `build/icon-preview.png`.

## Build and run

```sh
swift test                      # logic tests (DekkaCore)
scripts/build-app.sh            # release build into ./build, signed
scripts/build-app.sh --install  # build, sign, copy to ~/Applications, relaunch
swift run IconGen               # re-render the icons after editing DekatronArt.swift
```

The app is signed with the personal Apple Development certificate (team
`FA737M2U79`, bundle ID `dev.cardozo.dekka`). The stable signature matters: macOS
ties Calendar and Full Disk Access grants to it, so ad-hoc signing would make you
grant them again after every build.

First launch creates `~/.config/dekka/config.json` with a random token and a
starter keypad, and asks for Calendar access.

## Setup checklist

1. **Install**: `scripts/build-app.sh --install`. Menu bar → *Abrir al iniciar
   sesión* to start it at login.
2. **Calendar**: accept the prompt (or menu → Permisos → Calendario).
3. **Full Disk Access**: System Settings → Privacy & Security → Full Disk Access →
   add `~/Applications/Dekka.app`, then quit and reopen it. Turns on notifications
   and Focus.
4. **iPhone Mirroring** on, so iPhone notifications reach the Mac.
5. **Weather**: set `"weather": { "place": "…" }` in the config, then menu →
   *Recargar configuración*.
6. **Focus Shortcuts**: create `Foco Trabajo`, `Foco No molestar` and
   `Foco apagado`, each with the "Set Focus" action.
7. **Claude Code hooks**: see below.
8. **Devices**: menu → *Conectar iPad y celular (QR)…*
   - **iPad**: open the URL in Safari → Share → Add to Home Screen. Then Settings →
     Display & Brightness → Auto-Lock → Never, and Accessibility → Guided Access to
     keep it pinned.
   - **Phone**: open the status URL in Chrome → Add to Home screen. It uses the
     Mac's IP because Android resolves `.local` names unreliably, so reserve that IP
     in the router.

The token travels in the URL on purpose: a home-screen web app on iOS has storage
separate from Safari's, so the saved URL itself must carry it. (That is also why the
web manifest sets no `start_url`.)

The dashboard dims between 23:00 and 07:00.

## Claude Code hooks

Add to `~/.claude/settings.json`. The paths assume the repo lives at `~/dev/personal/dekka`; adjust them if it does not:

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "~/dev/personal/dekka/scripts/claude-hook.sh" }] }],
    "PostToolUse":      [{ "hooks": [{ "type": "command", "command": "~/dev/personal/dekka/scripts/claude-hook.sh" }] }],
    "Notification":     [{ "hooks": [{ "type": "command", "command": "~/dev/personal/dekka/scripts/claude-hook.sh" }] }],
    "Stop":             [{ "hooks": [{ "type": "command", "command": "~/dev/personal/dekka/scripts/claude-hook.sh" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "command": "~/dev/personal/dekka/scripts/claude-hook.sh" }] }]
  }
}
```

`DEKKA_PORT` overrides the port the hook posts to (default 8787).

## Configuration

`~/.config/dekka/config.json`, then menu → **Recargar configuración**. Every field
is optional.

```jsonc
{
  "port": 8787,
  "token": "…",                                     // generated on first run
  "weather": { "place": "Buenos Aires" },           // or "latitude" / "longitude"
  "calendar": { "excludedCalendars": ["Cumpleaños"], "lookaheadHours": 36 },
  "ignoredMicApps": ["com.example.dictation"],      // mic use that is not a call
  "maxNotifications": 30,
  "buttons": [
    { "id": "focus-work", "label": "Trabajo", "icon": "💼",
      "action": { "type": "shortcut", "name": "Foco Trabajo" } },
    { "id": "slack", "label": "Slack", "icon": "💬",
      "action": { "type": "open", "target": "/Applications/Slack.app" } },
    { "id": "lock", "label": "Bloquear", "icon": "🔒",
      "action": { "type": "shell", "command": "pmset displaysleepnow" } },
    { "id": "music", "label": "Play", "icon": "⏯️",
      "action": { "type": "applescript", "script": "tell application \"Music\" to playpause" } }
  ]
}
```

The starter keypad: Trabajo, No molestar, Sin foco (Focus Shortcuts), Mic on/off
(input volume toggle), Play/Pausa (Music), Apagar pantalla, Calendario, Claude.

## Endpoints

| Route | Auth | Purpose |
|---|---|---|
| `GET /`, `/status`, static files | none | the pages and icons |
| `GET /events` | token | Server-Sent Events stream of the state |
| `GET /api/state` | token | state as JSON (polling fallback) |
| `POST /api/action/{id}` | token | run a button |
| `POST /claude` | token or local tool | Claude Code hook events |
| `GET /api/debug/notifications` | token, from a local tool | raw keys of the newest notification records |

The token goes in `?token=` or `Authorization: Bearer`, and every route that
reveals state or runs an action needs it, even from the Mac itself. Otherwise any
local process could read notifications through Dekka without Full Disk Access of
its own, including processes of another user on the same Mac.

The one exception is `POST /claude`, so the hook needs no secret. It only takes
status in and reads nothing back. A request counts as a local tool when it comes
over loopback, carries a `Host` of `localhost`, `127.0.0.1` or `[::1]`, and has no
`Origin` header. A loopback socket alone is not enough: a web page open on the Mac
can post to localhost (CSRF), and a page whose domain re-resolves to 127.0.0.1 can
read the answers (DNS rebinding). Browsers give themselves away through `Origin`
or through their own domain in `Host`.

## Project layout

- `Sources/DekkaCore`: models, parsing, state logic and the artwork. No AppKit;
  covered by tests.
- `Sources/Dekka`: the menu bar app, data providers, HTTP server, actions, the
  pairing window.
- `Sources/IconGen`: renders the icons.
- `web/`: the iPad dashboard (`index.html`, `dashboard.js`, `dashboard.css`), the
  phone page (`status.html`) and `common.js`, shared by both.
- `scripts/`: `build-app.sh` and `claude-hook.sh`.
- `Support/`: `Info.plist` template and the generated `AppIcon.icns`.

## Status

Verified on this Mac (macOS 27):

- Calendar via EventKit, with real events showing.
- Auth: 401 without a token from the LAN, 200 with it. Path traversal is blocked,
  and the debug endpoint refuses LAN requests.
- Live push over SSE. A simulated Claude hook appears on the dashboard instantly,
  and nothing is sent while idle.
- Unknown buttons fail cleanly. 33 logic tests pass.

Not verified yet:

- **Notifications**: waiting on Full Disk Access to confirm that the macOS 27
  database still matches the expected format and includes the mirrored iPhone
  notifications.
- Focus reading, microphone and camera detection during a real call, and buttons
  pressed for real (the Focus Shortcuts do not exist yet).
- The iPad itself: model and iOS version unknown. If it runs iOS 12 or older, the
  pages may need more care.
- The Android phone.

## Ideas, not built

- Reach the hub away from home through Tailscale (free for personal use), or push
  the phone's status through ntfy.sh.
- A "meeting starting soon" state, for example in the last 10 minutes before an event.
- An Android home-screen widget for the status, if the full-screen page is not enough.
- Keep the Mac awake while the dashboard is in use: with the Mac asleep, buttons
  and updates stop.

## License

MIT. See [LICENSE](LICENSE).
