# Design → code

The source of truth for the UI is the Tempo design canvas
(claude.ai artifact `CtNEKWWnbaHpY5infsKrWd`, 45 boards on 8 pages). This maps
each board to the code that implements it.

## Brand & system

| Board | Code |
| --- | --- |
| 01 Brand (mark, lockup, app icon, splash count-in) | `design/components.dart` (`TempoMark`, `TempoLockup`), `app.dart` (`Splash`), `tools/brand/make_icons.py`, Android `res/drawable/*`, iOS `LaunchScreen.storyboard` |
| 02 Colour tokens | `design/tokens.dart` (`TempoColors`, `TempoScales`) |
| 03 Type, space, shape, motion, haptics, icons | `design/type.dart`, `design/tokens.dart` (`TempoSpace`, `TempoRadii`, `TempoMotion`), `design/components.dart` (`TempoHaptics`), `design/icons.dart` |
| 04 Components — data | `design/meter.dart` (`ScoreMeter`, `TargetMeter`, `TickRow`, `TargetStrip`, `DeviationBar`, `SegmentBar`, `IntervalBars`), `design/chart.dart`, `screens/recovery.dart` (`RecoveryTrend`), `screens/sleep.dart` (`Hypnogram`), `screens/coach.dart` (`WeekBars`, `MiniLoad`) |
| 05 Components — UI | `design/components.dart` (buttons, badges, banner, segmented, chips, switch, yes/no, field, toast, sheet, empty states), `app.dart` (four tabs + centre start / log button) |

## Screens

