# Spec & plan status index

**As of 2026-07-05.** One line per doc so future sessions don't re-derive this. Shipped/archived
plans live in `docs/shipped/`; historical audits, reviews, handoffs, and superseded plans live in
`docs/archive/` — their findings were acted on; treat nothing there as a current plan. (2026-07-05:
archived the web-PWA-era `audio-rebuild-design` and the superseded `device-test-checklist`, now that
`TESTING.md` is the canonical native device checklist.)

| Doc | Status | Remaining |
|-----|--------|-----------|
| AUDIO-LIMITER-SPEC | ✅ shipped + device-verified (pre-refactor) | Re-verify per TESTING.md §3D before re-enabling default-on |
| SLEEP-MODE-SPEC | ✅ ~80% (moon, starfield, screensaver, settle) | P1 audio-bed softening, history |
| SCREENSAVER-LIBRARY-SPEC | ✅ framework (registry + scenes); §5 motion toggle **done** (P6a, branch) | Full live-preview picker UI still deferred. Depth-host + a 2nd depth scene (ocean) landed via the visual-moat arc. Contour (Focus, built 2026-10-12): full device pass owed, TESTING.md §V. Fireflies (Sleep, built 2026-10-21): device pass owed, TESTING.md §W. Lamplight (Sleep, built 2026-10-21): device pass owed, TESTING.md §Y |
| docs/shipped/ARCHITECTURE-REFACTOR-PLAN | ✅ shipped 2026-06-21 (all slices A1–A4, B1–B3) | Device verification only |
| REFACTOR-PLAN-observation-slices | 🔶 Phases 1–3 in code | On-device re-render audit; Phase 4 skipped deliberately |
| APPLE-MUSIC-FOCUS-SPEC / -HANDOFF | 🔶 code complete | MusicKit on App ID (portal, manual); full device pass. 2026-10-11: hidden in 1.0 (`AppConfig.appleMusicEnabled`), back in 1.1 (APP-STORE-LAUNCH-1.0 AM-1) |
| PODCAST-RESUME-AUDIT-2026-06 | 🔶 both bug fixes in code | Device verification (auto-advance position race) |
| FOCUS-MODE-SPEC | 🔶 ~70% (ring, cycles, tab label; 2026-07-04: R5 phase-end notifications, R6 break softening, skip-phase, Pomodoro Live Activity) | R7 history, R8 config sheet |
| AUDIO-PALETTE-SPEC | 🔶 P1 partial | ~~P0 isochronic beats~~ — **already implemented** (`isochronicActive` + `setBeatMode`, route-aware auto; verify audibly on speaker). Remaining: P2 nature textures / tonal beds |
| IMPLEMENTATION-PLAN-2026-06-24 | 🔶 ~60% of "Now" scope | Idle-based scene freeze; shader multi-hour OLED A/B |
| SESSION-HANDOFF-2026-06-24 | 📜 checkpoint | §5 HomeView decompose: **done** (Views/Home/, committed 2026-07-04); §3A PersistenceTests target membership: **done** (pbxproj) |
| docs/archive/ACCESSIBILITY-AUDIT-2026-07 | 📜 archived audit (2026-07-04); 1 fix applied (breathing VoiceOver) | 4 minor recs open: OrbButton pulse under Reduce Motion (marked intentional), Dynamic Type wrap-vs-scale, dim-caption contrast spot-check (AX Inspector on Bedtime), timer-fade VoiceOver announce. Fold into TESTING.md §L if a11y becomes a release gate |
| RAIN-ON-GLASS-DEPTH-SPEC | 🔶 implemented via the visual-moat arc (branch, PR #3) | Reactive depth rain on the shared `DepthBackdrop` host (E1/F1/P2); original lens (license clear). Needs the device A/B + tuning round — TESTING.md §L. Superseded as the working plan by docs/designs/VISUAL-MOAT-REACTIVE-SCENES |
| docs/designs/VISUAL-MOAT-REACTIVE-SCENES | 🔶 built on branch `feat/reactive-scenes-audio-controls` (PR #3), unverified on device | CEO+eng reviewed (2 adversarial rounds 5→8/10). E1 depth-host, F1 reactivity vocab, P2 reactive rain, P4 ocean, F2 shader guard, F3 diagnostics, P6a toggle — all compile-clean + 14 unit tests. Remaining = device-only: P3 shader tuning, P5 idle-freeze verify, P1 gate (TESTING.md §L). Deferred: full picker, wake alarm |
| docs/designs/APP-STORE-LAUNCH-1.0 | 🔶 1.0 code built on branch `claude/app-store-readiness-391005` (2026-10-12), unverified on device | Device gate TESTING.md §3A, §3B, §3C, §3E, §3P, §3U; the user's App Store Connect inputs (support address, App Store ID, tip products) and icon repair (IC-1); the TestFlight beta (LG-1). Privacy, support and App Review drafts: `docs/launch/STORE-TEXT-1.0.md` |
| docs/designs/TONIGHT-ROWS-AND-SHEET | 📝 brief confirmed by the user 2026-11-29; nothing built | Step 1 (Home's three rows, the corner mode switch, the sheet's Sounds and Ends pages), lived with on the phone, then step 2 (the Listening page replaces Now Playing). Build from main after PR #54 merges, behind an `AppConfig` switch that keeps the old Sleep Home one line away. Phone pass owed once built. Product record: `PRODUCT.md` |
| docs/designs/GLANCE-MORE-TIME-AND-VOLUME | 📝 brief confirmed by the user 2026-11-29; nothing built | After Tonight step 1. The glance gains "+15 min", "15 more min" after a stop, and the two volume faders; no Pause. Touches the timer, so a bedside phone pass is owed once built. Open: what a locked phone should offer at 3 a.m. |
| docs/designs/BRIGHTNESS-PASS | 🔶 built 2026-12-01 on branch `claude/brightness-pass-120b61` (local commits, not pushed), simulator-checked; on the phone since the evening of 2026-12-01 (a Debug build of `585476c`, which also holds the silent-podcast fix `2d978d1`), night check not yet run | Titles in the palette (iOS 26+), the app's own switch, the show page under the 2 a.m. rule in Sleep, a sweep of leftover whites, and episode rows without thumbnails (added the same day at the user's choice). No audio; can ride with any install. Owed: the night check on the phone, TESTING.md §AC. Built against an iOS 26.5 simulator and the phone runs iOS 27, so look at the two large titles first. Before iOS 26 the large titles stay white (revisit if published) |

## Open work, ranked

1. Device pass (TESTING.md) — unblocks the limiter default, Apple Music, resume-race, and observation-slice verifications in one run. Now also covers: noise-type soft-swap, "Start Sleep Mix" Siri intent, resume widget deep link, MetricKit payload delivery (all added 2026-07-04, unverified), and the 2026-07-05 night-audio fixes (interruption wasPlaying snapshot + stop-during-call invalidation §3B4-5, ambient-tail integrity + buffer-independent fade slew §3C3-4).
2. Device pass for the visual-moat depth scenes (branch `feat/reactive-scenes-audio-controls`, PR #3): freeze-in-place, the reactive settle, tuning the blind-authored ocean shader, and reading the F3 power log — TESTING.md §L. Idle-freeze-without-a-timer verification (P5) rides this same run.
3. Scene A/B on device: retuned Metal aurora (star twinkle decorrelated, motion up, lateral travel) + the SceneClock/ShaderBackdrop refactor (integrated night-slowdown phase — fixes the motion-runs-backward bug — freeze-in-place pause, meteor/comet night gating, FocusBackdrop paused conversion) — TESTING.md §3H, all unverified on device. (The rain-depth + ocean depth scenes moved to §L / item 2.)
4. Wake alarm (gentle rising audio — reverse of the sleep fade) and a StandBy-mode check of the Live Activity: discussed 2026-07-04, need design input / a device.
5. ~~Focus resume-label cross-mode copy bug (FOCUS-MODE-SPEC R2)~~ — fixed 2026-07-04 (HomeView statusText mirrors the palette snap). The 2026-07-04 fix only changed the label: `resumeMix` didn't snap, so Focus showed "Resume · Pink + Alpha" and played Brown + Delta. Fixed 2026-10-29: `resumeMix` now runs the same snap before the sounds start.
