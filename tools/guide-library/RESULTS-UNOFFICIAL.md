# Fallback test: dealer and repair sites (2026-12-23)

Tool: `find_unofficial.py` (rules locked before the 16 cars, checksums in `work/unofficial-frozen.txt`). Grading: `grade_unofficial.py`.
Cars: `cars-unofficial.json`, the 6 no-guide cars and 10 cars with a hand-checked carmaker schedule. Not connected to the app or database.

Rule: show a mileage only if 2+ independent sites agree, one is a dealer or established site, and two thirds of all sites with a number agree.

## 10 cars with a carmaker schedule

| | Run 1 | Run 2 |
|---|---|---|
| Mileages shown | 44 | 46 |
| Same as the carmaker | 34 (77%) | 34 (74%) |
| Carmaker gives a different mileage | 3 | 1 |
| Carmaker doesn't schedule it | 3 | 6 |
| Carmaker uses a dashboard reminder | 4 | 5 |

The carmaker gives 78 mileages for these cars, so the fallback found 34 of them (44%).

Misses: brake fluid (Cruze, CX-5, Escape), transmission fluid (CX-5, Forester), differential fluid (Forester), fuel filter (Escape), drive belt (Escape, Soul), and Honda/Chevrolet dashboard-reminder items.

Seven main services only (oil, tires, cabin filter, engine air filter, spark plugs, coolant, brake inspection): 34 shown in each run, 30 the same as the carmaker, 0 different mileages, 4 dashboard items. This cut was chosen AFTER seeing the results, so it needs a test on new cars.

## 6 cars with no guide

Answers shown, run 1 / run 2: Elantra 5/5, Sportage 5/5, Mercedes C300 3/3, Acura RDX 2/3, Santa Fe 2/3, K5 1/1. No carmaker schedule to check them against.

## Repeatability

Across all 16 cars and 14 services: 60 answers the same in both runs, 8 shown in only one run, 0 changed to a different number.

## Limits

- Run 1 first lost 52 pages because four copies ran at once and hit the search service's request limit. They were reread with the same locked rules, and the figures above are after that. Run 2 lost none.
- Many car-data sites likely copy the same underlying data, so "independent" is not certain.
- Large sites such as KBB often refused the tool; it did not try to get around that.
- Checked by Claude only.
