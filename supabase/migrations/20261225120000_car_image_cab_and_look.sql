-- Pickups come with different cabs, and a front end can change part-way through a generation.
-- Cars already worked out keep their pictures. To make a wrong one again: delete its car_image_specs row,
-- then select car_image_remake('<its cache_key>').
alter table public.car_image_specs
  add column cab text not null default '',
  add column look_from integer, add column look_to integer;   -- model years that share this car's front end
