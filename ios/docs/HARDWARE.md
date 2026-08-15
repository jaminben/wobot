# Tags and cards

## RFID vs NFC

The request was for RFID. An iPhone cannot read RFID, and this is worth being
precise about because the two words get used interchangeably in product
listings.

| | Frequency | iPhone support |
|---|---|---|
| LF RFID (door fobs, hotel keys, pet chips) | 125 kHz | **None.** No API, no hardware path. |
| HF NFC (NTAG, MIFARE, contactless cards) | 13.56 MHz | Yes, via Core NFC. |

NFC is a subset of the 13.56 MHz RFID family, which is where the confusion comes
from. If a listing says "RFID" and quotes 125 kHz, it will not work with any
iPhone app. If it says 13.56 MHz and NTAG or NDEF, it will.

## What to buy

**NTAG215 stickers or cards.** 504 bytes of user memory — far more than the
~60 this app writes, and the most widely compatible option.

- NTAG213 (144 bytes) also works and is cheaper.
- NTAG216 (888 bytes) works and is unnecessary.
- MIFARE Classic 1K works only by hardware UID — iOS won't read its NDEF data.
  The app handles this automatically, but those cards need the app open.

Practical notes from the shape of the thing:

- **Laminated cards beat stickers** for something a four-year-old handles daily.
- **Avoid anything metal-backed** unless it's explicitly "on-metal" rated.
- **25 mm or larger.** Small tags need more precise placement than a small child
  can manage.
- **Printable PVC cards** let you put a picture of the thing on the card, which
  matters a lot when the user can't read.

## Where to tap

The NFC antenna is at the **top edge of the back**, near the cameras. Hold the
card flat against that area for a beat. Cases are usually fine; thick wallet
cases and metal cases are not.

## Setting up a card

Settings → Cards → **Add a new card**, then hold the sticker to the phone.

The app tries to write `tagtunes://tag/<uuid>` to the tag. If that succeeds, the
card works even when the app is closed: tapping it raises an iOS notification,
and tapping that opens TagTunes and starts playback.

If the tag is locked, undersized, or not NDEF-capable, the app falls back to the
factory UID and says so. Those cards work identically — they just need the app
to be open first.

## Locking a card

Nothing here writes a permanent lock. If you want a card to be tamper-proof, use
a third-party NFC tool to set the NTAG's static lock bits *after* TagTunes has
written to it. That is irreversible: a locked tag can never be re-pointed at a
different song.

## Reusing a card

Set it up again from Settings and pick a different action. The identifier stays
the same; only the binding changes. Deleting a card in Settings removes the
binding but leaves the sticker's data intact — scanning it afterwards is treated
as a brand-new card.
