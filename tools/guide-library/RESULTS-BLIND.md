# Blind accuracy test, 23 December 2026

20 cars the tool had never seen. The tool was frozen first and did not change during the test. Each car was read twice. Every answer was then compared with the carmaker's own guide.

## Score

| | Right | Wrong | Arguable |
|---|---|---|---|
| Mileage answers (101) | 97 | 2 | 2 |
| All answers (224) | 218 | 2 | 4 |

- Mileages: 96% clearly right, 98% if the arguable ones count as right.
- All answers: 97% clearly right, 99% if the arguable ones count as right.
- Guide found: 16 of 20 cars. The other 4 returned "no guide", not guessed schedules.
- Two runs: no mileage or due date differed. Only side notes and "estimate" labels did.

## Wrong

| Car | Service | Tool said | Guide says |
|---|---|---|---|
| 2018 Mazda CX-5 2.5L | Engine air filter | every 30,000 | every 22,500 |
| 2018 Mazda CX-5 2.5L | Drive belt check | every 30,000 | every 22,500 |

Both AI readers placed the marks one column too far right, in both runs. The code check only confirmed that 30,000 appears on the page, not that the mark sits under it. The answers were not labeled as estimates.

## Arguable

- **2019 Subaru Forester, fuel filter:** first change at 72,000 is right. The tool repeats it every 72,000; the guide's repeat rule points to every 120,000.
- **2020 GMC Acadia, engine air filter:** 45,000 is right only without the dashboard filter monitor. The tool left out that condition.
- **2020 VW Tiguan, differential:** the tool listed the front differential lock (every 3 years) and left out the all-wheel-drive clutch fluid (also every 3 years).
- **2020 VW Tiguan, timing belt:** the tool said not scheduled. The guide lists a toothed-belt check at 180,000 for the Tiguan, though it may not apply to this engine.

## No guide found

2019 Hyundai Santa Fe, 2017 Kia Sorento, 2017 Mercedes GLC300, 2018 Lexus RX 350.

- Hyundai and Kia: the manual addresses the tool tried returned errors.
- Mercedes: manuals were found, but the tool judged that they have no full mileage schedule.
- Lexus: the search found the 2017 and 2019 schedules, but not 2018.

## Same mistake in the 74 finished cars?

Mark positions were measured by code wherever the table allowed it: 116 answers matched, and no confirmed column mistake was found. Most other answers could not be measured this way, because the guide uses sentences, web pages or a table layout the check could not read.
