# Honda and Acura mileages (Dec 26, 2026)

Honda and Acura guides give no mileages for normal driving; the dashboard decides. These come from what dealers and car sites say.
They are estimates and are always labeled that way. Used by `honda()` in `find_schedule.py` and `supabase/prod/add_honda_estimates.sql`.

## First check: six cars

2017 Civic 1.5T, 2018 Civic 2.0, 2021 CR-V 1.5T, 2019 Odyssey V6, 2016 Accord 2.4, 2020 Acura RDX 2.0T. A car passes when at least 5 sites
give a mileage and more than half agree within 10%. A service gets one mileage when at least 4 of the 6 cars pass.

| Service | Mileage | Cars passed | Otherwise shown |
|---|---|---|---|
| Tire rotation | 7,500 | 6 | |
| Spark plugs | 100,000 | 6 | |
| Oil change | 7,500 | 5 | |
| Engine air filter | 30,000 | 5 | |
| Coolant, first change | 120,000 | 4 | |
| Coolant after that | | 2 | 50,000 to 60,000 |
| Transmission fluid | | 2 | 30,000 to 90,000 |
| Cabin air filter | | 3 | 15,000 to 30,000 |
| Brake check | | 1 | 5,000 to 20,000 |
| Drive belt check | | 2 | 15,000 to 100,000 |
| Differential fluid | | 1 | 15,000 to 60,000 |
| Timing belt (V6 only) | | 0 | 100,000 to 105,000 |

## Second check: oil at 7,500, dealers only

Dealers across 24 more models plus those above, each owner counted once. 39 pages were read by hand after the credit ran out.

- One number given: 40 dealers, 27 say 7,500. Four-cylinder 12 of 15, turbo 8 of 11, V6 7 of 12 (borderline), hybrid 0 of 1 (not confirmed).
- A range given: 38 more dealers, mostly 5,000 to 7,500 (21) or 7,500 to 10,000 (12). So oil always shows "5,000 to 10,000" too.
- Tire rotation: 18 of 23 new dealers say 7,500.

Brake fluid is Honda's own rule: at least every 3 years.
