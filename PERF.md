# Performance investigation (in progress)

Baseline branch: `perf-baseline`, commit `7453260`. Use reproducible release-build measurements at the recorded commit. Compare equivalent fixtures and cache states, and record accepted changes with their validation beside the baseline.

| Metric | Baseline | After |
|---|---:|---:|
| Synthetic messages / accounts / folders | 50,000 / 3 / 10 per account | — |
| loaded inbox (5,001 messages) | 20.60 ms | — |
| full derived snapshot | 20,796.91 ms | — |
| list regroup: first 60 / rebuild at depth 60, 500, 2000, 5000 | 0.62 / 0.44 / 1.57 / 5.21 / 21.10 ms | — |
| Home getter subset (priority unread + waiting + today) | 75.37 ms | — |
| synthetic cache encode + temporary write | 364.47 ms; 19,202,226 bytes | — |
| main-thread worst stall / hitch count, 20 s scroll + backfill | Not yet measured | — |
| folder switch / backfill throughput | Not yet measured | — |
| search while indexing / idle | Not yet measured | — |
| Existing cache.json bytes | 43,529,089 | — |

`xcrun xctrace` is unavailable with the active developer tools. Signpost subsystem: `com.sharad.boop.perf`; `AM_PERF=1` enables a 16 ms main-run-loop timer. Its log reports delayed timer callbacks beyond 16 ms; these are scheduling-delay estimates, not definitive frame hitches, and active section is currently unknown. Logs are in `~/Library/Application Support/Boop/perf-metrics-v1.log`. No scroll/backfill benchmark or time profile has yet been run.

## Diagnosis from source (not yet established as the cause of the observed session)

- Inbox defaults to `.primary` (`MainUI.swift` ListTab state), and its primary view reads the classified primary bucket. Home's recent inbox reads the unfiltered inbox. Automated/bulk classification can therefore put a message in Recent inbox but not the default Inbox tab. Whether this explains the screenshot needs a controlled test; snapshot and throttled publication can also produce temporary divergence.
- Home `scopedErrors` includes each selected account's `errors` or `backfillErrors`; any nonempty value produces “Sync needs attention”. Backfill without an error displays “Indexing mail history”. The cause and persistence of the screenshot's error are unknown without its Details.
- Home shows at most four recent important unread messages (14-day limit) and three waiting replies. The total is the length of those displayed arrays. Waiting candidates come from sent messages older than the configured follow-up days (default 3) and at most 21 days old, primary and not automated, non-forwarded, with at least one parsed recipient outside own accounts, and the latest cached message in the thread must be the sent message. To/Cc parsing and incomplete account/thread metadata need controlled tests before identifying why a specific self-sent example passed. Delivery bounces are not a separate attention category.
- Inbox/account badges use `unseen` (unread); smart-label sidebar counts use total classified messages; Home smart-label subtitle uses total and its chip uses unread. Home attention counts the bounded displayed rows; received-today counts cached inbox items in scope. These are not uniform definitions.

## Partial synthetic benchmark

Run `./build.sh` then `./.build/release/AckMail --bench`. The isolated model does not start sync or write to the live search index. It generates 50,000 messages across three accounts and ten folders per account, including self-sent, bounce, bulk and read/unread examples. It does not yet simulate realistic multi-message threads, actual SwiftUI pagination/scroll, backfill publishing, or search contention. No network throughput is measured. The folder test currently measures the 5,001-message inbox, not a confirmed largest-folder path. Its cache save metric is synchronous synthetic encoding and temp-file write, not the production async queue.

One release run: inbox phase 883.89 ms, cache traversal 261.19 ms, waiting-reply phase 503.72 ms, sorting/label phase 19,123.38 ms; total snapshot 20,796.91 ms. Thus label phase dominates **this synthetic run**, not a captured real-world scrolling profile. Timings are single samples, not medians. A reproducible full benchmark and repeated measurements remain outstanding.

## List regroup baseline (linked-thread fixture)

Release run on the same 50,000-message synthetic fixture after adding linked references: full snapshot 21,519.19 ms; inbox phase 869.59 ms; cache phase 282.07 ms; waiting phase 524.07 ms; sorting/labels phase 19,780.95 ms; inbox sort 21.22 ms; Home getter subset 76.24 ms; synthetic encode/write 353.79 ms. The list test invokes the production flat-row builder on a sorted all-folder synthetic source after the snapshot has warmed classification caches. Full-prefix rebuild time is 0.62 ms for 60 rows and 21.10 ms for 5,080 rows. This is a single sample, not a frame-time trace or a true incremental append. Real SwiftUI rendering, scroll/backfill hitches and network backfill remain unmeasured.

