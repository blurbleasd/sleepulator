//
//  SleepTimerLiveActivity.swift
//  Sleepulator Widget Extension
//
//  Lock-screen + Dynamic Island Live Activity for the sleep timer.
//
//  This file is the *presentation* only. The app drives the activity
//  lifecycle (start / update / end) from SleepTimerService. The
//  SleepTimerAttributes type is SHARED with the main app target — add
//  Models/SleepTimerAttributes.swift to this target's membership (File
//  Inspector → Target Membership → check the widget) so both targets
//  compile the same Attributes/ContentState definition.
//

import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

@main
struct SleepulatorWidgetBundle: WidgetBundle {
    var body: some Widget {
        SleepTimerLiveActivity()
        PomodoroLiveActivity()
        ResumeMixWidget()
    }
}

// The app's gold accent, mirrored here — widget extensions don't link the app's Palette.
private let arferGold = Color(red: 0.91, green: 0.63, blue: 0.30)

struct SleepTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SleepTimerAttributes.self) { context in
            // Lock screen / banner presentation.
            SleepTimerLockScreenView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.55))
                .activitySystemActionForegroundColor(arferGold)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Sleep timer", systemImage: "moon.zzz.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                        .foregroundStyle(arferGold)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SleepCountdown(state: context.state, isStale: context.isStale)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if #available(iOS 17.0, *) {
                        TimerControlButtons(state: context.state, isStale: context.isStale)
                    } else {
                        Text("Audio fades out, then stops")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(arferGold)
            } compactTrailing: {
                SleepCountdown(state: context.state, isStale: context.isStale)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "moon.zzz.fill")
                    .foregroundStyle(arferGold)
            }
            .keylineTint(arferGold)
        }
    }
}

private struct SleepTimerLockScreenView: View {
    let state: SleepTimerAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let face = SleepTimerCardFace(state, isStale: isStale, now: Date())
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "moon.zzz.fill")
                    .font(.title2)
                    .foregroundStyle(arferGold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sleep timer")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(face.subtitle)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                SleepCountdown(state: state, isStale: isStale)
                    .font(.system(.title, design: .rounded).monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
            }
            if #available(iOS 17.0, *) {
                TimerControlButtons(state: state, isStale: isStale)
            }
        }
        .padding()
    }
}

/// "+15m" / "Stop" controls backed by LiveActivityIntents — they run in the app's process so the
/// timer can be extended or stopped from the lock screen without opening the app.
/// "+15m" is hidden for the end-of-episode timer (you can't extend an episode) AND during the
/// ambient tail (bumping would snap the already-faded bed back toward full volume — a wake-up;
/// the service also drops the intent as a backstop, see SleepTimerService.bumpTimer()), and on a
/// card whose timer is over (`SleepTimerCardFace`). "Stop audio" stays: on a card the app couldn't
/// end, it wakes the app, which ends every card.
@available(iOS 17.0, *)
private struct TimerControlButtons: View {
    let state: SleepTimerAttributes.ContentState
    let isStale: Bool

    var body: some View {
        HStack(spacing: 10) {
            if SleepTimerCardFace(state, isStale: isStale, now: Date()).offersBump {
                Button(intent: BumpSleepTimerIntent()) {
                    Label("15 min", systemImage: "plus")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .tint(arferGold)
            }
            Button(intent: StopSleepTimerIntent()) {
                // Ends the whole session (StopSleepTimerIntent stops every sound), not just the
                // countdown, so the label says what goes quiet.
                Label("Stop audio", systemImage: "stop.fill")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .tint(.white.opacity(0.8))
        }
        .buttonStyle(.bordered)
    }
}

/// Live, self-updating countdown driven off `endDate` so the system ticks it down
/// without the app pushing a per-second update. Once the timer is over it reads 0:00
/// (`SleepTimerCardFace`), never the length it started with.
private struct SleepCountdown: View {
    let state: SleepTimerAttributes.ContentState
    let isStale: Bool

    var body: some View {
        let now = Date()
        if let end = SleepTimerCardFace(state, isStale: isStale, now: now).countsDownTo {
            // `end > now` by the face's rule, so the range can't be backwards.
            Text(timerInterval: now...end, countsDown: true, showsHours: true)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
        } else {
            Text("0:00")
        }
    }
}
