# Last check: the combined search on 20 new cars (Dec 24, 2026)

`find_schedule.py cars-last.json --out work/last`. Rules, list and pass mark were locked first (`work/last-frozen.txt`, `work/last-passmark.txt`). After 8 cars the credit ran out; the remaining 12 ran with only the credit-cutoff protection added (`work/last-frozen-2.txt`). Every exact-year mileage was checked by hand against the guide.

| Source | Cars | Mileages shown | Right |
|---|---|---|---|
| Exact-year guide | 12 | 88 | 86 (97.7%), **just under the 98% pass mark** |
| Neighboring year | 3 | 22 | 13 of the 15 that could be checked against the real year |
| Dealer sites | 3 | 6 | not checked, no carmaker guide found |
| Nothing found | 2 | 0 | |

Labels: every mileage not from an exact-year guide carried one (passed).

Wrong mileages, exact-year:
- 2009 Mercury Milan, rear axle fluid 150,000: the shared booklet says rear-wheel-drive cars only.
- 2020 BMW X1, engine air filter 30,000: that row is blank in the X1 column. The tool did mark this one an estimate.

Missing: 2019 Volvo XC60 timing belt parts at 150,000 (tool said not scheduled).

Neighboring year, checked against exact-year guides already downloaded:
- 2018 Kona: 8 of 8.
- 2021 Genesis G70: 5 of 7 against the 2021 quick reference guide. Air filter 24,000 vs 18,000; coolant repeat 24,000 vs 30,000. Both neighboring years agreed and still differed, so "both years agree" is not proof.
- 2014 Scion tC: 7 match the 2013 guide; no 2014 guide to compare.

Guides that exist but were not used: 2021 Genesis (one-page quick guide, refused by the reader), 2018 Kona (manual never names the car), 2017 Maserati (manuals do not state the year).
No guide found: 2020 Kia Soul, 2019 Lexus NX 300, 2012 Suzuki Kizashi, 2010 Saab 9-3.

With the earlier final test: 278 of 281 exact-year mileages right (98.9%).
Perplexity spend for all testing, by our own ledger: about $97.
