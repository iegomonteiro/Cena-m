-- ============================================================
-- CENA — setup do Supabase
-- Cole este arquivo inteiro no SQL Editor do Supabase e rode.
-- É idempotente: pode rodar de novo sem duplicar nada.
-- Uso pessoal por enquanto: RLS privado por usuário em tudo.
-- Quando abrir para outras pessoas, as políticas de leitura
-- pública entram depois, sem afrouxar nada agora.
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- perfil ----------
create table if not exists public.cena_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  username text unique,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- diário (sessões assistidas) ----------
create table if not exists public.cena_diary_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id integer not null,
  film jsonb not null,
  watched_on date not null default current_date,
  rating numeric(3,1) check (rating is null or (rating >= 0.5 and rating <= 10)),
  liked boolean not null default false,
  review text not null default '',
  tags text[] not null default '{}',
  rewatch boolean not null default false,
  with_whom text not null default '',
  where_watched text not null default '' check (where_watched in ('', 'Cinema', 'Streaming', 'HAVEN')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- quero ver ----------
create table if not exists public.cena_watchlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, tmdb_id)
);

-- ---------- listas ----------
create table if not exists public.cena_lists (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(trim(title)) > 0),
  description text not null default '',
  is_public boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.cena_list_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.cena_lists(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id integer not null,
  film jsonb not null,
  position integer not null default 1,
  created_at timestamptz not null default now(),
  unique (list_id, tmdb_id)
);

-- ---------- quatro favoritos ----------
create table if not exists public.cena_favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  position integer not null check (position between 1 and 4),
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, position),
  unique (user_id, tmdb_id)
);

-- ---------- escolha de capa por usuário + filme ----------
create table if not exists public.cena_poster_choices (
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id integer not null,
  poster_path text,
  custom_url text,
  updated_at timestamptz not null default now(),
  primary key (user_id, tmdb_id),
  check (poster_path is not null or custom_url is not null)
);

-- ---------- continuar vendo (opcional, marcação manual) ----------
create table if not exists public.cena_continue_watching (
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id integer not null,
  film jsonb not null,
  position_minutes integer not null check (position_minutes >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, tmdb_id)
);


-- ---------- migração: banco criado por schema anterior ----------
-- O projeto Cena nasceu com tabelas de um schema mais simples
-- (watched_at, title/year/poster_path, lists.name, sem film jsonb).
-- "create table if not exists" não corrige tabela existente, então
-- aqui entram as colunas que faltam e o backfill dos dados antigos,
-- sem apagar nada. Em banco novo, os blocos guardados não fazem nada.
alter table public.cena_profiles
  add column if not exists avatar_url text,
  add column if not exists updated_at timestamptz not null default now();
alter table public.cena_diary_entries
  add column if not exists film jsonb,
  add column if not exists watched_on date,
  add column if not exists tags text[] not null default '{}',
  add column if not exists rewatch boolean not null default false,
  add column if not exists with_whom text not null default '',
  add column if not exists where_watched text not null default '',
  add column if not exists updated_at timestamptz not null default now();
alter table public.cena_watchlist add column if not exists film jsonb;
alter table public.cena_lists
  add column if not exists title text,
  add column if not exists updated_at timestamptz not null default now();
alter table public.cena_list_items add column if not exists film jsonb;
alter table public.cena_favorites add column if not exists film jsonb;
alter table public.cena_poster_choices
  add column if not exists custom_url text,
  add column if not exists updated_at timestamptz not null default now();
alter table public.cena_continue_watching
  add column if not exists film jsonb,
  add column if not exists position_minutes integer not null default 0;

