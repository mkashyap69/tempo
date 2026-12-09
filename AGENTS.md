# AGENTS.md

Instructions for any coding agent working on Tempo. The full project rules are in `CLAUDE.md`; read it first. This file adds the release rules every change must follow.

## Versioning

Every change that ships in the app gets a new version, so a build on a phone can be told apart from the one before it.

- The version lives in two places that must match: `version:` in `app/pubspec.yaml` (`MAJOR.MINOR.PATCH+BUILD`) and `appVersion` / `appBuild` in `app/lib/src/core/version.dart`. `app/test/version_test.dart` fails if they differ.
- **Every commit that changes the app** (code, copy, assets) bumps both:
  - `BUILD` goes up by 1, always.
  - `PATCH` goes up by 1 for a fix or small change; `MINOR` goes up (PATCH back to 0) for a new screen, feature or phase; `MAJOR` stays 0 until the public release.
  - Docs-only or test-only commits don't bump.
- `appUiLabel` in `version.dart` names the UI generation (`v3 UI`); change it only when the UI generation changes.
- The version shows at the bottom of You (`Tempo 0.3.0 (2) · v3 UI`) and is in every feedback report.
- Put the new version in the commit message's first line, e.g. `0.3.1+3: Plan changes undo shows the days it restores`, and in the `docs/decisions.md` line for the change.

### History

