# The brightness pass

**Status:** design brief, confirmed by the user on 2026-11-30. Built on 2026-12-01 on the branch
`claude/brightness-pass-120b61` (local commits, checked in the simulator only): see "As built" at
the end. The night check on the phone is `TESTING.md` §AC. It touches no audio and doesn't depend
on Tonight, so it can ride with any install; the plan has it after the glance.
**Source:** the whole-app critique of 2026-11-29, third priority issue: system chrome outshines the
palette. Product record: `PRODUCT.md`. What iOS allows was checked on 2026-11-29: see "Checked for
the later steps" in `docs/designs/TONIGHT-ROWS-AND-SHEET.md`.

## Why

The 2 a.m. rule says nothing on a night surface is brighter than the palette's cream text. It holds
for what the app draws with its own colours and fails where the system draws for it. Measured on
simulator screenshots (pixel values, 0 to 255):

| Element | Value |
|---|---|
| The palette's cream text | 228 |
| The palette's amber | 170 |
| Large titles ("Podcasts", "Settings") | 255 |
| Switch knobs | 255 |
| Status bar clock | 255 |
| Idle tab icons | 243 |
| Artwork on a show's page | 244 to 255 |

Average brightness of a whole screen: Home 13, Podcasts 22, Settings 30, a show's page 37.

## The rule

In Sleep, nothing the app draws is brighter than its own cream text. In Focus the same rule holds
against Focus's text colour.

## What changes

### 1. Titles are drawn in the mode's text colour

- "Podcasts" and "Settings" are the only two large titles. On iOS 26 and later each is drawn by the
  app in the large-title slot (`ToolbarItem(placement: .largeTitle)`), so it is cream in Sleep and
  still collapses into the bar on scroll.
- The small titles on pushed pages and sheets (a show's name, "Backup & support", "Recent nights",
  "Reports from iOS", "Add Podcast", "Import Shows", the tips sheet) are drawn the same way in the
  bar's title slot (`.title`, which is `.principal` before iOS 26).
- Every page keeps its `navigationTitle`: VoiceOver and the back button read it, and the large-title
  slot is reported not to show without one.
- Before iOS 26 the two large titles stay system white. The user's phone isn't affected; revisit
  if the app is published.

### 2. The app draws its own switch

- A cream knob on a copper track when on; a dim knob on a dim track when off. Same size, place and
  tap as the system switch.
- It follows what the app did with its fader (`VolumeBar`), which replaced the system slider
  because its white thumb was the brightest thing on the night screen.
- One definition covers all 11 switches. Each still reads to VoiceOver as a switch, with today's
  names, hints and spoken values, and still answers Voice Control by its title.
- A disabled switch is dimmer still. A light tap of haptics marks the change, as the system's does.
- On and off must be easy to tell apart in a dark room by position and by colour.

Not chosen: tinting the system switch's knob (`UISwitch.thumbTintColor`). The property still
exists, but nothing found says the iOS 26 switch honours it, and that switch also glows as it is
dragged.

### 3. The show page follows the 2 a.m. rule in Sleep

- Its artwork dims to the library's level (`pal.artOpacity`), both the header and the episode
  thumbnails.
- "Resume" and "Play Latest" become the app's ember button. Today they are a solid amber slab, the
  brightest surface the palette owns.
- The amber "Runs past your night" line and the small progress marks stay as they are.
- In Focus the page is unchanged. The Add sheet stays the brighter surface: adding a show is
  daytime work.

This changes a rule in `CLAUDE.md` ("Podcasts is split by depth"), which names the show page as one
of the two brighter surfaces. The user asked on 2026-11-07 for the 2 a.m. rules to reach the show
page, and confirmed it here.

### 4. A sweep of leftover whites

App-drawn elements that still use plain white at low strength move to palette colours, including
the text on the breathing wind-down, which runs just before sleep.

## What stays white

Drawn by the system; the app can't change them:

- The status bar clock (already hidden under the veil and the Sleep screensaver).
- Idle tab icons and labels: Apple's Liquid Glass tab bar ignores the app's unselected colour.
- The back button and other system glass buttons.
- System alerts and the keyboard.

Showing the tab bar less (shrinking it on scroll) belongs to the later tab-bar step, with the
docked mini-player.

## Code map (as of main at a6743f0; check before relying on it)

