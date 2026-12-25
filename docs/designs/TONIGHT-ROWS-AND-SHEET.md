# Tonight: three rows and one sheet

**Status:** design brief, confirmed by the user on 2026-11-29, with a second round of decisions the
same day (below). Step 1 built 2026-12-03 on main after PR #55 (local commits on
`claude/hungry-almeida-a30d17`, not pushed), on the phone since that day. Step 2 built 2026-12-22 on
top of it (local commits on `claude/tonight-listening-page`, pushed 2026-12-23), on the phone since
2026-12-22 (TESTING.md §AF owed). See the two "As built" sections.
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

The user's typical night (their answers, 2026-11-29):

- They change all three before pressing play: the episode, the sounds and the length.
- On the sounds, in their words: "i tend to have to adjust the mix depending on that particular
  episode's volume". The nightly adjustment is the podcast's level against the sounds.
- They use saved mixes most nights.
- They choose the episode in four ways: carrying on from last night, the next or newest one,
  browsing a show's recent episodes, and from the queue.
- They rarely pause or skip the podcast on its own.

## Decisions the user made (2026-11-29)

First round:

1. Design "Tonight" first: three rows under the orb and one sheet.
2. Keep the three tabs for now. (Docking the mini-player to the tab bar and giving the first tab
   one fixed name are a later step, not this work.)
3. The sheet is one sheet with three pages (Sounds, Listening, Ends), not one long scroll and not
   three separate sheets.
4. The Now Playing sheet folds in as the Listening page, built as a second step.
5. Sleep only. Focus's screens stay as they are, apart from the Sleep/Focus switch moving to a
   corner of Home.
6. The glance changes in a separate, later step. This work does not change the glance or the
   veil. (The first pick was "Pause and +15m"; the user's later answers made it "+15 min" and
   volume, with no Pause: `docs/designs/GLANCE-MORE-TIME-AND-VOLUME.md`.)

Second round:

7. Pausing or skipping the podcast on its own may take two taps from Home (the Listening row, then
   the control). Home has one play button.
8. The Listening row names the episode by its title, cut short at the end. The show's name is on
   the Listening page.
9. The Listening page must serve all four ways of choosing an episode without leaving the sheet.
10. Saved mixes stay at the top of the Sounds page. "Podcast volume" is pinned with "Overall
    volume" at the bottom of every page.
11. Build it behind a switch in the code, so the old Sleep Home is one line away. Delete the old
    path once the new one has held for a week of nights.
12. Build after PR #54 has merged, from main. One change at a time on the phone.
13. Step 1 goes on the phone and is lived with before step 2 is built.

Third round (2026-12-01):

14. One typeface: everything the app draws uses the rounded face. Text the system draws (alerts,
    tab labels, menus, search fields) stays as the system sets it.
15. Smallest text on night screens: 15 pt for anything acted on or checked at a glance; 13 pt
    allowed for explanatory notes; nothing at 11 or 12 pt.
16. The first-run card reads "This is tonight" (words below).
17. The ring's look: tick marks with an ember arc (see "The ring").
18. Colour: amber means on. It marks what is playing, switched on, chosen, running or needing
    attention, and never marks something as merely tappable (see "Layout rules"). The hue itself
    stays; red and a plum-and-rose palette were looked at and passed over.

From a generated picture of the new Home the same day, stated to the user and not objected to: the
rows sit lower, just above the tab bar; the corner mode button is as quiet as a sheet's close mark.

Stated to the user and not objected to:

- The ring stays the hands-on way to set the length. Its track and handle get stronger; how much is
  judged on the phone at night.
- Backdrop moves to Settings ▸ Display. The Breathing exercise moves to Settings ▸ Sleep.
- The corner mode switch opens a two-item menu (Sleep, Focus) and doesn't flip on a tap.
- The shrunk ring above the sheet only shows the length; setting it there is the Ends page's job.

## What success looks like

- **One sentence, always visible.** Home says the whole night in three lines.
- **One tap to any part.** Each line opens the sheet on the page that sets it.
- **One transport on Home.** The orb starts and pauses the whole night.
- **The balance is one tap away, in thumb reach.** "Podcast volume" and "Overall volume" are pinned
  at the bottom of every page.
- **Tonight's episode is chosen without leaving the sheet.**

## The design

### Home (Sleep)

