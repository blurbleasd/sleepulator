# The glance: more time and volume

**Status:** design brief, confirmed by the user on 2026-11-29. Nothing is built. It comes after
Tonight step 1 (`docs/designs/TONIGHT-ROWS-AND-SHEET.md`), which supplies the two pinned faders and
the time-left wording.
**Source:** the whole-app critique of 2026-11-29, second priority issue: the dark states are the
least designed. Product record: `PRODUCT.md`.

## Why

The glance is what the first tap on the black night screen shows: the ember and the time left.
Today it only informs. To act, a second tap wakes the full controls, and the one rescue for
"still awake" ("+15m") appears only in the last two minutes, on a Home whose controls have already
faded.

The user's answers (2026-11-29):

- At 3 a.m. they want **more time** or **a different volume**. They did not pick "stop the sound"
  or "see the time".
- If the timer has already stopped the sound and they're still awake, one tap should offer
  **15 more minutes**.
- They gave no preference on whether the phone shows the lock screen or the app's black screen at
  that hour.

An earlier pick the same day, "Pause and +15m", is superseded by these answers: the glance gets no
Pause. Pausing stays as today (a second tap wakes the controls, then the orb).

## The design

On black, top to bottom, each in a fixed place:

```
┌────────────────────────┐   ┌────────────────────────┐   ┌────────────────────────┐
│                        │   │                        │   │                        │
│        ╭ ember ╮       │   │                        │   │                        │
│        ╰───────╯       │   │                        │   │                        │
│       8 min left       │   │       All night        │   │       Sounds off       │
│      ( +15 min )       │   │                        │   │    ( 15 more min )     │
│                        │   │                        │   │                        │
│ Podcast volume         │   │                        │   │                        │
│ ●───────               │   │ Overall volume         │   │                        │
│ Overall volume         │   │ ●───────────           │   │                        │
│ ●───────────           │   │                        │   │                        │
└────────────────────────┘   └────────────────────────┘   └────────────────────────┘
 timer running, podcast       All night, sounds only       the timer stopped the sound
```

- **The ember and the time-left line** stay as they are, in the ring's place.
- **"+15 min"** sits under the line whenever a fixed-length timer is counting down, not only
  during the fade. It adds 15 minutes; if the sound had started fading, it comes back up.
- **Two dim faders in thumb reach:** "Podcast volume" (only while an episode plays) above "Overall
  volume". The same pair, in the same order, as the bottom of every Tonight page.
- **Nothing moves.** Each control has a fixed place, and its slot stays empty when it doesn't
  apply.

| Case | The glance shows |
|---|---|
| Timer running | Ember, "38 min left", "+15 min", the faders |
| All night | "All night" and the faders; nothing to extend |
| Ends with the episode | "Ends with the episode" and the faders; no "+15 min" |
| Sounds easing out after the podcast | "Sounds easing out" and the faders; no "+15 min" |
| The timer has stopped the sound | "Sounds off" and "15 more min"; no faders |
| Stopped any other way | "Sounds off" only, as today |

**"15 more min"** plays the last mix again from where it stopped and fades out after 15 minutes.
It doesn't change the length the ring remembers.

## How taps work

- **First tap anywhere:** the glance, as today.
- **For the first 0.8 seconds** the controls ignore touches, so the reach that opened the glance
  can't also press something. (Today's rule for the second tap, applied to the controls.)
- **Touching a control** acts and keeps the glance up for another 6 seconds. It never wakes the
  full controls. While a finger is down on a fader the glance doesn't fade.
- **Faders move by dragging only.** A stray tap on one does nothing and doesn't wake.
- **A tap anywhere else** while the glance shows wakes the controls, as today.
- **VoiceOver and Switch Control** still wake in one tap and never see the glance.

## Look

- Colour follows the rule the user adopted on 2026-12-01 (amber means on, never merely tappable):
  the ember arc and the faders' filled parts are the only amber; "+15 min" and "15 more min" are
  outlined and lettered in the dim text colour.
- Everything is dim on true black. The starting point: labels and the button's text at the
  time-left line's level, the button as a hairline outline with no fill, the faders' tracks and
  thumbs dimmer than in the Tonight sheet. The real levels are set on the phone in a dark room.
- Each fader's drag strip is 44 pt tall (the app's fader is 28 pt elsewhere). The button's target
  is 56 pt tall.
- No clock, no pause, no title, nothing else.

## What goes away

Home's "Still awake? +15m" (`BumpTimerButton`), once this ships. The glance and the Ends page
cover it.