| Today | Becomes |
|---|---|
| `LibraryView.swift:227-228`, `SettingsView.swift:189-190`: `.navigationTitle(…)` with `.large` | Keep both lines; add a `ToolbarItem(placement: .largeTitle)` holding the title in `pal.text`, behind `if #available(iOS 26, *)`. Stay on `.large`: `.inlineLarge` with a custom large title is reported to lose the collapsed title on iOS 26.5. `LibraryView` also has `.searchable`; look at the two together. |
| Inline titles: `PodcastDetailView.swift:158`, `OPMLSelectionView.swift:49`, `SettingsView.swift:439`, `BackupSupportView.swift:80`, `RecentNightsView.swift:246`, `LibraryView.swift:547`, `TipJar.swift:119`, `AppleMusicPickerView.swift:43` | Each keeps its `navigationTitle` and gains a `ToolbarItem(placement: .title)` with the same words in `pal.text`. One small shared modifier, not eight copies. |
| System `Toggle`s: `SettingsView` (the `settingToggle` helper at :109 and two plain ones, tinted at :186), `BackupSupportView` (:78), `Home/SavedMixesList.swift:123` (`SwitchToggleStyle`), `Home/MixPanel.swift:174` | One `ToggleStyle` in `Components.swift`, set once on each list and on the two mixer rows. Track on: `pal.controlTint`. Knob on: `pal.text`. Off: dim track, `pal.dim` knob. It must keep the switch trait (so VoiceOver says "switch" and XCUITest still finds `app.switches`), and `settingToggle`'s label, hint and value modifiers must still apply. |
| `PodcastDetailView.swift:223` (header art, 88 pt), `LibraryView.swift:895` (episode thumbnails, 48 pt) | `.opacity(pal.artOpacity)`, as `LibraryView.swift:126` and `TonightShelfView.swift:135` already do. |
| `PodcastDetailView.swift:254-262`: "Resume" / "Play Latest" on a solid `pal.accent` capsule | `EmberButtonStyle(pal:)` in Sleep (`pal.warm`); the solid fill stays in Focus. |
| Plain whites: `Components.swift:105, :113, :135, :137`, `Home/HomeBottomBar.swift:29`, `ContentView.swift:293` (the veil's caption), `BreathingOnRampView.swift:54-100` (nine uses) | Palette colours at the same strength. Scene and shader files are out of scope. |

## Rules that must still hold

From `CLAUDE.md`.

- Every switch tints `pal.controlTint` (copper in Sleep, the accent in Focus). The new switch reads
  it; the rule's wording changes from "tints" to "is drawn with".
- Mode palette everywhere: a view that doesn't otherwise show engine state reads
  `@AppStorage("focusMode")` for its palette and doesn't observe `audio`.
- In `List` rows, build icon and text from an `HStack`, not `Label`.
- Hidden means not rendered; a `.contentShape(.accessibility, …)` can become its container's frame.
  Check the new switch's hit area against both.
- No `Done` / `Cancel` / `Close` words; night confirms stay alerts with no red.
- Update `CLAUDE.md`'s "Podcasts is split by depth" and "One way to close, one switch tint" when
  this lands.

## Tests and checks

- UI tests that tap switches (`HomeLayoutUITests`, `NightVeilUITests`) retry three ways, one of them
  through the system switch's inner control. That path goes; the other two must still pass.
- In the simulator, one capture round in Sleep, measured as the critique measured (ImageMagick,
  alpha removed): nothing app-drawn above 228; a show's page average down from 37 toward the
  library's 22. Look at "Podcasts" with its search field and at the title collapsing on scroll.
- On the iPhone at night (a new `TESTING.md` section): an on switch and an off switch are easy to
  tell apart in a dark room; the titles read without glare; the show page's artwork is still
  recognisable; large text sizes don't clip the switch or the titles; VoiceOver reads each switch
  as before.

## Not in this work

- The tab bar, the mini-player and the status bar.
- Type sizes and typefaces.
- The Add sheet.
- Titles on systems before iOS 26.

## As built (2026-12-01)

Where the build differs from the text above, and what the simulator showed (iOS 26.5; the phone
runs iOS 27).

- **Measured** (grey levels, 0 to 255; the cream text reads 229 on this run, not 228). A switch's
  knob: 255 before, 218 on and 149 off now. A show page's artwork: 255 to 202. Titles: 255 to 229
  or under. Whole-screen averages: a show's page 35.8 to 32.8, Settings 29.3 to 28.2, Podcasts
  21.4 to 21.3. Nothing the app draws is above 229.
- **Also white, and the system's:** the search field's glyph and the back button's chevron. They
  aren't in "What stays white" above.
- **The collapsed title is cream too.** The brief only names the large-title slot. Left at that,
  "Settings" and "Podcasts" turned white again once scrolled into the bar, so each also draws its
  small title. The title slot's view shows the whole time, so it stays clear until the large title
  is under the bar.
- **One modifier owns the words.** `barTitle` and `largeBarTitle` set `navigationTitle` themselves,
  so a page states its title once. The brief had each page keep its own `navigationTitle` line.
- **The switch takes a sideways drag** as well as a tap, as the system's does. A scroll that
  starts on a switch still scrolls the list.
- **Backup & support has no switch today.** The code map lists one. The style is set on its list
  all the same.
- **The Add sheet's title is cream** (it is in the list of small titles). The rest of the sheet is
  unchanged.
