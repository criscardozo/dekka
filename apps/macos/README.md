# Dekka — macOS hub

The menu bar app at the centre of Dekka. It reads the calendar, the Notification
Center database, microphone and camera use, the active Focus, Claude Code's hook
events and the weather; builds one state object; and serves it, together with the
pages in [`../web`](../web), over HTTP and Server-Sent Events on the LAN. See the
[root README](../../README.md) for what it does and why.

## Layout

- `Sources/DekkaCore`: models, parsing, state logic, request auth and the artwork.
  No AppKit, EventKit or CoreAudio; the only part with tests.
- `Sources/Dekka`: the app: data providers, HTTP server, actions, the menu and the
  QR pairing window.
- `Sources/IconGen`: renders the icons from `DekatronArt`.
- `Tests/DekkaCoreTests`: Swift Testing suites for DekkaCore.
- `Support/`: the `Info.plist` template and the generated `AppIcon.icns`.
- `build-app.sh`: release build, bundle and sign.

## Build and run

From `apps/macos`:

```sh
swift build                 # debug build
swift test                  # logic tests (DekkaCore)
./build-app.sh              # release .app into ./build, signed
./build-app.sh --install    # build, sign, copy to ~/Applications, relaunch
swift run IconGen           # re-render the icons after editing DekatronArt.swift
```

The `.app` bundles `../web` as `Contents/Resources/web`, so a change to the pages
needs a rebuild to reach the installed app. While developing, `swift run Dekka`
serves `../web` straight from the repo (or `DEKKA_WEB_DIR`, if set).

After moving or renaming the repo directory, `rm -rf .build` first: SwiftPM caches
absolute paths there.

The app is signed with the personal Apple Development certificate (team
`FA737M2U79`, bundle ID `dev.cardozo.dekka`). The stable signature matters: macOS
ties Calendar and Full Disk Access grants to it, so ad-hoc signing would make you
grant them again after every build.

First launch creates `~/.config/dekka/config.json` with a random token and a
starter keypad, and asks for Calendar access.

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
  "hiddenNotificationApps": ["Firefox", "Claude Usage"],  // by shown name or bundle ID
  "keepAwake": { "from": 8, "to": 20 },             // no idle sleep 08:00–19:59 while a client is connected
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

- `hiddenNotificationApps` leaves apps out of the notification count, matching
  the bundle ID or the name the dashboard shows, ignoring case.
- `keepAwake` holds a "no idle sleep" power assertion while at least one client
  is connected and the local hour is in `[from, to)`. The window may wrap
  midnight (`22` to `6`), and `from == to` means all day. The display still
  sleeps. Off when absent. The menu shows ☕︎ while it is held, and
  `pmset -g assertions` lists it as "Dekka: dashboard conectado".
- `maxNotifications` from earlier versions is ignored: the hub always counts
  every pending notification.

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
