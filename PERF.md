# Performance investigation (in progress)

Baseline branch: `perf-baseline`, commit `7453260`. Measurements must use `./build.sh` release builds. No performance fixes have been accepted yet.

| Metric | Baseline | After |
|---|---:|---:|
| Synthetic messages / accounts / folders | Not yet measured | — |
| loaded largest folder | Not yet measured | — |
| full derived snapshot | Not yet measured | — |
| first 60 rows / append at 60, 500, 2000, 5000 | Not yet measured | — |
| Home computation | Not yet measured | — |
| cache encode/write time | Not yet measured | — |
| main-thread worst stall / hitch count, 20 s scroll + backfill | Not yet measured | — |
| folder switch / backfill throughput | Not yet measured | — |
| search while indexing / idle | Not yet measured | — |
| Existing cache.json bytes | 43,529,089 | — |

`xcrun xctrace` is unavailable with the active developer tools. Signpost subsystem: `com.sharad.boop.perf`; `AM_PERF=1` enables a 16 ms main-run-loop timer. Its log reports delayed timer callbacks beyond 16 ms; these are scheduling-delay estimates, not definitive frame hitches, and active section is currently unknown. Logs are in `~/Library/Application Support/Boop/perf-debug.log`. No scroll/backfill benchmark or time profile has yet been run.

## Diagnosis from source (not yet established as the cause of the observed session)

- Inbox defaults to `.primary` (`MainUI.swift` ListTab state), and its primary view reads the classified primary bucket. Home's recent inbox reads the unfiltered inbox. Automated/bulk classification can therefore put a message in Recent inbox but not the default Inbox tab. Whether this explains the screenshot needs a controlled test; snapshot and throttled publication can also produce temporary divergence.
- Home `scopedErrors` includes each selected account's `errors` or `backfillErrors`; any nonempty value produces “Sync needs attention”. Backfill without an error displays “Indexing mail history”. The cause and persistence of the screenshot's error are unknown without its Details.
- Home shows at most four recent important unread messages (14-day limit) and three waiting replies. The total is the length of those displayed arrays. Waiting candidates come from sent messages older than the configured follow-up days (default 3) and at most 21 days old, primary and not automated, non-forwarded, with at least one parsed recipient outside own accounts, and the latest cached message in the thread must be the sent message. To/Cc parsing and incomplete account/thread metadata need controlled tests before identifying why a specific self-sent example passed. Delivery bounces are not a separate attention category.
- Inbox/account badges use `unseen` (unread); smart-label sidebar counts use total classified messages; Home smart-label subtitle uses total and its chip uses unread. Home attention counts the bounded displayed rows; received-today counts cached inbox items in scope. These are not uniform definitions.