## Headless main-actor simulation

A 20.02 s synthetic run invoked the real flat-row builder at varying depths and `rebuild()` approximately every 2.5 s, while the detached snapshot worker ran. It recorded 654 passes, 8 publications, maximum wake delay 103.87 ms, accumulated wake delay 9,534.07 ms, and 229 delays above 16 ms. This is **not** a frame-rate measurement: it is a headless scheduling simulation without SwiftUI rendering, actual cache mutations, real network traffic, or Instruments. Each delay compares successive wakes against the requested 16 ms sleep, so it includes time spent doing the preceding work and scheduling delay.

In the same run, cold snapshot was 25,373.23 ms (labels/sorting phase 23,322.40 ms), while subsequent warmed snapshot label phases were 529–667 ms. Cache warmth materially changes the comparison; future tests must compare like with like. Row rebuild at 5,080 visible messages was 32.46 ms in this run. Full fixture comparison tests and real scrolling/backfill profiling are still required.

## Loopback IMAP backfill baseline

Run `python3 Tests/backfill_bench.py` (fixture binds `127.0.0.1:11441` and refuses to bind if the port is occupied). It runs the release binary's real backfill implementation against the existing 235-message mock; no account credentials or external servers are used. One run: 235 messages, 3 batches, 58.15 ms, 4,041 messages/s, 3 connections, 3 EXAMINE commands, 3 UID SEARCH ALL commands, 3 UID FETCH commands. With `AM_BENCH_COMMAND_DELAY_MS=20`, one run was 414.85 ms / 566 messages/s with the same counts. The delay is an artificial server delay per command, not a measured network RTT. Both are single samples on a small synthetic mailbox, not a real-provider throughput benchmark. No after value exists.

The default Inbox tab is `.primary` (`MainUI.swift`), while Home uses `homeRecentInbox` without that category filter (`AppModel.swift`). `MailClassification.decide` explicitly classifies a Delivery Status Notification as `.updates`; therefore a bounce can appear on Home while absent from the default Primary list. This proves a code path for the reported discrepancy; it does not prove that all missing Today messages were caused by this filter or eliminate snapshot staleness as another cause.

## Bounded parallel classification experiment

Using the same 50,000-message synthetic fixture and release build, the prior isolated cold label phase was 20,426 ms. With four bounded classification workers, two cold runs measured 7,071 ms and 7,336 ms; total snapshots were 8,795 ms and 9,123 ms. The workers process all messages and merge batches in the original order. The baseline was one sample, so these figures are directional, not a statistical estimate. The headless scroll simulation did not measure the incremental SwiftUI pagination path and showed no clear improvement; real rendering and live-provider sync remain unmeasured. Loopback backfill fetched 235 messages in 61.79 ms (three batches); it is not a live network measurement.

## Home priority rendering, live sample

On the user's running app, a 1 ms process sample during repeated Home scrolling showed a 3,341-sample main-thread stack in HomeView rendering, dominated by repeatedly computing latestUnread and promotional classification. The unread importance decisions are now produced in the existing background inbox snapshot and the Home getter applies only the account, visibility, and age filters. A repeat sample during the same 22 scroll actions showed 27 samples in HomeView rendering, with no latestUnread classification on the sampled main-thread stack. These are two individual process samples, not a frame-rate measurement; background sync conditions differed. The local model test passed and the attention item shown on Home matched before and after.

## Current synthetic recheck

Two sequential release `--bench` runs on the current working tree reported snapshot times of 669.68 ms and 631.01 ms, with first reported label phases of 398.84 ms and 400.80 ms. The benchmark also runs a headless scrolling simulation; its maximum wake delays were 48.36 ms and 49.07 ms. These are synthetic scheduling measurements, not observed SwiftUI frame times. The current fixture and cache behavior differ from the earlier baseline, so these figures do not establish a comparable speedup. Live rendering, live-provider network behavior, startup, and search contention remain unmeasured.

## Running-app idle spot check

On 2026-12-02, a single five-second `sample` of the already-running installed app reported a 236.4 MB physical footprint (354.2 MB peak) and showed the main thread predominantly waiting in the AppKit event loop. This was an uncontrolled idle snapshot of the installed binary, not the current uninstalled working-tree build, a leak test, an interactive frame trace, or a CPU utilization benchmark. `xcrun xctrace` is unavailable with the active developer tools. Startup latency, SwiftUI interaction, energy impact, and live network workload remain unverified.
