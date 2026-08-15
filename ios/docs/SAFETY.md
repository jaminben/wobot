# Safety model

This app is for children roughly 4–8 years old, who cannot read well, cannot
evaluate what an app tells them, and will press every button. The design
follows from that.

## The core claim

**A child using this app cannot reach a language model with free-form input.**

That is a structural property, not a prompt-engineering one. Trace every input:

| Input | Where it goes | Can it reach a model? |
|---|---|---|
| NFC tag | Identifier → dictionary lookup in `BindingStore` | No. A tag carries an ID, never text. |
| Voice | `SFSpeechRecognizer` → `CommandGrammar.parse` → `VoiceCommand` enum | No. Unmatched phrases return `nil` and are dropped. |
| Taps | `TagAction` enum | No. |
| Siri | Three declared `AppIntent`s | No. |

The model's *only* input is a `Joke` value drawn from `jokes.json`, in a
compiled-in prompt template. `AssistantProvider` has one method,
`rephrase(_ joke: Joke)`. There is no `chat`, no `respond(to:)`, and no
string parameter anywhere in the interface. You cannot inject into a function
that doesn't accept text.

## Defense in depth

Layers, outermost first. Each one alone would be insufficient; the point is
that a failure of any one of them lands on the layer beneath.

1. **The assistant is off by default.** `AssistantMode.curatedOnly`. The app is
   fully functional this way — the model is an enhancement, never a dependency.
2. **Turning it on requires the parent gate.** Face ID or device passcode, with
   an arithmetic fallback. The unlock expires after five minutes.
3. **The model runs on-device.** Apple's foundation model. No network, no
   server logs, no vendor, no retention policy. On hardware that can't run it,
   the feature does not exist rather than falling back to something hosted.
4. **The task is constrained to rewording.** A joke is picked from the book
   *first* and held as the fallback, then the model is asked to reword that
   specific joke. It cannot introduce a topic because it is never asked an open
   question.
5. **Single-turn, no history.** A fresh `LanguageModelSession` per call. There
   is no conversation to steer across turns.
6. **Apple's own guardrails.** Violations surface as thrown errors, handled
   like any other failure.
7. **`ContentGuard` filters the output.** Links, contact details, blocked
   topics, non-joke-shaped text, and control characters are all rejected.
8. **Rejection is silent and total.** No retry, no repair — the original book
   joke is told instead. The child's experience of a filter hit is identical to
   the assistant being switched off.
9. **A daily budget.** Spent *before* the call, so a provider that hangs or
   throws still can't be retried without limit.
10. **An audit trail.** Settings → Recent jokes shows every line the app said
    and where it came from, so a parent can verify the above rather than trust
    it.

## What `ContentGuard` actually is

A keyword filter with three matching rules (word-prefix, whole-word, and
substring for multi-word phrases), plus regexes for links and contact details,
plus a shape check.

**It is not a content-moderation system.** It would not survive an adversary,
and it is not meant to — the thing upstream of it is a fixed joke book and a
compiled-in prompt, so its job is to catch a model that wandered off task, not
one that was attacked. If this feature ever grows to accept child input or
generate freely, this file is not the control to scale up; replace it with a
real classifier.

It is deliberately biased toward over-blocking. `ContentGuardTests` pins one
false positive (a dice joke containing the word "die") on purpose, so the
tradeoff stays a decision rather than becoming a surprise.

## Privacy

- **Audio** never leaves the device. `requiresOnDeviceRecognition = true`,
  always, with no fallback path — if a device can't do offline recognition the
  feature is disabled rather than quietly uploading a child's voice.
- **The microphone is only live while a button is held.** No wake word. The UI
  shows a red waveform the entire time it's open.
- **No analytics, no crash reporting, no network calls.** The only outbound
  traffic in the app is MusicKit's (Apple's) and opening a Libby URL.
- **The joke audit lives in memory only.** A log of what a child was told is
  itself sensitive and has no business outliving the session.
- **Bindings are stored with `.completeFileProtection`** — unreadable while the
  device is locked.

## What this does not protect against

Said plainly, because a safety document that only lists strengths is not useful:

- **Apple Music content.** Cards play whatever a parent assigned. Explicit
  content in Apple Music is governed by Screen Time restrictions, not by this
  app.
- **Libby content.** Once the handoff happens, the app is out of the loop.
- **A determined older child.** The arithmetic gate is a speed bump. A device
  passcode is real; two-digit multiplication is not.
- **Physical tag swaps.** Anyone who can hold a phone to a sticker can play what
  that sticker is bound to. Tags are not authenticated, and for a box of cards
  in a playroom that is the correct tradeoff.
- **The joke book itself.** Forty jokes written by a person. If one is wrong for
  your child, edit `jokes.json`.
