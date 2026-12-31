<!-- owner-state
status: active
deadline_epoch: 1798855200
last_pulse_epoch: 1798722271
last_head: 6290c7a07673751d16c09dc8702063e065468aab
work_in_flight: 0
next_decide_by_epoch: 1798898400
max_quiet_hours: 6
pulse_loop_id: ff3ce5bc-b2ab-43d1-beba-6049570af1af
inbox_loop_id:
worker_loop_ids:
-->
# Tube Timer for iPhone — owner charter

## Outcome
A native iPhone app ("Tube Timer") the parent installs on the kid's iPhone through TestFlight. Kids watch YouTube inside the app, and it applies the Mac app's rules: counts only real watching, sitting limit + dance-party break, daily limit, fun-time allowance, learning/fun/blocked filter, "Ah ah ah" screen with suggestions, earn-time quizzes, bedtime, parent PIN.

## Context
- Repo: github.com/jbellsolutions/tube-timer (public). Work branch: room/build-tube-timer-iphone-app-3sfh. Mac app: app/main.swift. Website: tube-timer.up.railway.app.
- The parent's Mac mini has no Xcode and 14 GB free, so builds run on GitHub Actions macOS runners (.github/workflows/ios.yml).
- iOS can't watch other apps without Apple's Family Controls entitlement, so the app hosts YouTube itself; the parent uses Screen Time to remove Safari/YouTube app.

## Deadline
2027-01-02 (owner default: one week).

