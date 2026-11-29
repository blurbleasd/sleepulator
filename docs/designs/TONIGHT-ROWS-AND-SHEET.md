# Tonight: three rows and one sheet

**Status:** design brief, confirmed by the user on 2026-11-29. Nothing is built.
**Source:** the whole-app critique of 2026-11-29 (26/40), first priority issue: "one night, three
apps". Product record: `PRODUCT.md`.

## Why

A night is one thing ("Brown + Deep, this episode, 45 minutes"), but the app has no single place to
see or set it. The sound bed, the podcast and the timer are separate systems:

- With an episode loaded, Sleep Home has two play buttons (the orb and the mini-player's).
- There are four volumes; two look the same and carry no label.
- "When it stops" has six ways in: the ring, the line under the orb, the orb's long-press, the timer
  sheet, the player's own copy of that sheet, and "+15m".
- The line "Resume · Brown · All night ›" names the sound but opens only the timer.

The user's typical night (their answer, 2026-11-29): they change all three before pressing play,
the episode, the sounds and the length. On the sounds, in their words: "i tend to have to adjust
the mix depending on that particular episode's volume". So the nightly adjustment is the podcast's
level against the sounds.

## Decisions the user made (2026-11-29)

1. Design "Tonight" first: three rows under the orb and one sheet.
2. Keep the three tabs for now. (Docking the mini-player to the tab bar and giving the first tab
   one fixed name are a later step, not this work.)
3. The sheet is one sheet with three pages (Sounds, Listening, Ends), not one long scroll and not
   three separate sheets.
4. The Now Playing sheet folds in as the Listening page, built as a second step.
5. Sleep only. Focus's screens stay as they are, apart from the Sleep/Focus switch moving to a
   corner of Home.
6. The glance gets "Pause" and "+15m" in a separate, later step. This work does not change the
   glance or the veil.

Stated to the user and not objected to: the ring stays the hands-on way to set the length;
Backdrop moves to Settings ▸ Display; the Breathing exercise moves to Settings ▸ Sleep.

## What success looks like

- **One sentence, always visible.** Home says the whole night in three lines.
- **One tap to any part.** Each line opens the sheet on the page that sets it.
- **One transport on Home.** The orb starts and pauses the whole night.
- **The balance is one tap away.** "Podcast volume" is on both the Sounds and Listening pages, and
  "Overall volume" is pinned at the bottom of every page.

## The design

### Home (Sleep)

```
┌──────────────────────────────┐
│ (moon)                       │   corner mode switch, top left
│                              │
│           ╭──────╮           │
│          │   ▶    │          │   ring + orb, centre a little above the middle
│           ╰──────╯           │
│   Last night · 7 h 20 min    │   morning line / first-run card / tip card band
│ ──────────────────────────── │
│ Sounds          Brown + Deep ›│
│ ──────────────────────────── │
│ Listening  Sleep With Me · 58 min ›│
│ ──────────────────────────── │
│ Ends               All night ›│
│                              │
│   [ Home | Podcasts | Settings ]   tab bar, unchanged
└──────────────────────────────┘
```

- The ring and orb stay as the centre. The ring stays the direct way to set the length.
- Three rows sit under them, above the tab bar, in thumb reach: **Sounds**, **Listening**,
  **Ends**. Each is a full-width tap target (48 pt or more) with a dim label and its value in
  cream, separated by hairlines. Plain rows: no glass cards, no capsules.
- The rows replace: the "Build mix" button, the night line ("Resume · Brown · All night ›"), the
  layer line, the orb's long-press menu, and the mini-player on Sleep Home.
- The morning line keeps its rule (at rest, mornings only) and sits between the ring and the rows.
  The first-run card and the tip card use the same band.
- The Sleep/Focus switch becomes a small moon button in the top-left corner (44 pt target). It
  keeps today's confirm when a session is live. Focus Home shows the same corner button and is
  otherwise unchanged.
- While playing, the rows stay as the status and fade with the rest of Home after 3 seconds, as
  the controls do today.

### The Tonight sheet

```
        ( ring + orb, shrunk and lifted, whole, still tappable )
┌──────────────────────────────┐
│ [Sounds] Listening  Ends   ✕ │   header: three-part page control + close mark
│                              │
│   …the page…                 │
│                              │
│ ──────────────────────────── │
│ Overall volume  ●──────────  │   pinned on every page
└──────────────────────────────┘
```

- One sheet, three pages. Tapping a row on Home lands on its page; tapping the header moves
  between pages. No sideways swipe between pages: it would fight the faders.
- Half height and full height, as today's sheets. Over Home at half height the scene stays live
  and the orb stays tappable (today's `presentationBackgroundInteraction` behaviour).
- With the sheet at half height over Home, the ring and orb shrink and lift so they sit whole
  above it. Today both half-sheets cover the lower third of the orb.
- It closes by a swipe or the mark at the top right, like every sheet.
- "Overall volume" (today's unlabelled master fader, with its mute button) is pinned at the bottom
  of every page, with its label.

### Sounds page

Top to bottom:

1. Saved mixes as chips, with "Save" at the end (shown when a sound is on). Rename and delete stay
   on long-press.
2. "Podcast volume" (only with an episode loaded). A fader only, no switch: starting and pausing
   the podcast belongs to the Listening page.
3. The noise row, titled with its current sound ("Brown"), with its switch and fader. Its choices
   open whether the row is on or off; picking one turns the row on.
4. "Add sound", as today (extra layers, only while the noise row is on).
5. The binaural row, titled with its pick ("Deep") and a small "binaural beat" tag, with its switch
   and fader. Same rule for its choices.

Not on this page: Breathing, Backdrop, anything that isn't a sound or a level.

### Listening page

- Today's Now Playing, re-hosted: title and show, scrubber, skip and play, podcast volume, Up
  Next, and the undo for long scrubs and queue removals.
- At half height it is the compact player (small artwork, title, scrubber, transport, volume). At
  full height it adds the 150 pt artwork and the whole queue.
- With nothing loaded it shows the Podcasts tab's Tonight picks (Resume, "Back 5 min", Next) and
  "Browse podcasts", which closes the sheet and opens the Podcasts tab. With an empty library:
  "Add a podcast".
- Speed moves into a quieter menu.
- The player's "Timer ends in…" line becomes a jump to the Ends page. The player's own copy of the
  timer sheet goes away.

### Ends page

- Today's timer sheet without its title: the large value, the one line saying what will happen,
  the choices, the fader and the single commit button.
- Choices: All night, 15, 30, 45, 60, and "After this episode" when an episode is playing (today's
  "Stop after this episode", same rule for when it's offered).
- The "sounds carry on after the podcast" choice stays, with today's rule for when it shows.
- "+15 min" shows whenever a timer is running, not only in the last two minutes.
- The commit button never reads "Done". With nothing to change it isn't shown.
- During the final fade the ring stays locked; this page says why, with "+15 min" beside it.

## What each row can say

| Row | Values |
|---|---|
| Sounds | "Off" · "Brown" · "Brown + Deep" · beyond two names, "Brown + Rain + 2 more" |
| Listening | "Add a podcast" (empty library) · "Choose an episode" · "Up next: title" · "Show · 58 min left" · "Paused" · "Loading…" · "Couldn't play" · "Live" |
| Ends | "All night" · "45 min" (set, at rest) · "38 min left" · "With the episode" · "Sounds easing out" |

- At rest the rows say what Play would start (the last mix, as "Resume · …" does today).
- First night: Sounds shows the starter mix, Listening says "Add a podcast", Ends says "All night".
- One phrase for time left everywhere: "38 min left" replaces Home's "38m left" and the player's
  "Timer ends in 38 min". The glance uses the same words.
- VoiceOver: each row is one button, for example "Sounds, Brown and Deep. Opens tonight's sounds."

## Layout rules

- Nothing on Home or in the sheet is set below 15 pt.
- Large text: each row stacks its label over its value. If the screen runs out of room, the ring
  shrinks first and then the rows scroll. Don't cap the text size to make it fit.
- Nothing brighter than the palette's cream text. No solid amber slabs. Every switch uses
  `pal.controlTint`.
- The page control in the header: the system segmented control if it can be kept within the
  2 a.m. rule, otherwise the app's own (built like `ModeSwitcher`). Labels 15 pt or more.

## Built in two steps

**Step 1: rows, corner switch, Sounds and Ends.**
- Home's three rows and the corner mode switch.
- The sheet with the Sounds and Ends pages and the pinned "Overall volume".
- The Listening row opens today's Now Playing sheet (or the Podcasts tab when nothing is loaded).
  The header's "Listening" does the same.
- Sleep Home no longer shows the mini-player (the Listening row replaces it). Focus Home and the
  other tabs keep it.
- Backdrop moves to Settings ▸ Display; the Breathing exercise moves to Settings ▸ Sleep.
- "+15m" on Home (`BumpTimerButton`) stays until the glance has its own "+15m", so the
  last-two-minutes rescue is never missing in between.

**Step 2: the Listening page.**
- Now Playing's content becomes the Listening page.
- The sheet is owned at the app's top level (`ContentView`), so the mini-player on other tabs opens
  Tonight on Listening at full height.
- The player's nested timer sheet is removed.

## Code map (as of main at a6743f0; check before relying on it)

| Today | Becomes |
|---|---|
| `HomeView.buildMixButton`, `NightLine` (`Home/NightRing.swift`), `LayerPills`, the orb's `.contextMenu` | The three rows. New leaf views; the Ends row observes `SleepTimerService`, the Listening row observes `playbackProgress`, so `HomeView` and its Metal backdrop don't re-render each second (see `HomeView`'s note on `mixStore`). |
| `ModeSwitcher` at the top of Home | A corner button. `requestMode`, `askModeSwitch` and the alert stay. Still gated by `AppConfig.focusModeEnabled`. |
| `MixDrawer` (Sleep) | The Sounds page, reusing `MixPanel`, `WarmMixerRow`, `SavedMixesList`. `HomeBottomBar` becomes the pinned "Overall volume". Focus keeps `MixDrawer`. |
| `TimerSelectionSheet` | The Ends page's content. `SessionGuards.timerCommitTitle` loses its "Done" case. |
| `SceneSelector` in the drawer | Settings ▸ Display, beside "Moving scenes". |
| "Breathing exercise" in the drawer | Settings ▸ Sleep, beside "Start with a minute of breathing". |
| `ContentView.miniPlayerShownOnHome` | Focus only (Sleep Home never shows the bar). |
| `NowPlayingSheet`, `ContentView.showNowPlaying` (step 2) | The Listening page; the sheet's presentation moves to `ContentView`. Update `mayDim(onBedsideScreen:)`, `SessionGuards.veilTimeout` (`.closeNowPlaying`), `HomeView.nowPlayingPresented` and `presentingFromHome`. |
| `NowPlayingSheet`'s `.sheet` for timer options (step 2) | Removed; `PlayerNightLine` jumps to the Ends page. |
| `NightLine.timerText`, `VeilGlance`'s text | One pure rule for the three rows' words (new, in `Views/Home/`, unit-tested), read by the rows, the glance and the player. |

## Rules that must still hold

From `CLAUDE.md`; none of them change here.

- A Sleep session starting from rest starts the timer at the ring's length
  (`AudioEngine.noteSessionEdge`). The Ends page's commit sets the ring, as the timer sheet does.
- Now playing is `AudioEngine.loadedEpisode`, never the queue head. Player views resolve through
  `NowPlayingState`.
- The Listening page's Resume, "Back 5 min" and Next use the same calls the Podcasts tab's Tonight
  shelf uses (`AudioEngine.resumeEpisode`), so a manual start cancels the ambient tail.
- "After this episode" is offered and started only while the episode plays.
- Home's confirms can't present over a sheet: close the sheet, then ask (`presentAfterMix`).
- A sheet up makes the veil wait; an idle player sheet closes so the veil can drop. In step 2 that
  rule moves to the Tonight sheet.
- Hidden means not rendered. Mini-player clearance is measured, not guessed.
- No `Done` / `Cancel` / `Close` words on sheets; night confirms are alerts with no red.
- Keep high-frequency values out of `@Published`.

## Tests and the phone pass

- `HomeLayoutUITests` looks for "Build mix" on Sleep Home, the mini-player's clearance on Sleep
  Home and the tip card's band. These need rewriting for the rows. Focus's checks stay.
- `NightVeilUITests` and the unit tests that pin the night line's words, the glance's words and
  `timerCommitTitle` change with the wording.
- The new row-wording rule gets its own unit tests, including the spoken forms.
- On the iPhone (a new `TESTING.md` section): the rows at rest and playing; the sheet over Home
  with the orb whole and tappable; each page at half and full height; the veil dropping over an
  idle sheet; a timer set from the Ends page fading and stopping with the screen locked;
  lock-screen and AirPods controls unchanged. Step 2 adds: the sheet opened from the mini-player
  on Podcasts and Settings.
- Update `CLAUDE.md` (Layout, UI conventions, the timer section) when each step lands.

## Not in this work

- The glance's "Pause" and "+15m" (next step; needs a bedside pass).
- Tinting large titles, switch knobs and idle tab icons into the palette.
- Docking the mini-player to the tab bar on iOS 26, and one fixed name for the first tab.
- Focus's screens.
- The wording drift found by the critique, beyond the time-left phrase above.

## Open

- The first-run card's wording, once the rows exist (the user's call).
- Matching episodes' loudness automatically would remove the nightly rebalance. Revisit after a
  week with "Soften loud moments". This is an audio change and would need its own phone pass.
- Build from the branch the phone runs (PR #54, `claude/build-stability-check-43869e`, Focus on
  and the leveler in), or from main once that has merged. This brief was written against the older
  main at a6743f0.
