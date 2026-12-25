# Blind accuracy test 2, 23 December 2026

20 new cars, chosen by the user. The tool was frozen first and did not change during the test. Each car was read twice. Every answer was then compared with the carmaker's guide by Claude, not by a second person.

One rerun: the 2019 BMW M4 failed in run 1 because the AI service was rate-limiting us. It was run again with the same tool.

## Score (run 1)

| | Right | Wrong | Arguable |
|---|---|---|---|
| Mileage answers (106) | 95 | 8 | 3 |
| All answers (196) | 184 | 9 | 3 |

- Mileages: 90% clearly right, 92% if the arguable ones count as right. Test 1 was 96% and 98%. The bar is 98%.
- 6 of the 8 wrong mileages come from one car, the Subaru. Without that car: 90 of 95 right (95%), 2 wrong, 3 arguable.
- Guide found: 14 of 20 cars. The other 6 returned "no guide", not guessed schedules.
- Two runs: the same 9 answers were wrong both times. One answer differed (Volvo timing belt).
- None of the 8 wrong mileages was labeled an estimate.

## Wrong

| Car | Service | Tool said | Should be |
|---|---|---|---|
| 2016 Subaru WRX STI | Tire rotation | every 12,000 | every 6,000 |
| 2016 Subaru WRX STI | Engine air filter | every 48,000 | every 30,000 |
| 2016 Subaru WRX STI | Spark plugs | every 90,000 | every 60,000 |
| 2016 Subaru WRX STI | Brake fluid | every 24,000 | every 30,000 |
| 2016 Subaru WRX STI | Brake inspection | every 30,000 | every 12,000 |
| 2016 Subaru WRX STI | Timing belt | 105,000 | 96,000 |
| 2006 Acura RSX Type-S | Transmission fluid | 120,000, then every 90,000 | every 120,000 (manual) |
| 2009 VW GTI 2.0T | Timing belt | 110,000 | none: this engine has a chain |
| 2010 Mercedes C63 AMG | Coolant | not scheduled | 150,000 |

- **Subaru:** the tool copied a Subaru help page correctly, but that page disagrees with Subaru's printed 2016 booklet, and itself refers readers to the booklet. The tool had opened the booklet and rejected it as "partial"; its full table is on PDF page 17.
- **Acura:** the tool used the automatic's repeat. The Type-S came only with a manual.
- **VW:** the guide covers every 2009 VW and says "if applicable". The tool dropped those words.
- **Mercedes:** the tool missed the 150,000-mile service on PDF page 77.
- That the Type-S is manual-only and that the GTI has a chain are general car knowledge, not statements in the guides.

## Arguable

- **2012 Ford F-150, transfer case fluid (labeled estimate):** 150,000 is printed only in the 6.2L engine's table.
- **2012 Ford F-150, differential fluid:** 150,000 is right, but the tool says "4WD only". The guide also lists the rear axle for 2WD trucks, and elsewhere calls some rear axles "lubricated for life".
- **2020 Volvo XC90, timing belt (labeled estimate):** the guide lists the belt's tensioner and pulley at 150,000 and does not name the belt. Run 2 said not scheduled.

## No guide found

| Car | Why |
|---|---|
| 2018 Porsche 911 GT3 | Warranty manual only; it points to a separate booklet |
| 2023 Porsche Cayenne Turbo | Service list found, but its intervals could not be matched to items |
| 2005 Nissan 350Z | Nissan's site shows one service at a time, no full schedule |
| 2003 Jeep Wrangler | No schedule found |
| 2015 Mitsubishi Lancer Evolution | Only a page for 2024 and newer cars |
| 2023 Land Rover Defender | Only general service pages |