do $$
begin
  -- diário: data e snapshot do filme a partir das colunas antigas
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_diary_entries'
               and column_name='watched_at') then
    update public.cena_diary_entries
       set watched_on = watched_at::date
     where watched_on is null and watched_at is not null;
  end if;
  update public.cena_diary_entries set watched_on = current_date where watched_on is null;
  alter table public.cena_diary_entries alter column watched_on set default current_date;
  alter table public.cena_diary_entries alter column watched_on set not null;

  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_diary_entries'
               and column_name='title') then
    update public.cena_diary_entries
       set film = jsonb_build_object('tmdb_id', tmdb_id, 'title', coalesce(title,''),
                                     'year', year, 'poster_path', poster_path)
     where film is null;
    update public.cena_watchlist
       set film = jsonb_build_object('tmdb_id', tmdb_id, 'title', coalesce(title,''),
                                     'year', year, 'poster_path', poster_path)
     where film is null;
    update public.cena_list_items
       set film = jsonb_build_object('tmdb_id', tmdb_id, 'title', coalesce(title,''),
                                     'year', year, 'poster_path', poster_path)
     where film is null;
    update public.cena_favorites
       set film = jsonb_build_object('tmdb_id', tmdb_id, 'title', coalesce(title,''),
                                     'year', year, 'poster_path', poster_path)
     where film is null;
    update public.cena_continue_watching
       set film = jsonb_build_object('tmdb_id', tmdb_id, 'title', coalesce(title,''),
                                     'poster_path', poster_path, 'backdrop_path', backdrop_path)
     where film is null;
  end if;
  update public.cena_diary_entries set film='{}'::jsonb where film is null;
  update public.cena_watchlist set film='{}'::jsonb where film is null;
  update public.cena_list_items set film='{}'::jsonb where film is null;
  update public.cena_favorites set film='{}'::jsonb where film is null;
  update public.cena_continue_watching set film='{}'::jsonb where film is null;
  alter table public.cena_diary_entries alter column film set not null;
  alter table public.cena_watchlist alter column film set not null;
  alter table public.cena_list_items alter column film set not null;
  alter table public.cena_favorites alter column film set not null;
  alter table public.cena_continue_watching alter column film set not null;

  -- listas: title a partir do name antigo
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_lists'
               and column_name='name') then
    update public.cena_lists set title = name where title is null;
  end if;
  update public.cena_lists set title = 'Lista' where title is null or trim(title)='';
  alter table public.cena_lists alter column title set not null;
end $$;

-- ---------- índices ----------
create index if not exists cena_diary_user_data_idx
  on public.cena_diary_entries (user_id, watched_on desc, created_at desc);
create index if not exists cena_diary_user_filme_idx
  on public.cena_diary_entries (user_id, tmdb_id);
create index if not exists cena_watchlist_user_idx
  on public.cena_watchlist (user_id, created_at desc);
create index if not exists cena_lists_user_idx
  on public.cena_lists (user_id, created_at desc);
create index if not exists cena_list_items_lista_idx
  on public.cena_list_items (list_id, position);
create index if not exists cena_list_items_user_idx
  on public.cena_list_items (user_id);
create index if not exists cena_continue_user_idx
  on public.cena_continue_watching (user_id, updated_at desc);

-- ---------- updated_at automático ----------
create or replace function public.cena_touch_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists cena_profiles_touch on public.cena_profiles;
create trigger cena_profiles_touch
  before update on public.cena_profiles
  for each row execute function public.cena_touch_updated_at();

drop trigger if exists cena_diary_touch on public.cena_diary_entries;
create trigger cena_diary_touch
  before update on public.cena_diary_entries
  for each row execute function public.cena_touch_updated_at();

drop trigger if exists cena_lists_touch on public.cena_lists;
create trigger cena_lists_touch
  before update on public.cena_lists
  for each row execute function public.cena_touch_updated_at();

-- ---------- perfil nasce junto com a conta ----------
create or replace function public.cena_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.cena_profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists cena_on_auth_user_created on auth.users;
create trigger cena_on_auth_user_created
  after insert on auth.users
  for each row execute function public.cena_handle_new_user();

-- ---------- RLS: cada um só vê e mexe no que é seu ----------
alter table public.cena_profiles enable row level security;
alter table public.cena_diary_entries enable row level security;
alter table public.cena_watchlist enable row level security;
alter table public.cena_lists enable row level security;
alter table public.cena_list_items enable row level security;
alter table public.cena_favorites enable row level security;
alter table public.cena_poster_choices enable row level security;
alter table public.cena_continue_watching enable row level security;