| Version | What changed |
| --- | --- |
| 0.0.1+1 | Everything before versioning (v2 UI) |
| 0.3.0+2 | v3 UI: tabs Today · Train · (+) · Health · You, the call word, Body check, Plan changes with Undo, Privacy ledger, onboarding question, "If it feels wrong", after-session story, experiment suggestions; the version shown in You |
| 0.4.0+3 | Today and Health rebuilt to the v3 canvas: rings, call card, today's move, your day so far, one insight, the week; Health opens on Body check, then moments, Tempo Age, sleep, at a glance and Discoveries, with the charts one level down under Trends |
| 0.5.0+4 | Train rebuilt to the v3 canvas: the week as a Monday–Sunday agenda with change notes and status, plan changes summary, goal, strength freshness, quick start chips, cardio load |
| 0.6.0+5 | Session page: Start with Move or skip in the footer, Why this today above how; visual pass to the canvas System board: 14 px between cards on Today, Train and Health, the (+) as a rounded square; Today without the workouts list, the morning check-in folds yesterday's questions into one line; insights and experiment ideas only for habits you log |
| 0.6.1+6 | Today lighter: Your day so far and Yesterday, quickly are off Today (the journal is under (+) → Check in) |
| 0.7.0+7 | Today: Next up card under the plan — strain left and what fills it before 15:00, tonight's bedtime and tomorrow's forecast after |
| 0.8.0+8 | Coach quick replies on the call card: Short on time (with a time row), Feeling flat, Up for more; preview, Use this or Keep my plan, Undo |
| 0.9.0+9 | The coach asks before changing the plan: Coach suggests on Today with Accept / Keep my plan; unanswered, it applies at its deadline |
| 0.10.0+10 | The coach replies after a session: rate the effort and it answers, with what it will do next |
| 0.11.0+11 | Plan next week with me: busy days and the long day for next week only, with a live preview; on Train from Friday and on Today on Sundays |
| 0.12.0+12 | Health to the canvas: sleep, fitness, weight and blood tiles; a 30-day chart with your normal on Any number, explained; Discoveries as its own screen with effect bars; Week in review tells the week (recovery and sleep vs last week, win of the week, one thing for next week) |
| 0.13.0+13 | Train to the canvas: This week · Goal · Fitness · History switcher; session Other options for today (easier, harder, the same work in another sport); After the session shows the heart-rate drop; Goal predicts your finish from your race time with the block as a bar |
| 0.14.0+14 | Background sync: every hour instead of every 3 hours; on iPhone, Apple Health wakes Tempo when it has new data; widgets refresh after every background run; the band gets a second try on Android; You → Sync health shows the last background runs and each setting that stops them, with a tap to fix; the battery ask comes back every 14 days (3 times at most) |
| 0.14.1+15 | Merged main: algo 13 (recovery's load against your usual hard day, the sleep normal held at your need) and lean mass from profile weight and waist when no scale writes body fat |
| 0.15.0+16 | Your focus for 90 days: Tempo ranks what holds you back most (bedtime spread, sleep against need, strength missing, moderate minutes, a blood marker out of range), you pick one; a card under the call on Today and on Health, a focus screen with the measure week by week; a sleep focus starts the 21-day sleep plan and the bedtime nudge, a strength focus adds two lift days; insights stick to the focus |
| 0.16.0+17 | Balance check and seasons: five kinds of fitness scored 1–10 from your workouts (mobility self-rated) in Health → More; four 12-week seasons, lowest area first, after any race; a season changes the week's lift days, hard sessions and sports; Train shows the season you're in |
| 0.17.0+18 | Rough-night plan: after a night 90+ minutes under your need, or 2+ hours late and short, Today shows five steps under the call (up at your usual time, read from sleep; daylight early; a lighter day; a 20-minute nap before 15:00; bed at your usual time) and a Nap window notification in the early afternoon |
| 0.18.0+19 | Check-ups and the focus review: Health → More → Check-ups lists the 12-minute run test, blood test, strength test (every 3 months), weight and waist (monthly) and an optional body scan (yearly) with due dates; the blood date comes from Blood markers, the rest you mark done. At the end of a focus, a review shows the measure and recovery before and now, a verdict, and starts the next candidate or keeps it 30 more days |
| 0.19.0+20 | Cut-offs tested on you: the check-in shows last caffeine and last meal against their cut-offs (14:00; 3 h before your usual bed) and what your own nights say about late meals, late caffeine, morning daylight and late workouts; a new automatic entry, Meal close to bed, comes from your logged last meal; a quiet Morning daylight notification when you track daylight |
| 0.19.1+21 | Tests no longer depend on the day or the hour: Today's data reads the same clock as Today's layout (tests pin it), the band explorer's 30-day window uses its own clock, and eight tests that failed on some days were fixed (rest-day Wednesdays, early-morning runs, dated fixtures, lines v3 removed from Today) |
| 0.20.0+22 | You regrouped for v3: a profile card (Edit opens About you), then Training (with Goal, Your focus and Seasons), Coach (notifications and quiet hours, check-in questions, the plan's rules), Your data (source, sync health, band settings when the band is the source, background sync, check-ups, privacy, backups, export) and one Developer row; quiet hours you set, and a preview of the morning notification |
| 0.20.1+23 | Coach and notifications shows times like the rest of the app (7:00 am): the preview, quiet hours, the slots and their picker |
| 0.21.0+24 | Tempo Air (Air UI): screens rise in a sheet over a sky that follows the hour (dark sky in dark mode, pale sky in light), numbers float in frosted glass; Today's hero carries the call word, its reason and the three rings in a glass circle with Sleep / HRV / Strain pills; detail screens lift their header and number onto the sky; a floating tab bar pill; Start or log as a session card and tiles; widgets on the sky with the call word; the morning notification leads with the call ("Push today — primed at 78%") |
| 0.21.1+25 | Air fixes from the phone: the status bar is frosted sky instead of a solid band; no grab handle on the sheet (it doesn't drag); Train's This week · Goal · Fitness · History switch in place; the medium widget gives the call room (fixed ring columns, a short stale word) |
| 0.21.2+26 | Live workouts in Air: walks and runs on the sky with glass buttons and title; rides' heart-rate card and the strength strip frosted |
| 0.21.3+27 | Start sheet fix: log tiles and sport pills stand out from the sheet; chips size to their label instead of filling the row |
| 0.21.4+28 | Today's sync line: the spinner draws a faint full ring under its arc so it no longer looks cut off, and the line sits in the sheet instead of being nudged up into its edge |
| 0.21.5+29 | Status bar on Air pages: nothing drawn there at rest, so the sky runs unbroken to the top edge; a frosted bar fades in only once the page scrolls |
| 0.21.6+30 | Earlier days in Air: Yesterday and the days before on the sky like Today — the day's call, glass rings and numbers, glass ‹ › — with the plan, workouts and timeline in the sheet |
| 0.22.0+31 | Air step 1: Workout detail, Night detail, Stress and the Day timeline put their headline on the sky — the session and its duration, zones and strain; the night's length and to-sleep, wake-ups, awake; the day's stress average with glass ‹ ›; the day's sleep, steps and workouts — each in its own sky colour |
| 0.22.1+32 | Air step 2: the Week story full-screen on the sky (a tint per page, glass close, Back and facts, the big number light) and the Why sheet with the call on a card in its tone, the signals as rows with a dot, and What would change it framed in the tone |
| 0.22.2+33 | Air step 3: about 20 more pages lift their lead (intro line, coach title, headline card) onto the sky; Learn cards float on the sky with a glass close; Pairing on the sky like onboarding; every bottom sheet gets the hour's sky glowing at its top and a 30 px top radius |
| 0.22.3+34 | Headlines on the sky for the last ten pages: Calendar (this month's average and primed/steady/low days), Journal (check-ins, asked, automatic, yesterday), Strength log (sets, lifts, volume, rest), Library and lift history, Goal setup (steps and question), Feedback (topic chips), All insights, Sleep plan (day of 21, kept, week, today), Biomarker (reading and years), Activity detail (title and strain, avg and max HR), Weekly report (the card) |
| 0.22.4+35 | Today before last night is in: after midnight the sky says Tonight · Sleep with “In bed by …” or “Past bedtime”, the rings' centre shows tonight's sleep need, and the glass numbers are bedtime, need and yesterday's strain; the sheet leads with Tonight and drops the feel question and the call card. In the morning before a sync it says Last night · Not in yet with a Sync chip, and the duplicate call card goes |
| 0.23.0+36 | Health and You redesigned (canvas “Health & You v2”). Health opens on Tempo Age: a gauge from ten years younger to ten older with a tick at your age, the age large, one line on how much younger, the month's change and pace; then four glass areas (Sleep, Heart, Activity, Fitness) each with a state word against your 30-day normal, a 7-day line and its years on Tempo Age, and the biggest lever. Below: how today connects (last night → recovery → today's target), the week as dots, focus, what moves your numbers, and chips for the rest (All your numbers, check-ups, trends, calendar, baselines, balance, blood). Each area opens a page with 14 days against your normal, what it did to today's recovery, its Tempo Age levers and its screens; the body check lives under Heart, the sleep plan under Sleep. You: profile on the sky, search over every setting, one card for what needs a look, then six categories (You and goals, Training, Coach and reminders, Health data, Privacy and backups, Help and app), each a page of small groups. |
| 0.23.1+37 | Starting a workout opens it full screen. The live screen was opened before the session existed (start() reads the database, in a background isolate on the phone, and may ask for location first), saw no session on its first frame and closed itself, leaving only the minimised bar. openLive now opens it as soon as the session exists (on the band that is “connecting”, so it doesn't wait for the band). |
| 0.23.2+38 | The + sheet opens at once during a sync. It used to wait for the quick-start sports (a workouts query, then Today), and a sync holds the database and recomputes Today, so the tap gave only the haptic until the sync ended. The sheet now opens straight away; the quick-start row shows the last list (or the sports you like) and updates when the query returns. |

Add a row with every bump.

## Seeing a change on a phone

The phone runs the build that was last installed. After pulling a branch, rebuild and reinstall (`flutter run --release` from `app/`, or the platform's release build); check the version at the bottom of You to confirm the phone has it.