```
┌──────────────────────────────────┐
│ (moon)                           │   corner mode switch, top left
│                                  │
│            ╭──────╮              │
│           │   ▶    │             │   ring + orb, centre a little above the middle
│            ╰──────╯              │
│    Last night · 7 h 20 min       │   morning line / first-run card / tip card band
│ ──────────────────────────────── │
│ Sounds              Brown + Deep ›│
│ ──────────────────────────────── │
│ Listening  Ship in a Bottle… · 58 min left ›│
│ ──────────────────────────────── │
│ Ends                   All night ›│
│                                  │
│    [ Home | Podcasts | Settings ]    tab bar, unchanged
└──────────────────────────────────┘
```

- The ring and orb stay as the centre. The ring stays the direct way to set the length, with a
  new look: tick marks and an ember arc (see "The ring" below).
- Three rows sit under them, above the tab bar, in thumb reach: **Sounds**, **Listening**,
  **Ends**. Each is a full-width tap target (48 pt or more) with a dim label and its value in
  cream, separated by hairlines. Plain rows: no glass cards, no capsules. They are anchored to the
  bottom, about 24 pt above the tab bar, so the space between the ring and the rows is what's left
  over: at least 100 pt on a standard phone, for the morning line and the cards.
- The rows replace: the "Build mix" button, the night line ("Resume · Brown · All night ›"), the
  layer line, the orb's long-press menu, and the mini-player on Sleep Home.
- The morning line keeps its rule (at rest, mornings only) and sits between the ring and the rows.
  The first-run card and the tip card use the same band.
- The Sleep/Focus switch becomes a small moon button in the top-left corner (44 pt target). It
  is as quiet as a sheet's close mark: a dim glyph on a faint disc, with no amber fill. It
  opens a two-item menu, Sleep and Focus, with the current one marked: a lone moon doesn't say
  whether it means "you're in Sleep" or "go to Sleep". Choosing the other mode keeps today's
  confirm when a session is live. Focus Home shows the same corner button and is otherwise
  unchanged.
- While playing, the rows stay as the status and fade with the rest of Home after 3 seconds, as
  the controls do today.

### The ring

Chosen by the user on 2026-12-01 from a sheet of nine generated variations: the tick marks of one
and the ember arc of another, with no glow. Sleep's ring only; Focus's ring is unchanged.

- **Track:** a dim hairline all the way round, clearly visible where today's is nearly not (it
  reads about 30 on a sky of about 13), and still dimmer than the dim text.
- **Ticks:** one every 15 minutes, eight around the two-hour dial, a little longer at 12 o'clock
  and at each half hour. Just inside the track, pointing at the centre, clear of the orb's disc, in
  the track's colour. No numbers: while dragging, the centre already shows the minutes.
- **Arc:** amber, clockwise from 12 o'clock to the handle: the length set at rest, the time left
  while playing. Its leading end is a little brighter, the ember. No blur and no bloom beyond what
  the glance's ember already has; the two are drawn by the same code, so the ring on Home and the
  ember on the black screen are one object.
- **Handle:** a cream dot with the amber rim, 20 to 22 pt (14 pt today), with at least today's
  grab area. Dim when the ring is locked.
- **All night:** no arc; the handle rests at 12 o'clock and the ticks show, which is what says
  "this can be set".
- The ticks' places are a pure rule beside the ring's other geometry, unit-tested.
- How strong the track and ticks are is settled on the phone in a dark room. If ticks and a track
  together are too much there, the fallback is a dotted track: one dot every five minutes, with no
  line.

### The Tonight sheet

```
        ( ring + orb, shrunk and lifted, whole; the orb still tappable )
┌──────────────────────────────────┐
│ [Sounds]  Listening   Ends     ✕ │   header: three-part page control + close mark
│                                  │
│   …the page…                     │
│                                  │
│ ──────────────────────────────── │
│ Podcast volume  ●──────          │   pinned on every page (with an episode loaded)
│ Overall volume  ●──────────      │   pinned on every page
└──────────────────────────────────┘
```

- One sheet, three pages. Tapping a row on Home lands on its page; tapping the header moves
  between pages. No sideways swipe between pages: it would fight the faders.
