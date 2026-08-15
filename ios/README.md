# TagTunes

An iPhone app for young children. Tap a physical card to the phone, and a song,
album, or playlist starts playing in the Music app. It also tells jokes, takes a
small set of spoken commands, and hands off to Libby for library audiobooks.

Built for pre-readers: every control a child touches is large, labelled with an
icon, and impossible to use destructively. Everything else lives behind a
grown-up gate.

> Note: this directory is an iOS app in a repository that otherwise contains
> `wobot`, a Node.js HipChat bot. They are unrelated — the app was added here
> because this is the repository the work was requested in.

## Getting it running

Requires **Xcode 16 or newer** (the project uses synchronized file groups,
`objectVersion = 77`) and a **physical iPhone 7 or newer**. NFC does not work in
the Simulator, and neither does Apple Music playback.

```sh
open ios/TagTunes.xcodeproj
```

Then, once:

1. Select the **TagTunes** target → Signing & Capabilities → set your team.
2. Change `PRODUCT_BUNDLE_IDENTIFIER` from `com.example.tagtunes` to something
   you own.
3. Add the **Near Field Communication Tag Reading** capability. Xcode will merge
   it with `Config/TagTunes.entitlements`. This requires a paid Apple Developer
   account — NFC is not available on a free provisioning profile.

`ios/project.yml` is an equivalent [XcodeGen](https://github.com/yonaskolb/XcodeGen)
spec. The checked-in `.xcodeproj` is the source of truth; the spec is there if
you'd rather regenerate than merge project-file conflicts.

Run the tests with `⌘U`, or:

```sh
xcodebuild test -project ios/TagTunes.xcodeproj -scheme TagTunes \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

The test suite covers the pure logic — the voice grammar, the content filter,
the tag-identity parsing, the binding store, and the assistant's fallback
behavior. It deliberately does not cover NFC, MusicKit, or speech, which need
hardware.

## Two things worth knowing up front

**iPhone reads NFC, not RFID.** Core NFC talks to 13.56 MHz NFC tags. The
125 kHz RFID fobs sold for door entry and hotel keys are invisible to an iPhone,
and no app can change that. Buy NTAG213/215/216 stickers — see
[docs/HARDWARE.md](docs/HARDWARE.md).

**Libby is a handoff, not an integration.** OverDrive publishes no third-party
API for Libby: nothing can start an audiobook in it, read a loan, or move
playback position from outside. A Libby card opens Libby on the right title and
the child presses play there. The alternative would be scraping an internal
endpoint with a library-card credential, which is not a thing to build into a
child's toy.

## How it works

A card is a sticker with an identity. The identity is looked up against
bindings a parent made in the app; the sticker itself carries no instructions,
so a tag written by someone else means nothing here.

Two identity schemes, and the setup flow picks whichever the sticker supports:

| | Written NDEF | Hardware UID |
|---|---|---|
| Setup | App writes `tagtunes://tag/<uuid>` | None — uses the factory serial |
| Works with app closed | Yes | No |
| Works on locked stickers | No | Yes |

Writing is tried first and falls back to the UID automatically, so a mixed bag
of stickers all works.

### Architecture

```
TagTunes/
├─ App/          AppEnvironment — the one place that routes a tap to an action
├─ Models/       TagBinding, TagAction, TagIdentifier (+ deep-link parsing)
├─ Store/        BindingStore (JSON on disk), SettingsStore (UserDefaults)
├─ NFC/          TagReader — async wrapper over NFCTagReaderSession
├─ Music/        MusicController (SystemMusicPlayer), MusicLibraryBrowser
├─ Voice/        CommandGrammar, SpeechListener, VoiceCommand
├─ Jokes/        JokeBook + jokes.json
├─ Libby/        LibbyBridge
├─ KidSafe/      ContentGuard, ParentGate, KidSafeAssistant, providers
├─ Intents/      Siri shortcuts
└─ UI/           SwiftUI views
```

`AppEnvironment.handleTag(_:)` is the funnel. Foreground scans, background NFC
reads, deep links, and Siri all converge there, so a card behaves identically
however it was read.

Playback goes through `SystemMusicPlayer`, not `ApplicationMusicPlayer`, because
the ask was for music to play *in the Music app*. That gets correct Lock Screen
controls, CarPlay, and HomePod handoff, and playback survives TagTunes being
killed.

## Safety model

The short version: **there is no path from a child to a language model.**

- Voice is transcribed on-device and matched against a fixed grammar. An
  unrecognized phrase is dropped, not forwarded. `CommandGrammar` has no
  fallback branch.
- Jokes always start from a bundled, human-written list. With the assistant
  off (the default) that list is the only thing the app can say.
- With the assistant on, the model is asked only to *reword* a joke that
  already exists in that list. Its output is filtered, and anything rejected
  falls back to the original joke — so a filter hit looks exactly like the
  assistant being switched off.
- The model is Apple's on-device one. Nothing leaves the phone; there is no
  server, no account, and no network dependency.

[docs/SAFETY.md](docs/SAFETY.md) has the full model, including what it does
*not* protect against.

## Not built

Stated plainly rather than left to be discovered:

- **No app icon artwork.** `AppIcon.appiconset` is an empty 1024×1024 slot.
- **No universal links.** Background tag scanning uses the `tagtunes://` custom
  scheme, which surfaces as a notification the child taps. A true zero-tap
  background launch needs an `https://` link and an associated domain, which
  needs a website you control. `Config/Info.plist` is set up for the scheme;
  add `com.apple.developer.associated-domains` if you have a domain.
- **No sync.** Bindings live in a JSON file in Application Support. Moving to a
  new phone means re-pairing the cards.
- **Volume commands are best-effort.** There is no public API to set output
  volume; `SystemVolume` drives `MPVolumeView`'s slider, which is a no-op on
  CarPlay and some Bluetooth routes.
- **English only.** `CommandGrammar` and `jokes.json` are hardcoded en-US.
