# Orbit — notes for Claude

Orbit is written from scratch (not a fork). Flutter UI in `lib/`, the tunnel in Kotlin
(`android/app/src/main/kotlin/app/orbit/client/`), the core is libXray built in CI.

- UI strings are Russian, written directly in the widgets.
- The VPN service runs in the `:vpn` process; the app talks to it through files in `filesDir`
  (`active.json`, `vpn.json`, `vpn_state.json`) and the `app.orbit.client.STATUS` broadcast.
- libXray: one process may run only one Xray instance, and pingBatch refuses while it runs one.
- There is no Android SDK in the cloud container; Kotlin is only compiled in CI. CI failures are
  readable through the check-run annotations API (the build log itself is not downloadable here).
- `flutter test --update-goldens test/preview_test.dart` renders the screens for a visual check.
- Versions: raise `version:` in pubspec.yaml with every change the user will see (minor for features,
  patch for fixes; the `+N` part is replaced by CI's run number). About shows version and build.

- Subscription routing (on by default): a server's `routing`/`dns` from Xray JSON replace Orbit's
  routing; rules naming geo lists the APK lacks are dropped (`GeoCodes`), and the service falls back to
  `fallback.json` (Orbit's routing) if Xray refuses the panel's config. Geo lists: runetfreedom,
  trimmed in CI by `core/geotrim` per `core/geo/*.rules` into `assets/xray/` (the .dat files are not
  committed; the code manifests are).

- The accent colour is user-picked: `OrbitColors.accent` is mutable, set by `OrbitApp` from settings,
  which then rebuilds every element. Never use it in a `const` expression.
- Subscription requests carry Remnawave's HWID headers (`DeviceInfo`): a random id kept in prefs, so it
  changes when the app is removed (builds are still signed with throwaway keys).

- `incy://crypt1/` links open (`IncyLink`): INCY publishes the format and key for other clients (MIT).
- `happ://crypt…` links open (`HappLink`, crypt–crypt5), ported from LeeeeT/happ-decryptor; the keys
  are in `assets/happ/keys.json` (hex n/d/p/q, rebuilt by `tool/happ_keys.py` when crypt5 gets new
  markers). The decrypted URL is still shown in the app for now; the user plans to hide it before
  release.
- Wrapped links go through `WrappedLink`: `unwrap` opens happ://crypt…, incy://crypt1/ and
  happ://add/<url>; `findIn` digs one out of a provider's redirect page (`https://…/t/<token>`
  that opens Happ from a script, button or meta refresh). `SubscriptionRepo.fetch` follows HTTP
  redirects by hand (a Location may be happ://…) and such pages, at most 3 levels deep, and returns
  the final `url`, which is what gets stored.
- User-Agent per subscription (`PanelClient`, same HWID headers for all), as the user set it:
  plain https links are asked for strictly as Orbit; the one exception is a panel answering Orbit
  with Remnawave's `{"isFound":…}` page data (it does not know Orbit, e.g. horu): then INCY, Happ,
  v2rayNG (`PanelClient.unknownAppOrder`), and the one that worked is kept. A subscription from a
  Happ link (happ://crypt…, happ://add/, also dug out of a redirect page) is asked for as Happ first,
  from an INCY link as INCY first (`WrappedLink.clientFor`); only if the panel answers that without
  servers (Remnawave's `{"isFound":…}` page data, a 404, an HTML page) are the others tried, in
  `PanelClient.retryOrder` (Orbit, v2rayNG, INCY, Happ). `Subscription.client` keeps the app that
  worked and `retryClients` whether refreshes may try others (only link subscriptions). Happ's
  User-Agent is `Happ/<version>` (3.24.1 now) with `X-Device-Locale`. Network errors are not retried.
- Orbit handles `happ://` and `incy://` VIEW intents (manifest), so it is offered in «Открыть в
  приложении» next to Happ/INCY. MainActivity (launchMode singleTask: one instance, one engine) keeps
  the link in `pendingLink` and says "available" on `orbit/links`; `DeepLinks.take()` fetches it
  once, and `Shell` opens the add sheet with it, adding at once (`submit: true`). Accepted:
  happ://crypt…, happ://add/, incy://crypt1/, incy://add/, incy://import/; other happ:// links get
  a clear error.
- qWDTT (released in 1.11.0, still badged «бета» in Форматы подписок only; WireGuard through VK call TURN relays, github.com/kostfuciy/qWDTT, GPL-3.0):
  CI builds its Go client at `core/QWDTT_COMMIT` into `jniLibs/<abi>/libqwdtt.so`, a program the
  VPN service runs (`QwdttTunnel`), as qWDTT's own app does; it is not linked into Orbit. A profile
  (`QwdttProfile`, from qwdtt://, wdtt://, JSON or a subscription's `profiles`) is a `Server`
  whose proxy outbound is a placeholder (`settings.orbitQwdtt` + `settings.qwdtt`); `vpnOptions`
  passes the profile (plus HWID as device id, `qwdttDns`). The service starts the client before
  the TUN, waits for the server's WireGuard config (wg-turn.conf in filesDir/qwdtt), and puts an
  Xray `wireguard` outbound to 127.0.0.1:<port> in the placeholder's place. VK's captcha: the
  client prints `CAPTCHA_SOLVE|mode|uri|token`; "auto" is answered `error:unsupported` at once,
  manual ones open `CaptchaActivity` (WebView in the :vpn process, catches
  `captchaNotRobot.check`'s success_token) from a notification or the home screen
  (`VpnStatus.vk == 'captcha'`). Not pinged.
- qWDTT «Аккаунт ВК» (`OrbitSettings.qwdttVkAccount` → `vkAuth: account`): `VkAccount` (VPN process)
  joins each call in a hidden WebView with the user's VK session (cookies of the :vpn WebView,
  signed in through `VkActivity`), catches `turn_server` and gives it to the client as
  `-vk-creds-file` at start and as `TURN_CREDS|hash|base64` when it prints `VK_AUTH_REQUIRED|hash`
  (creds last ~9 min). A hidden join that fails asks the user (`VpnStatus.vk == 'join'`, notification,
  `VkActivity` join mode). The app process has no WebView: it learns the session from
  `vk_account.json` (`Native.vkAccount`). Sign-in/out go through `VkActivity` modes.
- NaiveProxy (1.13.0, «бета» in Форматы подписок; github.com/klzgrad/naiveproxy, BSD-3-Clause, notice in
  `assets/licenses/`): CI takes the project's own release at `core/NAIVE_VERSION` (checked against
  `core/NAIVE_SHA256`; change both together) into `jniLibs/<abi>/libnaive.so` and runs
  `tool/naive_smoke.py` against the Linux build of the same release. A server (`NaiveServer`, from
  naive+https://, naive+quic://, naive's config.json, or a link list mixed with others:
  `SubscriptionRepo._mixedLinks`) is a `Server` with a placeholder outbound (`settings.orbitNaive` +
  `settings.naive`). `NaiveTunnel` starts naive as a SOCKS server on a free port with a random password
  (other apps could find it) and the service puts an Xray `socks` outbound there. naive is given the
  server's IP through `host-resolver-rules`. No UDP: `orbit-block` rule, a line in the server's details.
  Pings through the proxy start naive in the app's process for the batch (`startNaive`/`stopNaive`).
  Only naive's ERR_ codes go to the log: its output names every site.
- Настройки → qWDTT (`QwdttPage`): VK sign-in mode, streams (`qwdttWorkers`, 0 = profile's), captcha
  mode (`QwdttCaptcha` → -captcha-mode auto/wv/rjs), DNS for VK, and every qWDTT profile's hashes
  (`QwdttProfilePage`, saved through `SubscriptionsNotifier.updateServer`; a URL subscription's
  refresh replaces the edits).
- Subscription updates (the user's rule, for whitelists): only when Orbit is opened or launched
  (`refreshAll(onlyDue: true)`) and by hand; no timer, nothing in the background. A refresh never
  reconnects: the running tunnel keeps its copy, a changed server applies on the next connect. A
  failed refresh changes nothing (servers are stored only after a successful fetch).
- Battery: tabs off screen have their tickers off (`TickerMode` in `Shell`), the connection timer
  runs only while the app is visible (`appVisibleProvider`), the
  connect button repaints on its own layer, and every dialing outbound gets TCP keepalive 120 s /
  60 s (`keepAliveIdle`/`keepAliveInterval`, a panel's own sockopt wins) instead of Go's 15 s.
- The tab bar (`_NavBar`): a pill slides to the selected tab, icon and label colours animate.
- Releases: pushes to `main` publish releases (Latest), to `beta` pre-releases; «[no release]» in
  a commit message builds without publishing.
- Настройки → «Форматы подписок» (`FormatsPage`) lists what can be added; keep it and About's
  «Подписки» row in step when a format is added.

- Interfaces (1.12.0): `OrbitSettings.uiStyle` — modern (default, `lib/ui/next/`), classic (`Shell`,
  the old tabs, kept as it was) and newYear (the modern screens with `NextPalette.snowy` and the
  winter art in `winter_home.dart`/`winter_bits.dart`, SVGs in `assets/winter/`). `AppHost` (above
  both) owns the lifecycle: visibility, links, «Другой сервер» from the notification
  (`serversRequestProvider`), autoconnect, refreshes; switching never touches the tunnel. The New
  Year interface may go back by itself from 15 January (`newYearUntilHolidaysEnd`,
  `styleBeforeNewYear`/`newYearSince`). Pickers in both Оформление pages (`InterfacePicker`).
- Autoconnect is only «При открытии приложения» (at launch, if disconnected): no BootReceiver.
- The VPN notification shows speed every 3 s while the screen is on, with Отключить and «Другой
  сервер». The service writes `last_connections.json` (logdir) per server for the details sheet.
- Errors in plain words: `explainError` (`lib/util/errors.dart`); logs parsed by `log_lines.dart`.
- Update check (Настройки, by hand only): GitHub releases, tags `v<version>-build<N>`; a build whose
  own release is a pre-release is offered pre-releases too (`newestRelease`).
- Subscriptions keep `support-url` and a dot colour index; favourites and order per subscription
  live in settings. Pure logic of the new UI is tested in `test/next_logic_test.dart`;
  `test/next_flow_test.dart` (CI) drives the real `OrbitApp` in both palettes: connects, drags the
  sheet, opens every page, small screens, large text. Screens: `test/next_preview_test.dart`, goldens
  in `test/goldens/next/` named after the mockups' screens (`home-off`, `ny-home-off`…).
- New UI rules learnt the hard way: the server sheet is one `DraggableScrollableSheet` for the whole
  life of the screen (never give it a key that changes: its controller cannot move to another sheet);
  controllers are created in `initState`, not `late final` on first use; the server list is lazy
  (`ServerSliver`). Text goes through `ns`/`nm` (line height as in the mockups), rows and cards
  through `kit.dart`. Snow is grey on the home screen while disconnected, always white elsewhere.
- Crashes: `crash.log` (`CrashLog` in Dart and Kotlin) is merged into the log page: uncaught errors,
  and on Android 11+ why a process ended (`ApplicationExitInfo`: crash of the core, ANR, memory).

## Planned
- Apply the user's design edits once they send them (from design/Orbit_дизайн.pdf).
- Own encrypted links (orbit://crypt…, our key pair): postponed by the user; only if they bring it up.
- A permanent signing key, before the app goes to other users (the user postponed it).
