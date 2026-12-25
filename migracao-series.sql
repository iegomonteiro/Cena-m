-- ============================================================
-- CENA — migração: séries + Lista de desejos
-- Cole este arquivo inteiro no SQL Editor do Supabase e rode
-- ANTES de publicar o index.html novo.
-- Aditiva e idempotente: não apaga dados, pode rodar de novo.
-- Tudo que já existe vira media_type = 'movie'.
-- ============================================================

create extension if not exists pgcrypto;

-- ---------- colunas novas ----------
alter table public.cena_diary_entries
  add column if not exists media_type text not null default 'movie',
  add column if not exists status text;
alter table public.cena_watchlist
  add column if not exists media_type text not null default 'movie';
alter table public.cena_list_items
  add column if not exists media_type text not null default 'movie';
alter table public.cena_favorites
  add column if not exists media_type text not null default 'movie';
alter table public.cena_poster_choices
  add column if not exists media_type text not null default 'movie';
alter table public.cena_continue_watching
  add column if not exists media_type text not null default 'movie';

-- ---------- lista de desejos (separada do Quero ver) ----------
create table if not exists public.cena_wishlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, media_type, tmdb_id)
);
alter table public.cena_wishlist
  add column if not exists media_type text not null default 'movie',
  add column if not exists film jsonb,
  add column if not exists created_at timestamptz not null default now();

-- ---------- backfill: tudo que existe é filme ----------
update public.cena_diary_entries    set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_watchlist        set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_list_items       set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_favorites        set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_poster_choices   set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_continue_watching set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_wishlist         set media_type = 'movie' where media_type is null or media_type = '';
update public.cena_wishlist set film = '{}'::jsonb where film is null;

-- snapshot jsonb acompanha o tipo (o site também normaliza ao ler)
update public.cena_diary_entries    set film = film || jsonb_build_object('media_type', media_type) where film is not null;
update public.cena_watchlist        set film = film || jsonb_build_object('media_type', media_type) where film is not null;
update public.cena_list_items       set film = film || jsonb_build_object('media_type', media_type) where film is not null;
update public.cena_favorites        set film = film || jsonb_build_object('media_type', media_type) where film is not null;
update public.cena_continue_watching set film = film || jsonb_build_object('media_type', media_type) where film is not null;
update public.cena_wishlist         set film = film || jsonb_build_object('media_type', media_type) where film is not null;

-- ---------- padrões, NOT NULL e checks ----------
do $$
declare
  t text;
begin
  foreach t in array array['cena_diary_entries','cena_watchlist','cena_list_items',
                           'cena_favorites','cena_poster_choices',
                           'cena_continue_watching','cena_wishlist']
  loop
    execute format('alter table public.%I alter column media_type set default ''movie''', t);
    execute format('alter table public.%I alter column media_type set not null', t);
    if not exists (select 1 from pg_constraint
                   where conrelid = ('public.' || t)::regclass
                     and conname = t || '_media_type_check') then
      execute format('alter table public.%I add constraint %I check (media_type in (''movie'', ''tv''))',
                     t, t || '_media_type_check');
    end if;
  end loop;

  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_diary_entries'::regclass
                   and conname = 'cena_diary_entries_status_check') then
    alter table public.cena_diary_entries
      add constraint cena_diary_entries_status_check
      check (status is null or status in ('assistindo', 'concluida', 'abandonada'));
  end if;
end $$;

-- ---------- chaves incluindo media_type ----------
-- Filme e série podem ter o mesmo tmdb_id: a chave precisa do tipo.
do $$
declare
  r record;
begin
  -- PKs de watchlist / capas / continuar / desejos
  for r in
    select c.conname, c.conrelid::regclass::text as tabela
    from pg_constraint c
    where c.contype = 'p'
      and c.conrelid in ('public.cena_watchlist'::regclass,
                         'public.cena_poster_choices'::regclass,
                         'public.cena_continue_watching'::regclass,
                         'public.cena_wishlist'::regclass)
      and pg_get_constraintdef(c.oid) not like '%media_type%'
  loop
    execute format('alter table %s drop constraint %I', r.tabela, r.conname);
  end loop;

  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_watchlist'::regclass and contype = 'p') then
    alter table public.cena_watchlist
      add constraint cena_watchlist_pkey primary key (user_id, media_type, tmdb_id);
  end if;
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_poster_choices'::regclass and contype = 'p') then
    alter table public.cena_poster_choices
      add constraint cena_poster_choices_pkey primary key (user_id, media_type, tmdb_id);
  end if;
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_continue_watching'::regclass and contype = 'p') then
    alter table public.cena_continue_watching
      add constraint cena_continue_watching_pkey primary key (user_id, media_type, tmdb_id);
  end if;
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_wishlist'::regclass and contype = 'p') then
    alter table public.cena_wishlist
      add constraint cena_wishlist_pkey primary key (user_id, media_type, tmdb_id);
  end if;

  -- uniques de favoritos e itens de lista (sem media_type) saem e voltam com tipo
  for r in
    select c.conname, c.conrelid::regclass::text as tabela
    from pg_constraint c
    where c.contype = 'u'
      and c.conrelid in ('public.cena_favorites'::regclass,
                         'public.cena_list_items'::regclass)
      and pg_get_constraintdef(c.oid) not like '%media_type%'
  loop
    execute format('alter table %s drop constraint %I', r.tabela, r.conname);
  end loop;

  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_favorites'::regclass
                   and conname = 'cena_favorites_user_media_tmdb_key') then
    alter table public.cena_favorites
      add constraint cena_favorites_user_media_tmdb_key unique (user_id, media_type, tmdb_id);
  end if;
  if not exists (select 1 from pg_constraint
                 where conrelid = 'public.cena_list_items'::regclass
                   and conname = 'cena_list_items_list_media_tmdb_key') then
    alter table public.cena_list_items
      add constraint cena_list_items_list_media_tmdb_key unique (list_id, media_type, tmdb_id);
  end if;
end $$;

-- uma entrada por série no diário (filme pode repetir sessão)
-- filme pode ter várias sessões (rewatch): unique antiga de obra única sai
alter table public.cena_diary_entries drop constraint if exists cena_diary_entries_user_id_tmdb_id_media_type_key;

create unique index if not exists cena_diary_serie_unica_idx
  on public.cena_diary_entries (user_id, tmdb_id)
  where media_type = 'tv';

create index if not exists cena_diary_user_media_filme_idx
  on public.cena_diary_entries (user_id, media_type, tmdb_id);
create index if not exists cena_wishlist_user_idx
  on public.cena_wishlist (user_id, created_at desc);

-- ---------- RLS + grants da lista de desejos ----------
alter table public.cena_wishlist enable row level security;

drop policy if exists "cena_wishlist_own" on public.cena_wishlist;
create policy "cena_wishlist_own" on public.cena_wishlist
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

grant select, insert, update, delete on public.cena_wishlist to authenticated;

-- ---------- conferência (opcional) ----------
-- select media_type, status, count(*) from public.cena_diary_entries group by 1, 2;
-- select conrelid::regclass, conname, pg_get_constraintdef(oid)
--   from pg_constraint
--  where connamespace = 'public'::regnamespace and conrelid::regclass::text like 'cena_%'
--  order by 1, 2;
