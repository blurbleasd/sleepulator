# The glance: more time and volume

**Status:** design brief, confirmed by the user on 2026-11-29. Built: the 15-minute Play (2026-12-23,
"As built" below; not yet on a phone). Not built: the glance's own controls, which come after
Tonight step 1 (`docs/designs/TONIGHT-ROWS-AND-SHEET.md`), which supplies the two pinned faders and
the time-left wording. Amended 2026-12-03: one Play after the timer has ended gives 15 more
minutes, from anywhere ("After the timer has ended", below).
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
| The timer has ended (it stopped the sound, or ran out while paused) | "Sounds off" and "15 more min"; no faders |
| Stopped any other way | "Sounds off" only, as today |

**"15 more min"** plays the last mix again from where it stopped and fades out after 15 minutes.
It doesn't change the length the ring remembers.

## After the timer has ended: one Play, 15 more minutes

Decided by the user on 2026-12-03. Most nights their earbuds fall out and pause the sound before
the timer ends, and at 3 a.m. the phone is locked. So what they reach for is Play on the lock
screen or the earbuds, not the glance.

- Once the night's timer has ended, the next Play before 05:00 starts a 15-minute timer instead
  of the ring's length. That holds wherever the Play comes from: the glance's "15 more min", the
  orb, the lock screen, the earbuds, Siri or the widget.
- "Ended" means the timer ran out. Either it stopped the sound itself (the fade, then
  `fireTerminalStop`), or its deadline passed while the sound was paused (the earbuds out, the
  app asleep). A stop by a person, or a switch to All night, doesn't count.
- One press does it. Today the first Play after a deadline that passed while paused does one of
  two things, depending on which gets there first: it plays for a moment and stops (the overdue
  tick, `overdueAfter` in `SleepTimerService.handleTick`), or it starts a fresh night at the
  ring's length. The old timer has to be closed first, ended at its deadline as now, before the
  Play counts.
- Play does what it does today: the bed, and the podcast if it was playing. Only the timer's
  length changes.
- The 15 minutes fade out and stop. No ambient tail follows them.
- Another Play after those 15 minutes, still before 05:00, gives 15 more again.
- From 05:00, Play starts the ring's length, as today. 05:00 is where the morning read-back
  divides last night from today.
- The ring's length is never written (`nightLengthMinutes`), so the next night starts at it.
- In the night journal it is another session of the same night.
- A Play before the deadline resumes the running timer, as today. For example: the earbuds come
  out at 01:00, the timer is due at 02:00, and Play comes at 01:30.

**As built (2026-12-23, branch `claude/fifteen-more-minutes`, after the timer-card fix merged):**

- The timer must also have run out at night (18:00 to 05:00, the morning read-back's hours).
  Otherwise an afternoon nap's timer would cut that evening's bedtime Play to 15 minutes. A timer
  that runs out between 18:00 and bedtime still does; turning the ring or picking a length on the
  timer sheet clears it.
- The run-out is kept across a relaunch (`sleepTimerRanOutAt`), since iOS may end the silent app.
  A pause whose app iOS ends before the deadline still loses its timer, as before.
- A call that ends after the deadline brings nothing back and starts no 15 minutes: nobody pressed
  Play. (The sound used to return for a moment, until the first tick stopped it.)
- At rest, Home's line reads "15m" while that is what Play gives. The ring stays at its length.
- Play on the lock screen or the earbuds resumed the podcast only, and did nothing on a night with
  none. Since 2026-12-24 (`claude/lock-screen-play-mix`, on the phone since that evening, untested there) it also brings back the
  bed the timer stopped, or a pause had silenced before the deadline, while a Play gets the 15
  minutes. Before the deadline and from 05:00 it is the podcast alone, as before. With no episode
  loaded the bed comes back if iOS sends the press (the app publishes no Now Playing then). In a new
  run of the app it plays Last Night.
- Starting the podcast while the ambient tail eases out counts as a Play after the timer (added
  later the same day): 15 minutes at full level, or the ring's length by day. It used to cancel the
  timer and run untimed.
- The usual fade is 10 minutes, so of the 15 the first 5 are at full level.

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

- After the timer has stopped, the card is gone, so "15 more min" needs an unlock. Since
  2026-12-03 this is partly covered: Play on the lock screen or the earbuds gives the 15 minutes
  (above), as long as iOS still shows the app's play controls. How long iOS keeps them after the
  stop is to be checked on the phone.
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
| Nothing for "15 more min". A Play from rest always starts the ring's length (`AudioEngine.noteSessionEdge`, `SessionGuards.timerOnPlay`). | One pure rule in `SessionGuards` gives the length a Play from rest starts: 15 min if the last timer ran out (its own stop, or its deadline passed while paused), no person stopped it since and no 05:00 has passed since; otherwise the ring's length. The glance's "15 more min" is a Play through that rule. The overdue path closes the old timer before the Play's session edge, so one press plays. No ambient tail for a 15-minute timer. Nothing writes `nightLengthMinutes`. |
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
- Unit tests for the 15-minute Play:
  - after the timer's own stop, and after a deadline that passed while paused;
  - not after a stop by a person;
  - before and after 05:00;
  - a second 15 after the first;
  - the ring's length unchanged;
  - no tail;
  - the overdue path, where one Play plays and isn't stopped.
- `NightVeilUITests`: with the longer glance (`-veilGlanceSeconds`), the controls appear, a control
  touch doesn't wake, a tap elsewhere does. A tap that matters checks its effect and goes round
  again.
- On the iPhone, bedside (a new `TESTING.md` section):
  - how bright the controls are in a dark room, against the ember and the line;
  - "+15 min" with more than 10 minutes left, and during the fade, where the sound must come back
    gently and not jump;
  - "15 more min" after a stop: the mix resumes, fades out after 15 minutes and stops with the
    screen locked; the ring's length is unchanged the next night;
  - the earbud night: pause (or take the earbuds out), leave the phone locked past the timer's
    end, then press Play once on the lock screen or the earbuds. The sound comes back and fades
    out 15 minutes later. Also note how long the lock screen keeps the app's play controls after
    a stop;
  - dragging each fader half-asleep; a stray tap on a fader does nothing;
  - the glance fading 6 seconds after the last touch;
  - Voice Control: "Tap Wake" still wakes; the controls answer to their names.
- Update `CLAUDE.md` when it lands: the night veil's rules, the Home file list, and "The sleep
  timer starts from the night ring" (the 15-minute exception).

## Open

- Which screen the user reaches at 3 a.m., and with it the two lock-screen ideas above.
- Whether both faders earn their light, or one would do. The user confirmed both; revisit after
  real nights.
