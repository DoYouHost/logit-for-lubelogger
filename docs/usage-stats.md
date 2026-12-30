# Usage statistics

Opt-in, anonymous counts of **which parts of the app are used**, sent to a
self-hosted [Aptabase](https://github.com/aptabase/aptabase). The mechanism lives
in `app_usage`, the question, the details page and the controller in `app_usage_ui` (shared
with bambuddy-mobile, see [shared-packages.md](shared-packages.md)); this file is what only this app decides. Nothing is sent until the user agrees, and
a build without a server cannot send at all. **Read it before touching
`lib/core/usage/`, the usage section of Settings, the HTTP
client's interceptors or the usage paragraphs of the privacy policy.**

## What leaves the phone

One event per name per local day, sent **after** the day is over, sorted, with the
day as the only property. No counts, no time of day, no order.

| name | meant | example |
|---|---|---|
| `screen:<route pattern>` | the screen was opened | `screen:/vehicle/:id` |
| `action:<METHOD>:<reduced path>` | the server accepted a write | `action:POST:/api/vehicle/gasrecords/add` |
| `tap:<control id>` | a named control was pressed | `tap:garage.card` |
| `server:<version>` | the version of the server it talked to, numbers only | `server:1.7.4` |

The SDK adds to every event what it reads itself (aptabase_flutter 0.5.0): OS name
and version, locale, app version and build, whether it is a debug build, the SDK
version and a session id. No device model, no identifier. The server derives a daily
"user" label from the IP and user agent with a salt that rotates.

Ids carry no user data by construction:

- a route is reported by its **pattern**, never the location;
- a path keeps only segments shaped like a word (`[a-z_-]`, or `v1`) and turns every
  other one into `:id`; the query (`?vehicleId=`) is never part of it, and
  `usageValueWords` lists route words after which the next segment is a value however
  it looks (none today: no route here carries a name);
- a tap is the control's `logTag` identifier. **No tag in this app encodes a value after
  the id** (the diagnostic redactor's `fields`), so the probe's default decomposer is
  used; a tag that ever carries user data must not reach `tap:` (the ledger refuses an
  `@`).

## Wiring

| where | what |
|---|---|
| `main.dart` | `UsageStats.open` reads the stored consent (`PrefsUsageStorage`) before the first frame, before the router and any HTTP client are made, and is the `usageReporterProvider` override; `usageBindingsOverride` beside it |
| `usage_bindings.dart` | what `app_usage_ui` takes from this app: the demo flag, the server's version, the texts that name this app's data, the example day |
| `router.dart` | `UsageRouteTracker` beside the diagnostic `NavigationProbe` |
| `createBareDio()` | `UsageActionTracker`, only where `UsageStats.reporter` is set |
| `app_usage_ui` | `usageControllerProvider`: consent, the tap probe and the server version while consent is granted, the flush at launch and on resume |
| `app.dart` | reads the controller once |
| `garage_screen.dart` | asks the question on its first frame |

Traps:

- **The path is reported below the base URL.** A server may be served under a prefix
  (`https://host/my-cars`); the tracker cuts the base URL's path first (tested).
- **A queued write is not an action.** An offline write is answered `202` by
  `OfflineInterceptor` and delivered later; the action is counted when the server
  accepts it, never at the 202 (tested in `test/usage/usage_wiring_test.dart`).
- **A refused write is not an action even when the status is 200.** LubeLogger answers
  a refusal with `{"success": false}`, so `LubeLoggerUsageActionTracker` reads the body
  like the repository does (`_ensureSuccess`); the shared tracker alone counts every 2xx.
- **The question is asked once at a time** (`UsageController.asking`), and the controller
  is taken before the dialog opens: the garage that asked may be unmounted by the time of
  the answer, and a dialog opened over it goes with it, unanswered.
- **A second isolate counts nothing.** The WorkManager pass never runs `main`, so
  `UsageStats.reporter` is null there and its Dio gets no tracker: a write replayed by
  the background pass is the one action not seen.
- **The ledger checks the shape of each kind**, not only the alphabet: `server:` must be
  dotted numbers, `action:` must be `METHOD:/…`, `screen:` starts with `/`.
- **The server version** is read from `/api/info` (`serverInfoProvider`) only after
  consent, and only its leading numbers are sent (`usageServerVersion`), never the
  string the server reported. A resume re-notes it.
- **A demo is not counted** (`isPaused`), and the question waits for the first real
  server.
- **Withdrawing consent** empties the ledger and the SDK's queue and detaches the probe.
  A stored "granted" is ignored by a build with no server.
- **The tap probe holds the semantics tree open while attached**: a widget test that
  starts the app with consent granted must dispose its container before it ends, or it
  fails with an open `SemanticsHandle` (`close` in the usage tests).

## Build

`--dart-define=USAGE_APP_KEY=A-SH-…` and `--dart-define=USAGE_HOST=https://…`. The
`_build` recipe of the justfile passes both (`usage_app_key`, `usage_host`) to every
release build. They are public, every install carries them, so they are not a secret.
Debug builds and CI define neither, so `UsageConfig.isConfigured` is false there: the
controller does nothing and the switch is not shown. The tests rely on that.

## What the user sees

- **The question** (`askForUsageStats`): one dialog, once, on the garage's first frame.
  Neither the barrier nor the back button answers it, and "No, thanks" is as near as "I
  agree". The details open over the dialog, so reading them never costs the question.
- **Not asked** where an answer would be wrong: a build with no server, a consent
  already given or refused, a demo.
- **Settings**: a section with the switch (off is "refused", so the question is not
  asked again) and a row opening the details, both only in a build that can send.
- **What is sent** (`UsageDetailsScreen`): what is sent, what is not, and an
  example day *last*. The example is built from the trackers' own id builders.

## Play Data safety and the store listing

Not changed by the repository, only by hand in Play Console, **before** the release that
carries the feature: Data safety needs *App activity → App interactions* (collected, not
shared, optional, analytics) and *Approximate location* (the server infers it from the
IP). The store listing's "no analytics" line is already reworded in
[play-store-listing.md](play-store-listing.md); a listing-text commit to Play submits for
review, so that click is the maintainer's. Data deletion is declared as "yes" with the policy's `#data-deletion` section as its address (the policy lists what can be deleted and, for the statistics, why it cannot). The reasoning for each row, and for *Device or
other IDs* not being declared, is in bambuddy-mobile's `docs/usage-stats.md`.

## Not verified

Release build and a real send to the statistics host have not been tried from this
repository. `aptabase_flutter` instantiates nothing reflectively, but a release build is
the only thing that proves R8 leaves it alone ([release.md](release.md)).
