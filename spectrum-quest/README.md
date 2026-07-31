# 🌈 Spectrum Quest

A game that mixes **color, math, and the physics of waves** — light, sound, and
radiation. Climb the electromagnetic spectrum one band at a time: each band is a
"world" tied to a math skill, starting at counting photons (age 5) and ending at
integrating sine waves (age 45, or a precocious 12).

**Zero dependencies. One file. Just open it:**

```
open spectrum-quest/index.html      # or double-click it in any browser
```

## How progression works

You only advance when you've **mastered** the current band: correct answers fill
a mastery meter (streaks fill it faster), wrong answers drain it. Hit 100% and
the next region of the spectrum unlocks. Within each band, questions get harder
in three tiers as your meter climbs — so it's gentle when you arrive and spicy
before you leave. Progress autosaves to `localStorage`, so it's easy to jump
back in any time.

## The climb

| Band | Region | Math skill | You learn |
|---|---|---|---|
| 🌈 Rainbow Valley | Visible light | Addition | Photons, additive color mixing (R+G=Y!) |
| 📏 Nanometer Canyon | Visible light, measured | Subtraction | Wavelengths in nm, amplitude |
| 🎵 Octave Ocean | Sound | Multiplication | Frequency (Hz), octaves = ×2 — **with real audio** |
| 🔥 Infrared Falls | Infrared | Division | wavelength = speed ÷ frequency |
| 📡 Microwave Mesa | Microwaves | Powers of ten | Unit ladders (MHz→GHz), exponent rules |
| 📻 Radio Ridge | Radio | Algebra | c = λ·f, the λ = 300/f(MHz) trick, antennas |
| 🩻 X-ray Peaks | X-rays | Derivatives | d/dt sin(kt), why frequency = energy |
| ☢️ Gamma Summit | Gamma rays | Integrals | Area under waves, energy delivered |

## Fun bits

- Every band themes the ambient **wave animation** — the waves literally get
  shorter as you climb the spectrum.
- Sound questions have a 🔊 button that **plays the actual frequencies** (Web
  Audio), so you can *hear* that an octave is a doubling.
- Color questions use real additive mixing, confetti physics on correct answers,
  and every answer — right or wrong — comes with a one-line "why" that sneaks in
  real physics (why AM radio bends around hills, why the microwave door mesh
  works, why gamma rays out-punch radio waves).
