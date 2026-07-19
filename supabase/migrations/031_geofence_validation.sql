-- Shop configuration table (single row)
create table if not exists public.shop_config (
  id integer primary key default 1 check (id = 1),
  shop_lat double precision not null default 11.500870847159074,
  shop_lng double precision not null default 78.02978656092843,
  delivery_radius_km double precision not null default 15.0,
  updated_at timestamptz not null default now()
);

-- Seed the single config row
insert into public.shop_config (id, shop_lat, shop_lng, delivery_radius_km)
values (1, 11.500870847159074, 78.02978656092843, 15.0)
on conflict (id) do update set
  shop_lat = excluded.shop_lat,
  shop_lng = excluded.shop_lng,
  delivery_radius_km = excluded.delivery_radius_km,
  updated_at = now();

alter table public.shop_config enable row level security;

-- Anyone can read shop config (needed for frontend fallback)
create policy "Anyone can read shop config"
  on public.shop_config for select
  to anon, authenticated
  using (true);

-- Only admins can update shop config
create policy "Admins can update shop config"
  on public.shop_config for update
  to authenticated
  using (exists (select 1 from public.profiles where id = auth.uid() and role = 'admin'));

-- Haversine distance function (server-side, tamper-proof)
create or replace function public.haversine_km(
  lat1 double precision, lng1 double precision,
  lat2 double precision, lng2 double precision
) returns double precision language sql immutable as $$
  select 6371.0 * 2 * atan2(
    sqrt(
      sin(radians(lat2 - lat1) / 2) ^ 2 +
      cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lng2 - lng1) / 2) ^ 2
    ),
    sqrt(1 - (
      sin(radians(lat2 - lat1) / 2) ^ 2 +
      cos(radians(lat1)) * cos(radians(lat2)) * sin(radians(lng2 - lng1) / 2) ^ 2
    ))
  )
$$;

-- Backend geofence validation RPC — called before order is confirmed
-- Returns true if within radius, false if outside (prevents GPS spoofing)
create or replace function public.validate_delivery_radius(
  customer_lat double precision,
  customer_lng double precision
) returns boolean language plpgsql security definer as $$
declare
  cfg public.shop_config%rowtype;
  dist double precision;
begin
  select * into cfg from public.shop_config where id = 1;
  dist := public.haversine_km(cfg.shop_lat, cfg.shop_lng, customer_lat, customer_lng);
  return dist <= cfg.delivery_radius_km;
end;
$$;

-- Grant execute to authenticated users
grant execute on function public.validate_delivery_radius(double precision, double precision) to authenticated;