drop policy if exists "cena_profiles_own" on public.cena_profiles;
create policy "cena_profiles_own" on public.cena_profiles
  for all using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "cena_diary_own" on public.cena_diary_entries;
create policy "cena_diary_own" on public.cena_diary_entries
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "cena_watchlist_own" on public.cena_watchlist;
create policy "cena_watchlist_own" on public.cena_watchlist
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "cena_lists_own" on public.cena_lists;
create policy "cena_lists_own" on public.cena_lists
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- item de lista: precisa ser do usuário E a lista precisa ser dele
drop policy if exists "cena_list_items_own" on public.cena_list_items;
create policy "cena_list_items_own" on public.cena_list_items
  for all
  using (
    auth.uid() = user_id
    and exists (select 1 from public.cena_lists l
                where l.id = list_id and l.user_id = auth.uid())
  )
  with check (
    auth.uid() = user_id
    and exists (select 1 from public.cena_lists l
                where l.id = list_id and l.user_id = auth.uid())
  );

drop policy if exists "cena_favorites_own" on public.cena_favorites;
create policy "cena_favorites_own" on public.cena_favorites
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "cena_poster_choices_own" on public.cena_poster_choices;
create policy "cena_poster_choices_own" on public.cena_poster_choices
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "cena_continue_own" on public.cena_continue_watching;
create policy "cena_continue_own" on public.cena_continue_watching
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- ---------- Storage: capas próprias ----------
-- Bucket público de leitura (capa de filme não é dado sensível e
-- assim a URL funciona em todas as telas sem assinar link).
-- Escrita só na pasta do próprio usuário: <user_id>/<arquivo>.
insert into storage.buckets (id, name, public)
values ('cena-capas', 'cena-capas', true)
on conflict (id) do update set public = true;

drop policy if exists "cena_capas_leitura_publica" on storage.objects;
create policy "cena_capas_leitura_publica" on storage.objects
  for select using (bucket_id = 'cena-capas');

drop policy if exists "cena_capas_envia_na_propria_pasta" on storage.objects;
create policy "cena_capas_envia_na_propria_pasta" on storage.objects
  for insert with check (
    bucket_id = 'cena-capas'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

drop policy if exists "cena_capas_atualiza_na_propria_pasta" on storage.objects;
create policy "cena_capas_atualiza_na_propria_pasta" on storage.objects
  for update using (
    bucket_id = 'cena-capas'
    and auth.uid()::text = (storage.foldername(name))[1]
  ) with check (
    bucket_id = 'cena-capas'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

drop policy if exists "cena_capas_apaga_na_propria_pasta" on storage.objects;
create policy "cena_capas_apaga_na_propria_pasta" on storage.objects
  for delete using (
    bucket_id = 'cena-capas'
    and auth.uid()::text = (storage.foldername(name))[1]
  );

-- Permissões das tabelas para usuários logados (a RLS acima limita cada um aos próprios dados).
-- Sem isto, o PostgREST responde "permission denied for table ..." mesmo com policy criada.
grant select, insert, update, delete on public.cena_profiles to authenticated;
grant select, insert, update, delete on public.cena_diary_entries to authenticated;
grant select, insert, update, delete on public.cena_watchlist to authenticated;
grant select, insert, update, delete on public.cena_lists to authenticated;
grant select, insert, update, delete on public.cena_list_items to authenticated;
grant select, insert, update, delete on public.cena_favorites to authenticated;
grant select, insert, update, delete on public.cena_poster_choices to authenticated;
grant select, insert, update, delete on public.cena_continue_watching to authenticated;

-- Colunas do schema antigo que o site não envia: não podem travar insert com NOT NULL.
alter table public.cena_profiles alter column username drop not null;
alter table public.cena_lists alter column name drop not null;
alter table public.cena_poster_choices alter column poster_path drop not null;
alter table public.cena_diary_entries alter column media_type set default 'movie';
alter table public.cena_favorites alter column media_type set default 'movie';
alter table public.cena_watchlist alter column media_type set default 'movie';
alter table public.cena_list_items alter column media_type set default 'movie';
alter table public.cena_continue_watching alter column media_type set default 'movie';
alter table public.cena_poster_choices alter column media_type set default 'movie';
