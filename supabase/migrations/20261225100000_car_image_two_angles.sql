-- Each car now takes two pictures (front three-quarter and side), so the same number of cars needs twice the pictures.
alter table public.car_image_settings alter column images_per_person set default 12;
update public.car_image_settings set images_per_person = 12 where images_per_person = 6;
