-- =====================================================================
-- SLATE · Supabase schema (Phase B)
-- Replaces the localStorage store layer with a per-user Postgres backend.
-- Tenancy: every row is scoped to auth.uid(). One studio = one account.
-- Team seats / shared workspaces are a v1.1 migration (add workspace_id).
--
-- localStorage key  ->  table
--   shots           ->  shots
--   crew            ->  crew
--   samples         ->  samples
--   job (placeholder)-> jobs            (now a real entity)
--   calEvents       ->  calendar_events
--   calDays         ->  folded into calendar_events
--   settings        ->  settings (one row per user)
--   namingSchema    ->  settings.naming_schema (jsonb)
-- =====================================================================

-- ---------- shared: updated_at trigger ----------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- =====================================================================
-- JOBS  (real entity: status, dates, priority now stored, not derived)
-- =====================================================================
create table if not exists public.jobs (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null default auth.uid() references auth.users(id) on delete cascade,
  job_code         text not null,                         -- human id, e.g. JOB-SS26
  name             text,
  category         text,
  season           text,
  priority         text default 'Medium',                 -- High | Medium | Low
  channel          text,
  status           text default 'Pre-Production',         -- Pre-Production | On Set | Retouch | QC | Delivered
  shoot_date       date,
  due_date         date,
  brief            text,
  destination      text,
  selects_per_shot int default 1,
  crew             jsonb default '[]'::jsonb,             -- array of assigned crew ids (-> crew.id)
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (user_id, job_code)
);
create index if not exists jobs_user_idx on public.jobs(user_id);
create trigger jobs_set_updated before update on public.jobs
  for each row execute function public.set_updated_at();

-- =====================================================================
-- SHOTS
-- Keeps denormalized job_code (`job`) + product so the existing UI,
-- which filters on the job string, swaps over with minimal change.
-- job_id fk preserves referential integrity.
-- =====================================================================
create table if not exists public.shots (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  job_id      uuid references public.jobs(id) on delete cascade,
  job         text,                                        -- mirrors jobs.job_code for direct filtering
  product     text,
  sku         text,
  color       text,
  type        text,                                        -- shot type (Hero, Side Profile, Sole, ...)
  bg          text,
  selects     int default 1,
  sample      text,                                        -- sample status label
  status      text default 'Scheduled',                    -- Scheduled | Shot | In Retouch | QC | Approved
  filename    text,
  sort_order  int default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists shots_user_idx on public.shots(user_id);
create index if not exists shots_job_idx  on public.shots(user_id, job);
create trigger shots_set_updated before update on public.shots
  for each row execute function public.set_updated_at();

-- =====================================================================
-- SAMPLES
-- `received` kept as free-form text to match current data
-- ("May 06", "Est. May 10"); received_date is the structured optional.
-- =====================================================================
create table if not exists public.samples (
  id            uuid primary key default gen_random_uuid(),
  user_id       uuid not null default auth.uid() references auth.users(id) on delete cascade,
  job_id        uuid references public.jobs(id) on delete cascade,
  job           text,
  sku           text,
  product       text,
  color         text,
  hex           text,
  status        text default 'Requested',                  -- Requested | In Transit | Received | On Set
  received      text,                                       -- display label
  received_date date,                                        -- structured, optional
  location      text,
  tracking      text,
  notes         text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists samples_user_idx on public.samples(user_id);
create trigger samples_set_updated before update on public.samples
  for each row execute function public.set_updated_at();

-- =====================================================================
-- CREW  (nested metrics/trend/history fit cleanly as jsonb)
-- =====================================================================
create table if not exists public.crew (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users(id) on delete cascade,
  slug         text,                                        -- legacy string id ('maria')
  name         text,
  initials     text,
  role         text,                                        -- photographer | retoucher | stylist | digitaltech | vendor
  avatar_color text,
  rate         text,
  rate_num     numeric,
  availability text,
  jobs_done    int default 0,
  metrics      jsonb default '{}'::jsonb,
  trend        jsonb default '[]'::jsonb,
  job_history  jsonb default '[]'::jsonb,
  score        int,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists crew_user_idx on public.crew(user_id);
create trigger crew_set_updated before update on public.crew
  for each row execute function public.set_updated_at();

-- =====================================================================
-- CALENDAR EVENTS
-- =====================================================================
create table if not exists public.calendar_events (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users(id) on delete cascade,
  job_id      uuid references public.jobs(id) on delete cascade,
  job         text,
  event_date  date not null,
  kind        text default 'shoot',                         -- shoot | due | prep
  label       text,
  detail      jsonb default '{}'::jsonb,                     -- absorbs former calDays per-day detail
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists cal_user_idx on public.calendar_events(user_id);
create index if not exists cal_date_idx on public.calendar_events(user_id, event_date);
create trigger cal_set_updated before update on public.calendar_events
  for each row execute function public.set_updated_at();

-- =====================================================================
-- SETTINGS  (one row per user: studio identity + naming + Rudis config)
-- =====================================================================
create table if not exists public.settings (
  user_id          uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  studio_name      text,
  location         text,
  manager          text,
  contact_email    text,
  job_prefix       text default 'JOB',
  job_seq          int default 1,
  naming_schema    jsonb default '{}'::jsonb,                -- { separator, extension, slots:[...] }
  category_presets jsonb default '{}'::jsonb,                -- shot presets per category (Rudis: shoe vs apparel vs gear)
  colorway_codes   jsonb default '{}'::jsonb,
  config           jsonb default '{}'::jsonb,                -- toggles: include_season, include_colorway, default_extension...
  updated_at       timestamptz not null default now()
);
create trigger settings_set_updated before update on public.settings
  for each row execute function public.set_updated_at();

-- =====================================================================
-- ROW LEVEL SECURITY
-- Every table: a user can touch only their own rows.
-- default auth.uid() means the client never has to send user_id;
-- the with check clause blocks spoofing another user.
-- =====================================================================
alter table public.jobs            enable row level security;
alter table public.shots           enable row level security;
alter table public.samples         enable row level security;
alter table public.crew            enable row level security;
alter table public.calendar_events enable row level security;
alter table public.settings        enable row level security;

create policy "own rows" on public.jobs
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.shots
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.samples
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.crew
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.calendar_events
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy "own rows" on public.settings
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- =====================================================================
-- END
-- =====================================================================