## Definition of finished
1. `swift test` in ios/TubeTimerCore passes (rules, schedule, engine).
2. CI builds the app and UI tests pass in the iOS simulator: first-run PIN, parent PIN gate, all kid screens render, locked screen + extra time, a real YouTube video from a blocked channel gets stopped.
3. Screenshots of every screen reviewed.
4. A signed build uploaded to TestFlight (needs the parent's App Store Connect API key + app record), installable on the kid's iPhone.

## Authority
Owner may: write code, push to the work branch, open a PR, run CI, spawn subagents.
Parked for the user's approval: Apple Developer sign-in, creating the App Store Connect app record, TestFlight/App Store submission, merging to main, anything paid.

## Heartbeat
Cloud, same-thread pulse loop (this thread's sandbox + branch): every 2h 8am–10pm America/New_York, gated by gate.sh. Project Conductor CLI isn't reachable from this sandbox, so this file is the task log.

## Milestones
- M1 (2026-12-26): core + app code, CI green in simulator. 
- M2 (2026-12-27): screenshots reviewed, polish, PR open.
- M3 (when key arrives): TestFlight build uploaded and installed.

## Status
active · Next: TestFlight upload as soon as the key arrives; TestFlight waits on the user's App Store Connect key · On track? yes for code; TestFlight at risk until the key arrives

## Milestones status
- M1 DONE 2026-12-26 06:25 UTC: CI run 51908009984 green: 16/16 core tests, 5/5 simulator UI tests; all 10 screenshots reviewed.
- M2 DONE 2026-12-26 06:50 UTC: PR #2 open; fresh-eyes review's 12 findings fixed; CI run 51909577000 green on macos-26/Xcode 26.6 (16/16 core, 5/5 UI, privacy manifest in bundle); screenshots re-reviewed.
- M3 blocked on user: App Store Connect API key + app record.

## Work in flight
- none (code complete; TestFlight waits on the user)

## Parked questions
- TestFlight age rule (raised by review): testers need their own Apple Account and Apple sets age limits; the kid may be under 13. Default: install via the parent's Apple Account in the TestFlight app on the kid's phone. Ad hoc install is the fallback. Reversible; tell the user.
- Intake (asked 2026-12-26 02:40 UTC, decide-by 2026-12-27 14:00 UTC, reversible, defaults apply): deadline 2027-01-02; TestFlight for family (not App Store); iPhone only, iOS 16+; bundle id com.tubetimer.mobile; status via Loops review + push.
- App Store Connect API key (Issuer ID, Key ID, .p8) + Team ID as GitHub secrets, and creating the app record for bundle id com.tubetimer.mobile. Default: none (can't proceed to TestFlight without it). Not reversible-by-owner.

## Decisions
- 2026-12-26 owner-default: native SwiftUI + WKWebView m.youtube.com, built from main (v1.1 rules), not the version-two branch.
- 2026-12-26 owner-default: bundle id com.tubetimer.mobile, iPhone only, iOS 16+.
- 2026-12-26 owner-default: AI filter uses claude-haiku-5-5 (cheaper) instead of the Mac's Opus.

## Later
- Scheduled TestFlight rebuild every ~80 days (builds expire after 90).
- Port the bedtime-override fix to the Mac app.
- Family Controls / Screen Time API integration (needs Apple entitlement request).
- Remote control from parent's phone (phone-app branch relay).
- App Store public release.

## Pulse log
- 2026-12-26 02:20 UTC: core engine + 15 unit tests green on Linux; iOS app, UI tests, CI workflow written; first CI run started.
- 2026-12-26 02:40 UTC: skills loaded; Conductor CLI unavailable → Markdown log. Pulse loop ff3ce5bc created. Intake asked (one batch). CI run 51883024600 queued for a macOS runner.
- 2026-12-26 02:36 UTC: CI run cancelled: GitHub had no macOS arm64 runner (capacity), not a code failure. Re-ran. Plan B if it repeats: macos-15-intel runner label.
- 2026-12-26 03:00 UTC: CI re-run got a runner. App BUILDS in Xcode; 15/15 core tests pass on macOS. UI tests: 1/5 passed (kid screens render, screenshots reviewed: good). The other 4 failed because the UTC simulator was inside bedtime (correct lock), and YouTube showed GitHub's IP a bot check. CI was falsely green (piped to tail) → added pipefail. Found + fixed real bug: a parent couldn't end bedtime early (re-locked next tick; Mac has the same flaw). Added page-reading fallback for video info. Pushed 9b08bb2; waiting on CI.
- 2026-12-26 03:00 UTC pulse: CI run 51886880106 in progress (CI wake set). Wrote ios/README.md. Next: verify UI tests + screenshots.
- 03:03 UTC: run 51886880106 cancelled by my README push (concurrency). Waiting on 51887442773. Lesson: ignore *.md in workflow paths.
- 03:16 UTC: run 51887442773 never got an arm64 runner (2nd capacity failure). Switched to macos-15-intel, ignore *.md.
- 03:39 UTC: Intel run 51889188711: build OK, 16/16 core tests pass; UI runner timed out waiting for accessibility (slow sim). Added sim pre-boot, build-for-testing split, retry once.
- 04:19 UTC: run 51891670799 (Intel): first-run test PASSED; kid-screens failed (20s preview auto-closed before the slow sim showed it); locked + parent tests reached screenshots; log was truncated by tail. Reviewed YouTube home + parent controls screenshots: good. Fix: pin previews in test mode, longer waits, full log artifact.
- 05:06 UTC: run 51895813417: 3/5 UI tests PASS incl. real YouTube video from blocked channel stopped (page fallback works despite bot check), first-run, parent PIN. Kid-screens timed out reading the animated page's huge accessibility tree on slow Intel sim; locked test then couldn't relaunch. Fix: pages report a 'ready' headline marker; test previews hide web AX.
- 06:16 UTC: Intel run 51900678992 hit the 75-min timeout: slow sim snowballed (8/9 failed, launches timed out). Intel abandoned (also unsupported by Homebrew). Back to arm64 macos-15; tests that don't need YouTube skip loading it (-noYouTube).
- 2026-12-26 06:35 UTC: CI GREEN on arm64 (run 51908009984): 5/5 UI tests incl. real MrBeast video stopped via page fallback. Screenshots reviewed; fixed 'Go to channel MrBeast MrBeast is .' text. PR #2 opened. Fresh-eyes reviewer spawned.
- 2026-12-26 06:55 UTC: Fresh-eyes review returned 12 findings, all checked against the code and fixed: timer stopped while scrolling, google.com escape hatch, Off still paused videos during locks, quiz survived bedtime, parent controls stayed open in background, PIN lockout reset on force-quit, fallback could read the previous video, full-screen hid kid screens, missing PrivacyInfo.xcprivacy, Xcode 16 SDK too old for upload (→ macos-26/Xcode 26.6), archive signing (→ unsigned archive + cloud signing at export, key needs Admin). CI running on fb376dc.
- 2026-12-26 06:55 UTC: review fixes verified green on Xcode 26 (run 51909577000). Removed duplicate pull_request trigger. Only M3 (TestFlight) left, gated on user's App Store Connect key (Admin) + app record approval.
- 2026-12-26 13:05 UTC pulse: no user reply yet. Run 51911450965 (workflow-only change) flaked: simulator couldn't quit the app after the live-YouTube test, next launch timed out (same code passed in 51909577000). Renamed real-video test so it runs last. Waiting on user for App Store Connect key.
- 13:17 UTC: run 51951384706: 5/6 attempts fine; party screen flaked (its live YouTube music iframe). Tests w/o YouTube now use the chiptune.
- 13:52 UTC: run 51953173010: party preview still froze AX snapshots (app unresponsive to queries ~57s) → cascade. Tests now close previews 10 s after ready and use plain screen grabs.
- 14:10 UTC: c1b524e GREEN: 5/5 UI tests on first attempt + 16/16 core. Nope/ask/earn grabs look right on iPhone 17e (earn embed shows YouTube's bot check from CI's IP only). Party grab was blank (cold WebKit at 7 s; test still verified TIME'S UP) → 3a37cef adds a second grab at 10 s. App code done; only M3 TestFlight left, waiting on user.
- 14:29 UTC: 3a37cef GREEN 5/5 UI. Party grab now renders (Chicken chiptune, TIME'S UP, activities). Phone wording fixed: 'Phone unlocks in' → 'Dance break ends in' (app can't lock the phone). Waiting on user for M3.
- 14:46 UTC: 6290c7a GREEN 5/5 UI; party grab shows 'Dance break ends in 0:09'. M1+M2 done and verified; M3 TestFlight waits on user (ASC key Admin, Team ID, app record OK).
- 21:00 UTC pulse: no user reply, no repo secrets, PR #2 untouched. Nothing buildable left; M3 blocked on user. Intake defaults lock in Dec 27 9am ET.
- 23:02 UTC pulse: gate's 'repo changed' was my own last_head format (now uses the code-only head the gate expects). No user reply, no secrets. M3 still blocked on user.
- 23:27 UTC: Director asked for loop backoff (max 24h). Same-thread loops can't use --backoff, so idle pulses report `done` with `--next 24h` instead (about daily). `needs-you` only for something new for the user.
- 12-27 13:00 UTC pulse: idle. No reply, no secrets, PR #2 open. Next pulse in 24h.
- 12-28 13:01 UTC pulse: idle. Intake decide-by (Dec 27 9am ET) passed with no reply, so defaults now hold: TestFlight family-only, deadline Jan 2, iPhone iOS 16+, rules from main. No secrets, PR #2 open.
- 12-29 13:02 UTC pulse: idle. No reply, no secrets, PR #2 open. 84h to deadline.
- 12-30 13:03 UTC pulse: no reply, no secrets. 60h to deadline: M3 slips past Jan 2 unless the TestFlight items arrive by Jan 1 (build+upload+processing ~1-2h). Flagged once as needs-you.
- 12-31 13:04 UTC pulse: idle, 36h left. No reply, no secrets. Deadline risk already flagged yesterday.
