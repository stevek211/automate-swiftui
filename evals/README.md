# Schedule lookup eval

Measures how trustworthy the Perplexity maintenance-schedule lookup is:

- **Repeatability** — look the same car up several times; do the runs agree?
- **Accuracy** — for cars you have checked by hand, do the runs match?

It compiles the app's real lookup code (`AIMaintenanceAnalyzer.swift`, the schedule math and
the timeline builder), so any change to the prompts or parsing is picked up on the next run.
Only analytics and notifications are stubbed (`runner/Stubs.swift`).

## Running

```bash
python3 evals/schedule_eval.py run
```

That looks up every car in `cars.json` three times. Each lookup makes up to ~7 Perplexity
calls (roughly $0.25) and takes a few minutes; the script shows the total and asks first.

```bash
python3 evals/schedule_eval.py run --only bmw civic --runs 5   # some cars, more runs
python3 evals/schedule_eval.py score evals/results/<folder>     # re-score without new lookups
```

Needs Xcode's `swiftc` and a Perplexity key in the `PERPLEXITY_API_KEY` environment variable (the eval calls Perplexity directly; the app goes through the `perplexity` Edge Function).

## Output

`evals/results/<timestamp>/report.md`, plus per car:

- `run-N.json` — the schedule as the app would show it (resolved intervals, timeline)
- `run-N.raw.json` — the raw schedule Perplexity returned (what the app caches)
- `log.txt` — every prompt reply and the pages that were read

## Accuracy: adding hand-checked cars

Copy `golden/_template.json` to `golden/<car folder name>.json` and fill in only the
services you have checked against the owner's manual or the maker's maintenance guide.
The Accuracy column stays `-` for cars without a file.

## Reading the report

| Column | Meaning |
|---|---|
| Repeatability | Share of runs giving the most common answer, averaged over the core services. 100% = identical every time. |
| Accuracy | Core services matching the hand-checked file, over all runs. |
| App-estimated | Items where the lookup gave no interval and the app filled in a typical one. |
| Duplicates | Items repeating a service already in the same run. |

Core services are matched by name (see `CORE_RULES` in `schedule_eval.py`); everything else
is listed as "other" and only checked for whether every run returned it.