## What this doesn't solve

The app never asks iOS to keep the screen on (`isIdleTimerDisabled` is set nowhere). With Auto-Lock
on, the phone locks itself, and at 3 a.m. the lock screen comes first. There, the sleep-timer card
already has "+15m" and "Stop audio" while a timer runs, and the side buttons change the overall
volume. Two gaps remain on a locked phone:

- After the timer has stopped, the card is gone, so "15 more min" needs an unlock.
- Podcast volume can't be changed without unlocking.

Two ways to close them, neither in this brief:

- Keep the lock-screen card for a while after the stop, with "15 more min" on it.
- A setting that keeps the screen on but black while Sleep plays, so the glance is always one tap
  away. This leaves the phone unlocked all night.

Open until the user knows which screen they usually reach at that hour.

## Code map (as of main at a6743f0; check before relying on it)

| Today | Becomes |
|---|---|
| `VeilGlance` (private, in `ContentView.swift`): the ember and a line, `.allowsHitTesting(false)`, hidden from accessibility | The same, plus the button and the faders, which take touches. |
| `ContentView.veilTapped()`, `showGlance()`, `SessionGuards.veilTap` (`.glance` / `.wake` / `.ignore`) | Unchanged for taps on the black. A control touch restarts the hold (the work item `showGlance` schedules) and honours `SessionGuards.glanceSettle` (0.8 s). |
| `SessionGuards.glanceHold` (6 s), `glanceFade` (2 s) | Unchanged; a unit test pins them. |
| No rule for what the glance offers | One pure rule (in `SessionGuards` or beside it, unit-tested): from the timer's state, whether anything plays, whether an episode plays and how the sound last stopped, which of "+15 min", "15 more min" and each fader shows. |
| `SleepTimerService.bumpTimer()` | Called by "+15 min". Already limited to a fixed-length timer outside the tail, and already brings the level back when more than 10 minutes remain. |
| Nothing for "15 more min" | A new engine call: start a 15-minute timer, then resume the last mix, in that order, so the session-start rule (`AudioEngine.noteSessionEdge`, never while a countdown runs) keeps the 15 and not the ring's length. It must not write `nightLengthMinutes`. Offered only when the timer's own stop (`fireTerminalStop`) was the last thing that stopped the sound. |
| `VolumeBar` | Reused for both faders, bound to `audio.podVolume` and `audio.masterVolume`, drag only (`tapToSet` off), with a taller strip. |
| `BumpTimerButton` on Home | Removed. |

## Rules that must still hold

From `CLAUDE.md`.

- The veil's tap rules live in `SessionGuards`: change them there, not in view code.
- The night never brightens at a timer boundary. A bump eases the night's visuals back, as today.
- A failure is not a finish, and the night journal only observes: "15 more min" is one more
  session of the same night, not a new night.
- The timer's fade and stop are device-specific. "+15 min" during a fade and "15 more min" after a
  stop touch the timer, so neither counts as working until it has held on a real iPhone, screen
  locked, over a full run.
- Under the veil only the veil answers "Wake" for Voice Control. The new controls get their own
  names ("Add 15 minutes", "Podcast volume", "Overall volume") while the glance shows.
- No log call and no allocation on the audio threads; the faders write the same values the Tonight
  sheet's faders write.

## Tests and the phone pass

- Unit tests for the new rule (every row of the table above), for the 0.8-second guard on the
  controls, and for the hold restarting on a touch.
- `NightVeilUITests`: with the longer glance (`-veilGlanceSeconds`), the controls appear, a control
  touch doesn't wake, a tap elsewhere does. A tap that matters checks its effect and goes round
  again.
- On the iPhone, bedside (a new `TESTING.md` section):
  - how bright the controls are in a dark room, against the ember and the line;
  - "+15 min" with more than 10 minutes left, and during the fade, where the sound must come back
    gently and not jump;
  - "15 more min" after a stop: the mix resumes, fades out after 15 minutes and stops with the
    screen locked; the ring's length is unchanged the next night;
  - dragging each fader half-asleep; a stray tap on a fader does nothing;
  - the glance fading 6 seconds after the last touch;
  - Voice Control: "Tap Wake" still wakes; the controls answer to their names.
- Update `CLAUDE.md` (the night veil's rules, the Home file list) when it lands.

## Open

- Which screen the user reaches at 3 a.m., and with it the two lock-screen ideas above.
- Whether both faders earn their light, or one would do. The user confirmed both; revisit after
  real nights.