| Board | Code |
| --- | --- |
| Today (dark, light, motion, all states) | `screens/today.dart` (phases), `screens/today_parts.dart` (check-in, call, not today, day progress, learning, lesson, night 14, welcome back, week row, tomorrow, tonight line), `screens/highlight.dart` (today's insight, Monday card, Discoveries), `screens/shared.dart` |
| 13 Coach home (+ states) → Train tab (This week / Goal; v3) | `screens/coach.dart` |
| Flow redesign mock-ups (claude.ai artifact `3UEgT7p95NrLJxX5REjemB`) | Today phases as above; Plan `screens/coach.dart`; start / log sheet `screens/nav.dart` (`showStartSheet`); Progress `screens/trends.dart` (tab mode); Week in review `screens/weekly_review.dart`; You `screens/settings.dart` |
| 14 Cardio load (+ explainer sheet, all four statuses) | `screens/cardio_load.dart` |
| 15 Suggested workout | `screens/workout_detail.dart` |
| 16 Weekly plan | `screens/weekly_plan.dart` (`WeekPlanBody`, inside Plan) |
| 17 Learn, Learn cards | `screens/learn.dart` |
| 1 Onboarding (8 steps) | `screens/onboarding.dart` |
| 2 Pairing (scan → success, wrong key, not found, busy) | `screens/pairing.dart` |
| 4 Recovery detail (primed, low, calibrating) | `screens/recovery.dart` |
| 5 Strain detail | `screens/strain.dart` |
| 6 Sleep detail | `screens/sleep.dart` |
| 7 Live workout (guided, open, paused, summary + RPE) | `screens/live_workout.dart`, `state/live_session.dart` |
| 8 Trends | `screens/trends.dart` |
| 8a Day timeline | `screens/day_timeline.dart` |
| 8b Activity detail | `screens/activity_detail.dart` |
| 8c Night detail | `screens/night_detail.dart` |
| 8d Stress detail | `screens/stress.dart` |
| 8e Baselines | `screens/baselines.dart` |
| 8f Calendar | `screens/calendar.dart` |
| 8g Insight detail | `screens/insight_detail.dart` |
| 8h Data health | `screens/data_health.dart` |
| 9 Journal (check-in, insights, locked) | `screens/journal.dart` |
| 10 Weekly report + share card | `screens/weekly_review.dart` (Week in review), `screens/weekly_report.dart` (share card) |
| 11 Profile & settings | `screens/settings.dart` |
| 12 Widgets | Android `kotlin/.../TempoWidgets.kt` + `res/layout/tempo_widget_*.xml`; iOS `ios/TempoWidget/`; data from `core/home_widgets.dart` |
| Design boards review (D1: every kind of day, reveal and moments, details, native touches, beta) | Move or skip `screens/move_skip.dart`; reveal, earlier days and moments `screens/today_more.dart`; rings explainer `screens/today_charts.dart` (`showRingsExplainer`); Week story `screens/week_story.dart`; Feedback `screens/feedback.dart` |
| States × screens | rules applied per screen; covered by `app/test/screens_test.dart` |

## Tempo Air (claude.ai artifact `RpsFfNG6RCa1ZBTYDuhowQ`, 0.21.0)

The Air canvas restyles v3; v3's boards below still define content.

| Board | Code |
| --- | --- |
| System: sky, glass, sheet, tab bar | `design/air.dart` (`AirSky`, `AirFrame`, `Glass`, `GlassChip`, `GlassStats`, `AirSheet`, `AirHero`, `PlayButton`), `design/tokens.dart` (`airTheme`, `airLightTheme`), `TempoPage(hero:, heroCount:)`, `app.dart` (`_NavBar`) |
| Today | `screens/today_air.dart` (`AirTodayHero`), `TodayRings(air: true)`, `CallCard(showWord: false)` |
| Recovery, Sleep, Strain, Tempo Age, Fuel, Insight, Week | each screen's `TempoPage(heroCount: 2)` |
| Train, Health, You | `screens/coach.dart`, `screens/trends.dart`, `screens/settings.dart` (`heroCount`) |
| Live run / strength, Summary | `screens/live_workout.dart` (sky behind the session; `_Summary` hero) |
| Start / Log | `screens/nav.dart` (`showStartSheet`) |
| Welcome | `screens/onboarding.dart` (sky behind every step) |
| Lock screen, widgets, notification | `android/.../TempoWidgets.kt` and `res/layout/tempo_widget_*.xml`, `ios/TempoWidget/TempoWidget.swift`, `core/home_widgets.dart` (`call_word`, `call_line`), `core/coach_notifier.dart` (brief), `core/notifications.dart` |

## v3 (claude.ai artifact `EJZX9kuSQtciU4a9ta8MTy`)

| Board | Code |
| --- | --- |
| Today: call word, Why this call | `screens/today_parts.dart` (`CallLine`), `screens/today.dart` (`showWhySheet`, `CallLadder`), `scoring` `callWord` / `callShift` |
| Train tab, Plan changes | `screens/coach.dart`, `screens/plan_changes.dart`, `core/plan_changes.dart` |
| Health tab: Body check, any number explained | `screens/body_check.dart` (`BodyCheckCard`, `MetricScreen`, `NormalStrip`), `core/metric_info.dart`, `scoring` `normalBand` |
| Privacy and network calls | `screens/privacy.dart`, `core/net_ledger.dart` |
| Plan changes Undo | `core/plan_changes.dart` (`undoPlanChange`, `undoSkip`), `screens/plan_changes.dart` |
| Session: if it feels wrong; after the session | `screens/workout_detail.dart`, `scoring` `feelsWrong`; `screens/live_workout.dart` (`_Summary`, `_NextCard`), `core/session_story.dart` |
| Discoveries: experiment so far, try next | `screens/journal.dart` (`experimentSoFar`), `screens/highlight.dart` (`DiscoveriesSection`), `scoring` `experimentSuggestions` |
| What brings you here (onboarding) | `screens/onboarding.dart` (goal step), `core/today.dart` (`sampleCall`) |

## Flows

| Flow | Code |
| --- | --- |
| Pairing | `screens/pairing.dart` |
| First-week calibration | `scoring` (`calibrating`, 14 nights), `core/today.dart` (`nights`), Today / Coach / Recovery calibrating states |
| Morning plan adaptation | `scoring/lib/src/coach.dart` (`dayState`, `adaptWeek`), `core/coach_service.dart` (`adaptToday`, run from `afterSync`) |

## Where the design is approximated

- Glyphs ▲ ■ ▼ ⚠ aren't in Geist; the platform's fallback font draws them.
- Charts are drawn in the design's 520-unit view box and scaled, so stroke widths scale with screen width.
- The design's sample numbers are replaced by your data; empty states appear where data is missing.
