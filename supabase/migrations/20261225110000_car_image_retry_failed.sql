-- Tall cars were asked for so large that they touched the edge of the picture and were given up on.
-- The prompt now leaves room, so give those another go.
update public.car_images set status = 'queued', attempts = 0, retry_at = null, needs_review = false, updated_at = now()
  where status = 'failed';
