# Final accuracy test, 23 December 2026

40 cars chosen by the user: 34 the tool had never seen (the deciding score) and 6 repeats from earlier tests (scored separately). The tool was frozen first; the file checksums still matched afterwards. Each car was read twice. Every answer was compared with the carmaker's guide by Claude, not by a second person.

One rerun: in run 2 the 2019 Mazda3 failed because an AI service gave no usable answer. It worked on the automatic retry with the same tool.

## Score, new cars (run 1)

| | Right | Wrong | Arguable |
|---|---|---|---|
| Mileage answers (193) | 192 | 1 | 0 |
| All answers (392) | 390 | 1 | 1 |

- Mileages: 99.5% right. The bar was 98%. **Passed.** Earlier tests: 96%, then 90%.
- 27 of the 28 new cars with a guide have every mileage right. No whole car was wrong.
- Guide found: 28 of 34 new cars (82%). The other 6 returned "no guide", not guessed schedules.
- Two runs: every mileage was the same. One other answer differed (Tiguan differential, below); some labels also differed.
- Repeats: all 4 with a guide match the answers verified earlier (36 mileages). The 2 Porsches again had no guide.

## Wrong

| Car | Service | Tool said | Should be |
|---|---|---|---|
| 2023 Chrysler Pacifica | Coolant | 100,000, then every 50,000 | 150,000 |

The guide says "10 years or 150,000 miles", and its chart also marks the 100,000-mile / 10-year column. The tool followed the marks. It read the same wording as 150,000 for the Caravan, Wrangler, Grand Cherokee and Ram. Run 1 did not label the Pacifica answer an estimate; run 2 did.

## Arguable

- **2018 VW Tiguan, differential fluid (run 1):** every 36 months, "only with front axle differential lock". The guide says "all applicable vehicles"; this Tiguan is not known to have that part. Run 2 said not scheduled.
- **2023 Ford F-150, differential fluid (run 2 only):** 150,000 is right, but it was labeled "4WD only". The guide lists the rear axle for every truck.

## Scoring notes

- "Not scheduled" counts as right when the guide only inspects a part, as in the earlier tests. Example: the 2016 Jetta's timing belt has an inspection at 150,000 miles but no replacement.
- For the 2014 Accord the runs used different guides (sedan and coupe), and for the 2022 Tucson two editions. The schedules match.

## No guide found (new cars)

| Car | Why |
|---|---|
| 2013 Hyundai Elantra | Hyundai's manual site returned errors; only a general schedule page was found |
| 2020 Hyundai Santa Fe | Same |
| 2021 Kia K5 | Kia's site returned errors for the U.S. manual; the edition found covers other engines |
| 2023 Kia Sportage | PDF returned an error; the web version gave only general advice |
| 2020 Acura RDX | The right document was found, but its service table is a picture, so the tool's text check rejected it |
| 2018 Mercedes C300 | Only warranty booklets and manuals that refer to a separate maintenance booklet |

## Limits

- One test of 28 cars with guides. It shows the error rate is low, not that it is zero.
- Porsche has never produced a schedule in any test.
- Cost: about $0.33 per car per run.

## After the test: 2023 Kia Sportage fixed

The guide was on Kia's site all along. The tool missed the schedule table because Kia's contents list leaves that page out. `find_guide.py` now also opens unlisted numbered pages between two listed ones. Two fresh runs: guide found, all 9 mileages match the table, identical both times. The test totals above are unchanged (they were scored before this fix).

2021 Kia K5: Kia's site says that year does not exist. A 2022 U.S. edition does (`DL3a/2022/en_US`), not read yet.
