-- The 2026 Carnival Hybrid only had dealer mileages: the lookup didn't know Kia's own name for its manual ("Carnival Hybrid").
-- This is what the fixed lookup reads from that manual. One car only.
update public.car_schedules set source = 'carmaker', label = null, looked_up_on = '2026-12-29',
  guides = $json${"2026": "https://ownersmanual.kia.com/full_webhelp/KA4KH/2026/en_US/index.html"}$json$,
  services = $json${
 "engine_oil": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 8000,
  "every_miles": 8000,
  "every_months": 12,
  "only_for": null,
  "page": 3,
  "quote": "Engine oil and engine oil filter *2 | < | R | R | R | R | R | R | R | R | R | R | R | R"
 },
 "tire_rotation": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 8000,
  "every_miles": 8000,
  "every_months": 12,
  "only_for": null,
  "page": 3,
  "quote": "Tire rotation | < | Rotate every 8,000 miles (13,000 km) or 12 months"
 },
 "cabin_filter": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 16000,
  "every_miles": 16000,
  "every_months": 24,
  "only_for": null,
  "page": 3,
  "quote": "Climate control air filter (For front seats and rear seats) | < | I | R | I | R | I | R | I | R | I | R | I | R"
 },
 "engine_air_filter": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 24000,
  "every_miles": 24000,
  "every_months": 36,
  "only_for": null,
  "page": 3,
  "quote": "Air cleaner filter (Engine) | < | I | I | R | I | I | R | I | I | R | I | I | R"
 },
 "spark_plugs": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 48000,
  "every_miles": 48000,
  "every_months": null,
  "only_for": null,
  "page": 3,
  "quote": "Spark plugs | < | Replace every 48,000 miles (78,000 km)"
 },
 "coolant": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 120000,
  "every_miles": 24000,
  "every_months": 120,
  "only_for": null,
  "page": 3,
  "quote": "Coolant (Engine) *3 | < | At first, replace at 120,000 miles (195,000 km) or 120 months After that, replace every 24,000 miles (39,000 km) or 24 months"
 },
 "brake_fluid": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 48000,
  "every_miles": 48000,
  "every_months": 48,
  "only_for": null,
  "page": 3,
  "quote": "Brake fluid | < | Inspect every 8,000 miles (13,000 km) or 12 months, Replace every 48,000 miles (78,000 km) or 48 months"
 },
 "transmission_fluid": {
  "status": "from_guide",
  "due": "not_scheduled"
 },
 "transfer_case_fluid": {
  "status": "from_guide",
  "due": "not_scheduled"
 },
 "differential_fluid": {
  "status": "from_guide",
  "due": "not_scheduled"
 },
 "drive_belt": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 8000,
  "every_miles": 8000,
  "every_months": 12,
  "only_for": null,
  "page": 3,
  "quote": "HSG (Hybrid Starter & Generator) belt *5 | < | Inspect every 8,000 miles (13,000 km) or 12 months Replace every 64,000 miles (104,000 km) or 48 months"
 },
 "brake_inspection": {
  "status": "from_guide",
  "due": "miles",
  "first_miles": 8000,
  "every_miles": 8000,
  "every_months": 12,
  "only_for": null,
  "page": 3,
  "quote": "Brake discs and pads | < | I | I | I | I | I | I | I | I | I | I | I | I"
 },
 "fuel_filter": {
  "status": "from_guide",
  "due": "not_scheduled"
 },
 "timing_belt": {
  "status": "from_guide",
  "due": "not_scheduled"
 }
}$json$
where car_key = '2026-kia-carnival-1-6l-4-cylinder-turbo-hybrid' and source = 'dealers';
