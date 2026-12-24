# Fallback test 2: 10 new cars (Dec 23, 2026)

Truth: the hand-checked carmaker schedules from the final test (`work/finalB`). Rules and car list were locked first (`work/fallback2-frozen.txt`). `find_guide.py` was edited later, after the neighboring-year run ended; the dealer run had already loaded the locked version.

## Neighboring-year carmaker guide (`grade_neighbors.py`)
A guide was found for all 20 neighboring years.

| | Mileages shown | Same as the real year |
|---|---|---|
| Year after | 87 | 86 |
| Year before | 87 | 84 |

Different:
- 2018 Tiguan spark plugs: 40,000 in 2018, 80,000 in the 2019 guide, 60,000 in the 2017 guide.
- 2019 Ram 1500: the 2018 guide adds a transmission fluid mileage and lacks the drive belt one.
- 2023 F-150: the 2022 guide prints a fuel filter row that 2023 does not.
- 2020 Equinox: the 2019 guide has no rear axle fluid row.

## Dealer and repair sites (`grade_fallback2.py`), one run
| | Shown | Match | Different mileage | Dashboard alert | Not scheduled |
|---|---|---|---|---|---|
| Seven main services | 32 | 30 | 0 | 1 | 1 |
| Other services | 9 | 7 | 0 | 0 | 2 |

The main services covered 30 of 65 carmaker mileages. The 2014 Grand Caravan got nothing.

## Guide-finder fixes
- 2020 Acura RDX: schedule tables that are pictures are now written out as text. Found twice, same answers. It uses dashboard codes, so it has no mileages.
- Kia: the code for each model year now comes from Kia's own list. The 2022 K5 1.6L reads correctly (9 of 9 mileages). Kia's list has no 2021 K5.
- Not changed: 2020 Santa Fe, 2013 Elantra, 2018 C300, Porsche.

The neighboring-year step is tested but not built into the tool as an automatic fallback.
