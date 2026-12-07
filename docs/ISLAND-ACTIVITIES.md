# Live activities in the island

Any Mac app can show what it is doing in Velvane's island: a game starting, a download, an update running in the background, an error. The app posts a distributed notification with a small JSON payload, and the island draws it. Apps don't need a library or a key, sandboxed apps can post it too, and when Velvane isn't running nothing happens.

Apps that send it today: [Uncork](https://uncorkmac.com/en/?src=velvane-docs) shows a game starting, its downloads and Steam updates, and steps out of the way while you play.

## Sending

```swift
let payload: [String: Any] = [
    "v": 1,
    "id": "com.example.player.download.42",   // the same for the whole life of the activity
    "app": "com.example.player",              // your bundle id: the island shows your icon, a click opens your app
    "kind": "download",
    "state": "update",
    "title": "Starfall",
    "subtitle": "Downloading",
    "progress": 0.42,
]
let json = String(data: try JSONSerialization.data(withJSONObject: payload), encoding: .utf8)!
DistributedNotificationCenter.default().postNotificationName(
    .init("studio.nazaroff.velvane.activity"), object: json, userInfo: nil, deliverImmediately: true)
```

The JSON goes in `object`, not `userInfo`, because sandboxed apps can't attach a `userInfo` to a distributed notification.

## Fields

| key | | |
|---|---|---|
| `v` | number | Format version, `1`. Other versions are ignored. |
| `id` | string | Identifies one activity from `start` to `end`. |
| `app` | string | Your bundle id. |
| `kind` | string | `launch`, `download`, `background`, `error`; anything else is drawn like a download. |
| `state` | string | `start`, `update` or `end`. |
| `title` | string | Short: a game, a file, an app. Up to 80 characters are shown. |
| `subtitle` | string | Optional. The stage: "Preparing", "Starting", "Installing". |
| `progress` | number | Optional, 0…1. Send it at most once a second. |
| `alert` | bool | Optional. Shows the title and subtitle under the notch for a few seconds. |
| `quiet` | bool | Optional. While this activity is alive, the island hides completely: it draws nothing, takes no clicks and doesn't watch the pointer. Use it while a full-screen game is in front. |

## How the island draws it

- **launch**: your icon on the left of the notch, a spinner on the right. Set `alert` on the stage people care about ("Running", "Closed").
- **download**: your icon and the percentage beside the notch, and in the open island's top-right corner.
- **background**: the same, but never with an alert, and only when no music or timer is showing. For updates nobody waits for.
- **error**: a warning sign and your title under the notch. Send `start` with `alert`; you can send `end` right after.
- A click on the activity in the open island brings your app forward.

Always send `end`, also when the work fails. Without it an activity still doesn't stay forever:

- when your app quits (or crashes), its activities end at once;
- while your app runs, a `quiet` activity lasts until its `end`, so a long game needs no repeats; any other kind lasts 10 minutes after its last message;
- an activity whose `app` isn't running (a script, say) lasts a minute after its last message.

## Trying it

`tools/island-activity.sh demo` runs a short download from start to end, and `tools/island-activity.sh '<json>'` sends one message.