- Half height and full height, as today's sheets. Over Home at half height the scene stays live
  and the orb stays tappable (today's `presentationBackgroundInteraction` behaviour).
- With the sheet at half height over Home, the ring and orb shrink and lift so they sit whole
  above it. Today both half-sheets cover the lower third of the orb. Shrunk, the ring shows the
  length and can't be dragged.
- It closes by a swipe or the mark at the top right, like every sheet.
- Two labelled faders are pinned at the bottom of every page: "Podcast volume" (only with an
  episode loaded) above "Overall volume" (today's unlabelled master fader, with its mute button).
  These are the two the user moves most nights, so they sit in thumb reach whichever page is open.
  Each is one line, its label at the left and its track at the right, 44 pt tall, so the pair takes
  under 100 pt of the sheet. (Stacked with the label above the track, as a generated picture drew
  them, they took about 150 pt.) At large text sizes the label goes above the track.
- The header and the pinned faders hold still, and the page scrolls between them. The Sounds page
  does not fit the half-height sheet once a sound row is open: at half height it shows the saved
  mixes and the open row, and the rest is a short scroll away.

### Sounds page

Top to bottom:

1. Saved mixes as chips, with "Save" at the end (shown when a sound is on). The user uses these
   most nights. Rename and delete stay on long-press.
2. The noise row, titled with its current sound ("Brown"), with its switch and fader. Its choices
   open whether the row is on or off; picking one turns the row on.
3. "Add sound", as today (extra layers, only while the noise row is on).
4. The binaural row, titled with its pick ("Deep") and a small "binaural beat" tag, with its switch
   and fader. Same rule for its choices.

Not on this page: Breathing, Backdrop, the podcast's switch, anything that isn't a sound or a level.

### Listening page

It is the player and the place to choose tonight's episode.

- **The player** is today's Now Playing, re-hosted: the episode's title and show, the scrubber,
  skip and play, and the undo for long scrubs and queue removals. Its own volume fader is gone
  (it's pinned below). At half height it is the compact player (small artwork, title, scrubber,
  transport). At full height it adds the 150 pt artwork.
- **The transport is its own row** under the scrubber: back 15, the play disc, forward 15, at
  today's size and spacing, with the disc the app already uses. It is never squeezed beside the
  title. A generated picture put three small controls side by side there, which invites a wrong
  tap in the dark.
- **Choosing**, under the player, in this order:
  1. *Carry on* (only when last night's episode isn't the one loaded): Resume and "Back 5 min",
     from the same rule as the Podcasts tab's Tonight shelf.
  2. *Up next*: the queue, with today's reorder and remove.
  3. *Recent from the show*: its latest five episodes, with "All episodes" opening the show's page
     in the Podcasts tab.
  4. "Browse podcasts", which closes the sheet and opens the Podcasts tab.
- "Carry on" is two wide buttons side by side, Resume and "Back 5 min". Rows under "Up next" and
  "Recent" are one line each: the unplayed dot, the title and the length, with played episodes dim
  as in the library. "Up next" rows keep today's reorder and remove.
- With nothing loaded, the choosing list is the page: Carry on and Next first. With an empty
  library it says "Add a podcast".
- Tapping an episode in these lists plays it now. When that replaces an episode that was playing,
  the page's undo offers the way back to it.
- Speed moves into a quieter menu.
- The player's "Timer ends in…" line becomes a jump to the Ends page. The player's own copy of the
  timer sheet goes away.

### Ends page

- Today's timer sheet without its title: the large value, the one line saying what will happen,
  the choices, the fader and the single commit button.
- Choices: All night, 15, 30, 45, 60, and "After this episode" when an episode is playing (today's
  "Stop after this episode", same rule for when it's offered).
- The "sounds carry on after the podcast" choice always shows (since 2026-12-25), with a line for when
  it doesn't apply. It hid until an episode was loaded, so it looked removed after every relaunch.
- "+15 min" shows whenever a timer is running, not only in the last two minutes.
- The commit button never reads "Done". With nothing to change it isn't shown.
- During the final fade the ring stays locked; this page says why, with "+15 min" beside it.

## What each row can say

| Row | Values |
|---|---|
| Sounds | "Off" · "Brown" · "Brown + Deep" · beyond two names, "Brown + Rain + 2 more" |
| Listening | "Add a podcast" (empty library) · "Choose an episode" · "Up next: title…" · "Title… · 58 min left" · "Title… · paused" · "Loading…" · "Couldn't play" · "Live" |
| Ends | "All night" · "45 min" (set, at rest) · "38 min left" · "With the episode" · "Sounds easing out" |

- The Listening row names the episode by its title, cut short at the end so the time left always
  shows.
- At rest the rows say what Play would start (the last mix, as "Resume · …" does today).
- First night: Sounds shows the starter mix, Listening says "Add a podcast", Ends says "All night".
- One phrase for time left everywhere: "38 min left" replaces Home's "38m left" and the player's
  "Timer ends in 38 min". The glance uses the same words.
- VoiceOver: each row is one button, for example "Sounds, Brown and Deep. Opens tonight's sounds."
  The Listening row speaks the whole title.

## The first-run card

Shown in the band between the ring and the rows, as today's card is, until the first start from
rest, the first use of a row or the ring, or "Got it".

- Title: "This is tonight"
- Words: "Tap the orb to start it. Tap a line to change the sounds, what you listen to, or when it
  ends."
- On a small phone: "Tap the orb to start. Tap a line to change it."
- Button: "Got it"

The "sleep timer moved" note is removed. Its words name Build mix, and it was written for people
who used the app before the ring.

## Layout rules

- Type: everything the app draws on Home and in the sheet uses the rounded face. Anything acted on
  or checked at a glance is 15 pt or more; an explanatory note may be 13 pt; nothing is 11 or
  12 pt. One helper for the app's text styles (for example in `Theme.swift`), so the face is set in
  one place and not at each call.
- Large text: each row stacks its label over its value. If the screen runs out of room, the ring
  shrinks first and then the rows scroll. Don't cap the text size to make it fit.
- Colour: amber means on, never merely tappable. Everything built here follows it.
  - Amber and its tints (the ember tint, copper) mark state: the ring's arc and the ember; the play
    or pause glyph on the orb and the player's disc; the now-playing mark; a switch that is on and
    a fader's filled part; the chosen chip, the current page in the header and the current tab;
    the unplayed dot; a warning such as "Runs past your night".
  - One exception: the single commit of a sheet, page or card keeps the ember tint ("Start timer",
    "Resume", "Got it"). One per surface.
  - Everything that is only tappable is cream or dim, and its shape says it can be pressed: text
    actions ("Add sound", "Save", "Browse podcasts", "+15 min"), glyph buttons (skip, "…", "+", the
    close mark, the corner mode button), chevrons and the rows' values.
- Nothing brighter than the palette's cream text. No solid amber slabs. Every switch uses
  `pal.controlTint`.
- The page control in the header is the app's own (built like `ModeSwitcher`), not the system
  segmented control. The system's selected segment is a light slab, which a generated picture of
  the Sounds page showed as the brightest thing in the sheet. Selected: the ember tint (a faint
  amber fill with a hairline) and a cream label. Unselected: dim labels. Labels 15 pt or more.

## How it gets built

**A way back.** The new Sleep Home sits behind one switch in `AppConfig` (as Focus did), on by
default. The old Sleep Home (Build mix, the night line, the layer line, the mix drawer for Sleep,
the timer sheet, the mini-player on Sleep Home) stays in the code and compiles. UI tests cover the
new Home. Once the new Home has held for a week of nights, the old path and the switch are deleted.

**Order.** The build starts from main after PR #54 (the leveler, Focus back on) has merged, so the
phone changes one thing at a time. Step 1 is installed and lived with before step 2 is built.

**Step 1: rows, corner switch, Sounds and Ends.**
- Home's three rows and the corner mode switch with its menu.
- The sheet with the Sounds and Ends pages and the two pinned faders.
- The Listening row opens today's Now Playing sheet (or the Podcasts tab when nothing is loaded).
  The header's "Listening" does the same. This is the awkward interim the user accepted.
- Sleep Home no longer shows the mini-player (the Listening row replaces it). Focus Home and the
  other tabs keep it.
- Backdrop moves to Settings ▸ Display; the Breathing exercise moves to Settings ▸ Sleep.
- The ring's new look: the track, the ticks, the ember arc and the larger handle.
- The first-run card's new words; the "sleep timer moved" note goes.
- "+15m" on Home (`BumpTimerButton`) stays until the glance has its own "+15m", so the
  last-two-minutes rescue is never missing in between.

**Step 2: the Listening page.**
- Now Playing's content becomes the Listening page, with the choosing list under the player.
- The sheet is owned at the app's top level (`ContentView`), so the mini-player on other tabs opens
  Tonight on Listening at full height.
- The player's nested timer sheet is removed.

## Code map (as of main at a6743f0; check before relying on it)

| Today | Becomes |
|---|---|
| `HomeView.buildMixButton`, `NightLine` (`Home/NightRing.swift`), `LayerPills`, the orb's `.contextMenu` | The three rows. New leaf views; the Ends row observes `SleepTimerService`, the Listening row observes `playbackProgress`, so `HomeView` and its Metal backdrop don't re-render each second (see `HomeView`'s note on `mixStore`). |
| `ModeSwitcher` at the top of Home | A corner button with a `Menu`. `requestMode`, `askModeSwitch` and the alert stay. Still gated by `AppConfig.focusModeEnabled`. |
| `MixDrawer` (Sleep) | The Sounds page, reusing `MixPanel`, `WarmMixerRow`, `SavedMixesList`. `HomeBottomBar` becomes the pinned "Overall volume"; the podcast row's fader becomes the pinned "Podcast volume". Focus keeps `MixDrawer`. |
| `TimerSelectionSheet` | The Ends page's content. `SessionGuards.timerCommitTitle` loses its "Done" case. |
| `SceneSelector` in the drawer | Settings ▸ Display, beside "Moving scenes". |
| "Breathing exercise" in the drawer | Settings ▸ Sleep, beside "Start with a minute of breathing". |
| `ContentView.miniPlayerShownOnHome` | Focus only (Sleep Home never shows the bar). |
| `NowPlayingSheet`, `ContentView.showNowPlaying` (step 2) | The Listening page; the sheet's presentation moves to `ContentView`. Update `mayDim(onBedsideScreen:)`, `SessionGuards.veilTimeout` (`.closeNowPlaying`), `HomeView.nowPlayingPresented` and `presentingFromHome`. |
| `NowPlayingSheet`'s `.sheet` for timer options (step 2) | Removed; `PlayerNightLine` jumps to the Ends page. |
| `TonightShelf.plan` and `TonightShelfView`'s rows (step 2) | Reused for "Carry on" on the Listening page. "Recent from the show" needs a small pure rule of its own (newest five, unit-tested). |
| `NightRing`'s drawing (`Home/NightRing.swift`: track, arc, 14 pt handle), `NightEmber` (the glance's arc), `NightRingMath` | The ring's new look. The arc is one shape used by both the ring and `NightEmber`; the tick angles are a pure rule in `NightRingMath` (eight, from `dialMinutes` 120), unit-tested. |
| `NightLine.timerText`, `VeilGlance`'s text | One pure rule for the three rows' words (new, in `Views/Home/`, unit-tested), read by the rows, the glance and the player. |

## Rules that must still hold

From `CLAUDE.md`; none of them change here.

- A Sleep session starting from rest starts the timer at the ring's length
  (`AudioEngine.noteSessionEdge`). The Ends page's commit sets the ring, as the timer sheet does.
- Now playing is `AudioEngine.loadedEpisode`, never the queue head. Player views resolve through
  `NowPlayingState`.
- The Listening page's Resume, "Back 5 min", Next and recent-episode taps use the same calls the
  Podcasts tab uses (`AudioEngine.resumeEpisode`, the queue's user-facing plays), so a manual start
  cancels the ambient tail.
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
- The new row-wording rule gets its own unit tests, including the spoken forms and the title's
  cut.
- On the iPhone (a new `TESTING.md` section): the rows at rest and playing; the sheet over Home
  with the orb whole and tappable; each page at half and full height; both pinned faders; the veil
  dropping over an idle sheet; a timer set from the Ends page fading and stopping with the screen
  locked; lock-screen and AirPods controls unchanged; the ring's new track and handle in a dark
  room. Step 2 adds: the sheet opened from the mini-player on Podcasts and Settings, and each of
  the four ways of choosing an episode.
- Update `CLAUDE.md` (Layout, UI conventions, the timer section, `AppConfig`'s flags) when each
  step lands.

## Not in this work

- The glance's "+15 min" and volume faders (the next step, with its own brief:
  `docs/designs/GLANCE-MORE-TIME-AND-VOLUME.md`; needs a bedside pass).
- Tinting large titles and switch knobs into the palette, which has its own brief:
  `docs/designs/BRIGHTNESS-PASS.md`. Idle tab icons can't be tinted (see "Checked for the later
  steps" below).
- Docking the mini-player to the tab bar, and one fixed name for the first tab. Possible on
  iOS 26.1 and later only (see below).
- Focus's screens.
- The wording drift found by the critique, beyond the time-left phrase above.
- The colour rule (decision 18) across the rest of the app: a sweep of its own. Today the accent is
  used 111 times in the app's screens, 33 of them as a text colour, for everything from "playing"
  to "you can tap this" (most in the library, the player and the show page). Focus follows the same
  rule with its own accent when it is next worked on.
- The type rules (decisions 14 and 15) across the rest of the app: a small sweep of its own. The
  two faces are mixed within files today (the timer sheet is 3 rounded of 10 font calls; Settings
  and the mini-player have none), and 63 places use text under 15 pt: 11 at 11 pt (the
  mini-player's status), 23 at 12 pt (sound chips, the player's "how tonight ends") and 29 at
  13 pt (mostly notes). The titles the brightness pass draws take the rounded face then too.

## Checked for the later steps (2026-11-29)

Read from the installed SDK (Xcode 27.2, iOS 27.2 SDK), Apple's documentation and Apple's developer
forums. Nothing here was tried in a simulator or on a phone.

**What the app can tint**

| Thing | Possible? | How, and what is known |
|---|---|---|
| Large titles (Podcasts, Settings) | Yes | iOS 26 and later: `ToolbarItem(placement: .largeTitle)` takes the app's own view, so the title can be cream. Apple's docs: it shows when the bar draws its title out of line and wins over `navigationTitle`. Forum reports: it needs a `navigationTitle` set, and with `.inlineLarge` on iOS 26.5 the collapsed bar loses its title. iOS 17 to 25: draw the title as the page's first row, or set `UINavigationBarAppearance.largeTitleTextAttributes`. Drawing the title in the page works on every version. |
| Switch knobs | Yes, by drawing the switch | SwiftUI has no setting for the knob. `UISwitch.thumbTintColor` is still in the SDK and not deprecated, but nothing found says the iOS 26 switch honours it; try it in the simulator before relying on it. The certain route is the app's own `ToggleStyle` for its 11 switches, with VoiceOver still reading a switch. |
| Idle tab icons and labels | No | An Apple engineer on the forums: `unselectedItemTintColor` isn't compatible with Liquid Glass tab bars. Developers report `UITabBarAppearance`'s normal icon colour is ignored on iOS 26, and the normal title colour still is on the iOS 27 beta. Only the selected colour works. The ways round it are a hand-built tab bar (against the decision to keep the system tabs) or showing the bar less (`tabBarMinimizeBehavior(.onScrollDown)`; it is already hidden during play on Home and under the veil). |

**The tab bar's bottom accessory (for the docked mini-player)**

- `tabViewBottomAccessory(content:)` is iOS 26.0 and later. `tabViewBottomAccessory(isEnabled:content:)`
  is iOS 26.1 and later; it is the only supported way to hide the accessory. On 26.0, and on 26.1
  with the first form, an empty or conditional accessory still shows.
- With an iOS 17 minimum it compiles behind `if #available(iOS 26.1, *)`. Older systems keep today's
  floating bar, so there are two paths to keep working.
- Apple's docs: on iPhone the accessory sits above the tab bar at normal size, and in line with it
  when the bar is collapsed. `tabViewBottomAccessoryPlacement` in the environment tells the content
  which (`.expanded` or `.inline`), so the mini-player needs a compact in-line form.
- The docs don't say what happens when the tab bar is hidden. One forum report says hiding the tab
  bar leaves the accessory showing, so the Home screensaver would have to turn it off itself.
- The app supplies the content; the glass behind it is the system's, and its brightness isn't the
  app's to set.
- To look at in the simulator when it is built: the accessory while the tab bar is hidden, whether
  lists still need the measured clearance, and how it looks with nothing loaded.

## Reference images

Generated on 2026-12-01 from a prompt and a simulator screenshot. They show layout and shape only:
their fonts, brightness and stray details are not the design.

- `reference/tonight-home-comp.jpg`: the new Home. Use it for how the three rows sit under the
  orb. Not to copy: the rows' height on the screen (they go lower, see Home), the moon button's
  amber fill, the "Sleep" tab label, the ring (it has no ticks).
- `reference/tonight-sounds-comp.jpg`: the Sounds page. Use it for the order (saved mixes, sound
  rows, the two faders) and for the orb sitting whole above the sheet. Not to copy: the cream
  selected segment in the header, the faders' labels above their tracks, the "Deep / Mid / High"
  control under Brown (the image model invented it; the sound chips go there), the wide Sleep/Focus
  switch, the bright cream ring.
- `reference/tonight-listening-comp.jpg`: the Listening page at full height. Use it for the order
  (player, Carry on, Up next, Recent, Browse) and the one-line rows. Not to copy: the three small
  transport controls beside the title, "Carry on" showing while its own episode plays, the faders'
  labels above their tracks.
- `reference/ring-variations.jpg`: nine ring treatments. The chosen look takes the ticks of
  "Hairline with ticks" and the arc of "Ember Brightening". Not to copy: the full-cream rings and
  the glow, which the image model added against the prompt.

## Open

- **Answered 2026-12-22: drop it**, the small artwork at both heights. The question was whether the
  full-height player keeps its 150 pt artwork. A generated picture of the page without
  it showed the player, the queue and five recent episodes on one screen; with it, the list the
  user picks from every night starts lower. Recommendation: drop it and keep the small artwork at
  both heights. It changes a surface the user had, so it was theirs to decide.
- Matching episodes' loudness automatically would remove the nightly rebalance. Revisit after a
  week with "Soften loud moments". This is an audio change and would need its own phone pass.

## As built: step 1 (2026-12-03)

Built from main at `805c78e` (PR #55 merged), behind `AppConfig.tonightHomeEnabled` (on). Where the
build differs from the text above, and why. Simulator-checked (iOS 26.5, test-audit-iPhone).

**On the phone since 2026-12-03, 07:12 EST:** a Debug build of `afe1bc9` (the branch tip),
installed over the brightness build (`585476c`, all of it in main) with the library, queue, mixes,
saved places, settings and night records in place (the same 49 data files before and after). Not
yet looked at there: TESTING.md §AD is owed.

- **Listening's values.** As the table, plus two it didn't list: a live stream reads "Title… ·
  live", and an episode played to its end and still loaded reads "Title… · finished". Up next is
  "Up next: title…", cut at its end. "Add a podcast" reads the library file only when nothing is
  loaded or queued (the one time it matters; the Podcasts tab owns that file).
- **Sounds when only a podcast plays** reads "Off": the row is about sounds. At rest it names what
  Play would start: the last mix (as "Resume · …" did), else on the first night the starter mix
  (noise and binaural), else the noise bed.
- **"Save mix", not "Save".** Beside a row of mix names a bare "Save" read like it belonged to the
  chip before it. It's cream on a hairline capsule (only tappable), with a plus.
- **The glance keeps "Ends with the episode"** where the Ends row says "With the episode": the
  glance's line stands alone on black, so it says what ends. Every other value is the row's
  ("38 min left", "Sounds easing out", "Sounds off" when nothing plays).
- **The player's "Timer ends in…" line is unchanged.** The player is step 2's; it moves to the
  shared phrase and becomes a jump to the Ends page there.
- **Backdrop in Settings follows the mode,** as the rest of Settings does: in Sleep it lists the
  Sleep scenes and sets Sleep's, in Focus Focus's. "Moving scenes" sits under it. Focus's mix drawer
  keeps its own scene picker and Breathing row.
- **The timer sheet is shared.** The Ends page is `TimerSelectionSheet(embedded: true)`, so the
  type rule (rounded face, 15 pt chips and commit, 13 pt notes) reaches the old sheet too, and with
  the switch off the old sheet hides its commit when nothing would change, rather than "Done".
  Embedded, the chips read "15 min" (the old sheet keeps "15m"), "After this episode" is a chip
  rather than its own button, and the commit for it reads "Stop after this episode", the player's
  name for the same action. A commit closes the sheet, as the timer sheet's did.
- **The ember's leading end is on the glance too.** The ring and the glance draw one `EmberArc`,
  so the glance's ember gained the slightly brighter leading segment.
- **Large text.** The rows are never capped: at the accessibility sizes the ring and orb drop to
  70% and the rows stack their labels; if they still don't fit they scroll. Two things are capped,
  as the old mode switcher was, with the Large Content Viewer: the sheet's page control (three
  labels in one row) and the corner glyph.
- **The sheet is HomeView's in step 1.** So the veil waits while it's up, as for any sheet; the
  rule that closes an idle sheet so the veil can drop arrives with step 2's move to `ContentView`.
  A row, the swipe up, the ring's "Timer options" action and a start that needs the breathing
  on-ramp all go through the one sheet; a mode switch closes it first, then asks.
- **No sheet-wide amber.** "+15 min" on the Ends page and "Add sound" are cream on the quiet
  capsule; the current page in the header and a playing mix chip wear the ember tint, as the rule
  says.
- **The pure rules are `nonisolated`** (`TonightWords`, `TonightHeroFit`, and `NightRingMath`,
  which `TonightWords` reads), like `PlayerClock`, so the tests compare them off the main actor.
- **The tip card isn't held by the night-ring note** on this Home: the note is gone, so
  `CoachmarkContent.current` and `SessionGuards.tipCardShowing` take `tonight` and skip it.
- **A pick scrolls the commit into sight.** At half height on a 402 × 874 pt phone the Ends page
  doesn't fit between the header and the faders, and its commit sat below the fold, behind them:
  picking "30 min" showed nothing to press. A choice (a chip, or the fader let go) now scrolls the
  commit up to just above the faders; the big value goes off the top, and the chosen chip still
  says it. Opened at rest on All night, "Play all night" still waits below the fold; the orb does
  the same thing.
- **Captured on the simulator** (iOS 26.5, 402 × 874 pt, Sleep, the night sky): Home at rest and
  playing, and the sheet at half height on Sounds (at rest and playing) and on Ends (All night,
  then 30 min picked). The rows end about 25 pt above the tab bar. At half height the shrunk ring
  clears the sheet's top by about 75 pt, whole. The brightest pixel the app draws is 229 luma
  (Rec. 709) in every capture: the cream of the row values, the faders' knobs, the switch knob and
  the commit's words. The ring at rest peaks at 176. Playing Home after its 3 s fade shows only the
  scene (160), with the status bar hidden. The status bar and the idle tab icons are the system's
  white, as the table above records.

## As built: step 2 (2026-12-22)

Built on step 1's branch, behind the same `AppConfig.tonightHomeEnabled`. What prompted it: "it's
annoying to have to switch tabs to access the podcast player." From Sleep Home the Listening row
now opens its page whether or not an episode is loaded, and an episode can be chosen and played
there. **On the phone since 2026-12-22, about 11:22 EST:** a Debug build of `bfe7915` (local
branch `claude/phone-tonight-step-2`: this plus `claude/timer-card-stays`), the same 126 data files
before and after. Not yet looked at there: TESTING.md §AF is owed. Where the build differs from the text above, and why:

- **No 150 pt artwork.** A 56 pt cover sits beside the title at both heights (the user's answer), so
  the page is the same at half and full height and the list starts higher.
- **The line under the title** is the show's name, and gives way to "Loading…" or a stream's
  trouble. It and the scrubber's row keep their height, so the transport never moves under a thumb.
- **Reorder and remove are in a quiet menu** at the end of each Up next row (Move up, Move down,
  Remove from Up next). Today's three lit buttons per row leave a one-line title no room.
- **Up next shows five, then "Show all".** Queues of hundreds exist, and Recent and Browse would
  sit below all of it. Shuffle and Next stay in its heading, cream.
- **"Recent from" follows the player,** then last night's episode, then the queue's head. With none
  of them in the library it's the show with the newest episode, so a library always offers a pick.
- **"Next" is offered only with nothing loaded.** With a player up, Next is the queue's.
- **One undo at a time,** pinned above the faders for 8 seconds: "Back to 41:20" after a long scrub,
  "Undo" after a removal, "Go back" after an episode replaced one that was playing. Go back returns
  to where it was and puts the new episode back where it sat in the queue (or out of it). It's
  offered only when the old episode is still in the queue or the library: the player can hold a
  title-only stand-in, which mustn't be queued. Next offers it too.
- **A pick scrolls back up** to the player, which now shows it.
- **Browse and All episodes leave for the Podcasts tab** once the sheet has closed; "All episodes"
  opens the show's page there and "Add a podcast" opens the Add sheet (`LibraryRequest`).
- **The page reads library.json itself,** off the main thread, and never writes it. Nothing that
  depends on it shows until it's read, so "Add a podcast" can't flash over a full library.
- **Ownership.** `ContentView` owns the sheet, the breathing on-ramp and what follows the sheet's
  close (`closeTonight(then:)`); `SessionStart` holds how a session begins, for Home and the Ends
  page alike. From the mini-player the sheet opens at full height, solid, and the page behind takes
  no taps; over Home it stays see-through and live at half height.
- **An idle sheet closes for the veil** on any page (`SessionGuards.veilTimeout`, `.closeSheet`). A
  dialog over it ("Name your mix") still makes the veil wait, as do VoiceOver and Switch Control.
- **The old player stays** (`NowPlayingSheet`, with its own timer sheet) for Focus and for Sleep with
  the switch off. In Sleep nothing opens it.
