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
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  status text check (status is null or status in ('assistindo', 'concluida', 'abandonada')),
  film jsonb not null,
  watched_on date not null default current_date,
  date_precision text not null default 'dia' check (date_precision in ('dia', 'mes', 'ano')),
  rating numeric(3,1) check (rating is null or (rating >= 0.5 and rating <= 10)),
  liked boolean not null default false,
  review text not null default '',
  tags text[] not null default '{}',
  rewatch boolean not null default false,
  with_whom text not null default '',
  where_watched text not null default '' check (where_watched in ('', 'Cinema', 'Streaming', 'TV', 'DVD', 'Blu-ray')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- quero ver ----------
create table if not exists public.cena_watchlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, media_type, tmdb_id)
);

-- ---------- lista de desejos (separada do Quero ver) ----------
create table if not exists public.cena_wishlist (
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, media_type, tmdb_id)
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
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  position integer not null default 1,
  created_at timestamptz not null default now(),
  unique (list_id, media_type, tmdb_id)
);

-- ---------- quatro favoritos ----------
create table if not exists public.cena_favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  position integer not null check (position between 1 and 4),
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, media_type, position),
  unique (user_id, media_type, tmdb_id)
);

-- ---------- escolha de capa por usuário + filme ----------
create table if not exists public.cena_poster_choices (
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  poster_path text,
  custom_url text,
  updated_at timestamptz not null default now(),
  primary key (user_id, media_type, tmdb_id),
  check (poster_path is not null or custom_url is not null)
);

-- ---------- continuar vendo (opcional, marcação manual) ----------
create table if not exists public.cena_continue_watching (
  user_id uuid not null references auth.users(id) on delete cascade,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  tmdb_id integer not null,
  film jsonb not null,
  position_minutes integer not null check (position_minutes >= 0),
  updated_at timestamptz not null default now(),
  primary key (user_id, media_type, tmdb_id)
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
  add column if not exists date_precision text not null default 'dia' check (date_precision in ('dia', 'mes', 'ano')),
  add column if not exists tags text[] not null default '{}',
  add column if not exists rewatch boolean not null default false,
  add column if not exists with_whom text not null default '',
  add column if not exists where_watched text not null default '',
  add column if not exists updated_at timestamptz not null default now();
do $$
begin
  if exists (select 1 from pg_constraint where conname='cena_diary_entries_where_watched_check') then
    alter table public.cena_diary_entries drop constraint cena_diary_entries_where_watched_check;
    alter table public.cena_diary_entries add constraint cena_diary_entries_where_watched_check
      check (where_watched in ('', 'Cinema', 'Streaming', 'TV', 'DVD', 'Blu-ray'));
  end if;
end $$;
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

-- ---------- migração: séries + lista de desejos (banco existente) ----------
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


-- ---------- índices ----------
create index if not exists cena_diary_user_data_idx
  on public.cena_diary_entries (user_id, watched_on desc, created_at desc);
create index if not exists cena_diary_user_filme_idx
  on public.cena_diary_entries (user_id, media_type, tmdb_id);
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
alter table public.cena_wishlist enable row level security;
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

drop policy if exists "cena_wishlist_own" on public.cena_wishlist;
create policy "cena_wishlist_own" on public.cena_wishlist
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
grant select, insert, update, delete on public.cena_wishlist to authenticated;
grant select, insert, update, delete on public.cena_lists to authenticated;
grant select, insert, update, delete on public.cena_list_items to authenticated;
grant select, insert, update, delete on public.cena_favorites to authenticated;
grant select, insert, update, delete on public.cena_poster_choices to authenticated;
grant select, insert, update, delete on public.cena_continue_watching to authenticated;

-- Colunas do schema antigo que o site não envia: não podem travar insert com NOT NULL.
do $$
begin
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_profiles' and column_name='username') then
    alter table public.cena_profiles alter column username drop not null;
  end if;
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_lists' and column_name='name') then
    alter table public.cena_lists alter column name drop not null;
  end if;
  if exists (select 1 from information_schema.columns
             where table_schema='public' and table_name='cena_poster_choices' and column_name='poster_path') then
    alter table public.cena_poster_choices alter column poster_path drop not null;
  end if;
end $$;

-- ---------- migração: favoritos separados filmes/séries ----------
-- CENA — favoritos separados: 4 filmes + 4 séries (24/12/2026)
-- A tabela real tem PK em id e nenhuma unicidade de posição; esta migração
-- aditiva garante um favorito por (usuário, tipo, posição), preservando
-- os filmes favoritos já salvos nas posições deles. Idempotente.
update public.cena_favorites
   set media_type = 'movie'
 where media_type is null or media_type not in ('movie', 'tv');

do $$
begin
  if not exists (
    select 1 from pg_constraint
     where conrelid = 'public.cena_favorites'::regclass
       and conname = 'cena_favorites_user_media_position_key'
  ) then
    alter table public.cena_favorites
      add constraint cena_favorites_user_media_position_key
      unique (user_id, media_type, position);
  end if;
end $$;

-- ===== perfil completo (migracao-perfil-completo.sql) =====
-- CENA: perfil completo (protótipo cena-perfil-completo aprovado)
-- Migração aditiva: só adiciona colunas/índice, nada é removido.
alter table public.cena_profiles
  add column if not exists frase_cinema text,
  add column if not exists cidade text,
  add column if not exists link text,
  add column if not exists capa_url text,
  add column if not exists cor_destaque text not null default 'ambar',
  add column if not exists diario_publico boolean not null default false,
  add column if not exists mostrar_notas boolean not null default true,
  add column if not exists mostrar_atividade boolean not null default true,
  add column if not exists reduzir_animacoes boolean not null default false,
  add column if not exists som_retrospectiva boolean not null default true;

-- @usuário único sem diferenciar maiúsculas/minúsculas
create unique index if not exists cena_profiles_username_lower_idx
  on public.cena_profiles (lower(username))
  where username is not null and username <> '';

-- cor de destaque só entre as cinco do protótipo
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'cena_profiles_cor_destaque_check') then
    alter table public.cena_profiles
      add constraint cena_profiles_cor_destaque_check
      check (cor_destaque in ('ambar','verde-agua','vermelho','roxo','azul'));
  end if;
end $$;

grant select, insert, update on public.cena_profiles to authenticated;


-- ===== conta nova: isolamento de leitura + @usuário (migracao-conta-nova.sql) =====
-- Conta nova (segunda pessoa): isolamento de leitura + checagem de @usuário.
-- As políticas *_read com qual=true deixavam qualquer pessoa com a chave
-- pública ler diário/listas/favoritos de todo mundo. Escrita já era só do dono.
drop policy if exists "cena_profiles_read" on public.cena_profiles;
drop policy if exists "cena_diary_entries_read" on public.cena_diary_entries;
drop policy if exists "cena_watchlist_read" on public.cena_watchlist;
drop policy if exists "cena_lists_read" on public.cena_lists;
drop policy if exists "cena_list_items_read" on public.cena_list_items;
drop policy if exists "cena_favorites_read" on public.cena_favorites;
drop policy if exists "cena_poster_choices_read" on public.cena_poster_choices;
drop policy if exists "cena_continue_watching_read" on public.cena_continue_watching;

-- Disponibilidade do @usuário sem abrir a tabela de perfis:
-- responde só sim/não, nunca devolve linha de outra pessoa.
create or replace function public.cena_username_disponivel(p_username text)
returns boolean
language sql
security definer
set search_path = public
as $$
  select not exists (
    select 1 from public.cena_profiles
    where lower(username) = lower(trim(p_username))
      and id <> auth.uid()
  );
$$;
revoke all on function public.cena_username_disponivel(text) from public;
grant execute on function public.cena_username_disponivel(text) to authenticated;


-- ===== amizade (migracao-amizade.sql) =====
-- CENA: amizade (solicitação, aceite e perfil do amigo)
-- Privacidade: nenhuma política nova abre perfil/diário/favoritos.
-- A leitura do amigo passa só por funções security definer que
-- conferem amizade aceita e respeitam mostrar_notas/mostrar_atividade.
-- Anônimo não lê nada; quem não é amigo só vê nome, @ e foto na busca.

create table if not exists public.cena_friendships (
  requester_id uuid not null references auth.users(id) on delete cascade,
  addressee_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (requester_id, addressee_id),
  check (requester_id <> addressee_id)
);

-- Um par só, nos dois sentidos: nada de solicitação duplicada cruzada.
create unique index if not exists cena_friendships_par_unico_idx
  on public.cena_friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index if not exists cena_friendships_addressee_idx
  on public.cena_friendships (addressee_id, status);

alter table public.cena_friendships enable row level security;

-- Leitura direta: só as próprias relações. Escrita só pelas funções
-- abaixo (sem policy de insert/update/delete, ninguém forja aceite).
drop policy if exists "cena_friendships_own" on public.cena_friendships;
create policy "cena_friendships_own" on public.cena_friendships
  for select using (auth.uid() = requester_id or auth.uid() = addressee_id);

revoke all on public.cena_friendships from anon;
grant select on public.cena_friendships to authenticated;

create or replace function public.cena_sao_amigos(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.cena_friendships f
    where f.status = 'accepted'
      and ((f.requester_id = a and f.addressee_id = b)
        or (f.requester_id = b and f.addressee_id = a))
  );
$$;

-- Busca por @usuário ou nome: devolve só o cartão mínimo + a relação.
create or replace function public.cena_buscar_pessoas(p_termo text)
returns table (id uuid, display_name text, username text, avatar_url text,
               avatar_color text, relacao text)
language sql
stable
security definer
set search_path = public
as $$
  with termo as (select lower(trim(ltrim(coalesce(p_termo, ''), '@'))) as t)
  select p.id, p.display_name, p.username, p.avatar_url, p.avatar_color,
    case
      when f.status = 'accepted' then 'amigos'
      when f.status = 'pending' and f.requester_id = auth.uid() then 'enviada'
      when f.status = 'pending' then 'recebida'
      else 'nenhuma'
    end as relacao
  from public.cena_profiles p
  cross join termo
  left join public.cena_friendships f
    on (f.requester_id = auth.uid() and f.addressee_id = p.id)
    or (f.addressee_id = auth.uid() and f.requester_id = p.id)
  where auth.uid() is not null
    and p.id <> auth.uid()
    and length(termo.t) >= 2
    and (position(termo.t in lower(coalesce(p.username, ''))) > 0
      or position(termo.t in lower(coalesce(p.display_name, ''))) > 0)
  order by (lower(coalesce(p.username, '')) = termo.t) desc,
           p.display_name asc
  limit 20;
$$;

-- Minhas relações (amigos + pendências dos dois lados), cartão mínimo.
create or replace function public.cena_minhas_amizades()
returns table (outro_id uuid, display_name text, username text,
               avatar_url text, avatar_color text, status text,
               direcao text, created_at timestamptz, updated_at timestamptz)
language sql
stable
security definer
set search_path = public
as $$
  select p.id, p.display_name, p.username, p.avatar_url, p.avatar_color,
         f.status,
         case when f.requester_id = auth.uid() then 'enviada' else 'recebida' end,
         f.created_at, f.updated_at
  from public.cena_friendships f
  join public.cena_profiles p
    on p.id = case when f.requester_id = auth.uid() then f.addressee_id else f.requester_id end
  where auth.uid() is not null
    and (f.requester_id = auth.uid() or f.addressee_id = auth.uid())
  order by f.updated_at desc;
$$;

-- Enviar solicitação. Se a pessoa já tinha pedido pra mim, vira aceite
-- (pendência dos dois lados se resolve, sem duplicar linha).
create or replace function public.cena_amizade_enviar(p_outro uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_me uuid := auth.uid();
  v_row public.cena_friendships%rowtype;
begin
  if v_me is null then raise exception 'precisa estar logado'; end if;
  if p_outro is null or p_outro = v_me then raise exception 'amigo inválido'; end if;
  if not exists (select 1 from public.cena_profiles where id = p_outro) then
    raise exception 'pessoa não encontrada';
  end if;
  select * into v_row from public.cena_friendships f
   where (f.requester_id = v_me and f.addressee_id = p_outro)
      or (f.requester_id = p_outro and f.addressee_id = v_me);
  if found then
    if v_row.status = 'accepted' then return 'amigos'; end if;
    if v_row.requester_id = v_me then return 'enviada'; end if;
    update public.cena_friendships
       set status = 'accepted', updated_at = now()
     where requester_id = p_outro and addressee_id = v_me;
    return 'amigos';
  end if;
  insert into public.cena_friendships (requester_id, addressee_id)
  values (v_me, p_outro);
  return 'enviada';
end;
$$;

-- Aceitar ou recusar: só quem recebeu, só pendência.
create or replace function public.cena_amizade_responder(p_outro uuid, p_aceitar boolean)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'precisa estar logado'; end if;
  if p_aceitar then
    update public.cena_friendships
       set status = 'accepted', updated_at = now()
     where requester_id = p_outro and addressee_id = v_me and status = 'pending';
    if not found then raise exception 'solicitação não encontrada'; end if;
    return 'amigos';
  end if;
  delete from public.cena_friendships
   where requester_id = p_outro and addressee_id = v_me and status = 'pending';
  if not found then raise exception 'solicitação não encontrada'; end if;
  return 'recusada';
end;
$$;

-- Cancelar solicitação enviada ou desfazer amizade.
create or replace function public.cena_amizade_remover(p_outro uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_me uuid := auth.uid();
begin
  if v_me is null then raise exception 'precisa estar logado'; end if;
  delete from public.cena_friendships f
   where (f.requester_id = v_me and f.addressee_id = p_outro)
      or (f.requester_id = p_outro and f.addressee_id = v_me);
  return found;
end;
$$;

-- Página do amigo: cartão mínimo pra quem não é amigo; perfil completo,
-- favoritos, últimos registros e resumo só pra amigo aceito (ou a si),
-- respeitando mostrar_atividade (registros) e mostrar_notas (notas).
create or replace function public.cena_perfil_amigo(p_chave text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_me uuid := auth.uid();
  v_chave text := lower(trim(ltrim(coalesce(p_chave, ''), '@')));
  v_p public.cena_profiles%rowtype;
  v_relacao text;
  v_amigo boolean;
  v_resultado jsonb;
begin
  if v_me is null or v_chave = '' then return null; end if;
  select * into v_p from public.cena_profiles p
   where lower(coalesce(p.username, '')) = v_chave or p.id::text = v_chave
   limit 1;
  if not found then return null; end if;

  if v_p.id = v_me then
    v_relacao := 'eu';
  else
    select case
             when f.status = 'accepted' then 'amigos'
             when f.requester_id = v_me then 'enviada'
             else 'recebida'
           end
      into v_relacao
      from public.cena_friendships f
     where (f.requester_id = v_me and f.addressee_id = v_p.id)
        or (f.requester_id = v_p.id and f.addressee_id = v_me);
    v_relacao := coalesce(v_relacao, 'nenhuma');
  end if;
  v_amigo := v_relacao in ('amigos', 'eu');

  v_resultado := jsonb_build_object(
    'relacao', v_relacao,
    'perfil', jsonb_build_object(
      'id', v_p.id,
      'display_name', v_p.display_name,
      'username', v_p.username,
      'avatar_url', v_p.avatar_url,
      'avatar_color', v_p.avatar_color
    )
  );
  if not v_amigo then
    return v_resultado;
  end if;

  v_resultado := jsonb_set(v_resultado, '{perfil}', v_resultado->'perfil' || jsonb_build_object(
    'bio', v_p.bio,
    'frase_cinema', v_p.frase_cinema,
    'cidade', v_p.cidade,
    'link', v_p.link,
    'capa_url', v_p.capa_url,
    'cor_destaque', v_p.cor_destaque,
    'diario_publico', v_p.diario_publico,
    'mostrar_notas', v_p.mostrar_notas,
    'mostrar_atividade', v_p.mostrar_atividade,
    'created_at', v_p.created_at
  ));

  v_resultado := v_resultado || jsonb_build_object(
    'favoritos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'position', f.position, 'media_type', f.media_type,
               'tmdb_id', f.tmdb_id, 'film', f.film)
             order by f.media_type, f.position)
      from public.cena_favorites f where f.user_id = v_p.id
    ), '[]'::jsonb),
    'registros', case when v_p.mostrar_atividade then coalesce((
      select jsonb_agg(x order by x->>'watched_on' desc, x->>'created_at' desc)
      from (
        select jsonb_build_object(
                 'tmdb_id', e.tmdb_id, 'media_type', e.media_type,
                 'status', e.status, 'film', e.film,
                 'watched_on', e.watched_on, 'date_precision', e.date_precision,
                 'rating', case when v_p.mostrar_notas then e.rating end,
                 'liked', case when v_p.mostrar_notas then e.liked else false end,
                 'created_at', e.created_at) as x
        from public.cena_diary_entries e
        where e.user_id = v_p.id
        order by e.watched_on desc, e.created_at desc
        limit 12
      ) s
    ), '[]'::jsonb) else '[]'::jsonb end,
    'resumo', jsonb_build_object(
      'registros', (select count(*) from public.cena_diary_entries e where e.user_id = v_p.id),
      'filmes', (select count(distinct e.tmdb_id) from public.cena_diary_entries e
                  where e.user_id = v_p.id and e.media_type = 'movie'),
      'series', (select count(distinct e.tmdb_id) from public.cena_diary_entries e
                  where e.user_id = v_p.id and e.media_type = 'tv'),
      'nota_media', case when v_p.mostrar_notas then
        (select round(avg(e.rating)::numeric, 1) from public.cena_diary_entries e
          where e.user_id = v_p.id and e.rating is not null) end,
      'distribuicao', case when v_p.mostrar_notas then coalesce((
        select jsonb_agg(coalesce(c.n, 0) order by v.n)
        from generate_series(1, 10) as v(n)
        left join (
          select ceil(e.rating)::int as faixa, count(*) as n
          from public.cena_diary_entries e
          where e.user_id = v_p.id and e.rating is not null
          group by 1
        ) c on c.faixa = v.n
      ), '[]'::jsonb) else '[]'::jsonb end
    )
  );
  return v_resultado;
end;
$$;

revoke all on function public.cena_sao_amigos(uuid, uuid) from public;
revoke all on function public.cena_buscar_pessoas(text) from public;
revoke all on function public.cena_minhas_amizades() from public;
revoke all on function public.cena_amizade_enviar(uuid) from public;
revoke all on function public.cena_amizade_responder(uuid, boolean) from public;
revoke all on function public.cena_amizade_remover(uuid) from public;
revoke all on function public.cena_perfil_amigo(text) from public;
grant execute on function public.cena_buscar_pessoas(text) to authenticated;
grant execute on function public.cena_minhas_amizades() to authenticated;
grant execute on function public.cena_amizade_enviar(uuid) to authenticated;
grant execute on function public.cena_amizade_responder(uuid, boolean) to authenticated;
grant execute on function public.cena_amizade_remover(uuid) to authenticated;
grant execute on function public.cena_perfil_amigo(text) to authenticated;
-- "Não tenho interesse" por conta, não só no aparelho.
-- Antes o descarte morava apenas no localStorage: trocar de aparelho
-- (iPhone/notebook) ou limpar o navegador fazia a recomendação voltar.
-- Agora cada conta guarda os descartados no banco, com RLS do dono.
create table if not exists public.cena_dismissed (
  user_id uuid not null references auth.users(id) on delete cascade,
  tmdb_id bigint not null,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  film jsonb,
  created_at timestamptz not null default now(),
  primary key (user_id, tmdb_id, media_type)
);

alter table public.cena_dismissed enable row level security;

drop policy if exists "cena_dismissed_own" on public.cena_dismissed;
create policy "cena_dismissed_own" on public.cena_dismissed
  for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

revoke all on public.cena_dismissed from public;
revoke all on public.cena_dismissed from anon;
grant select, insert, update, delete on public.cena_dismissed to authenticated;
-- Cache compartilhado do Critics Consensus (Rotten Tomatoes).
-- Consenso é dado público do filme, não do usuário: qualquer conta
-- que já buscou uma obra deixa o texto aqui e o próximo toque (em
-- qualquer aparelho) lê daqui em milissegundos, sem depender do
-- serviço do consenso acordado. Leitura pública, escrita só de
-- conta logada e com formato conferido.
create table if not exists public.cena_rt_consenso (
  tmdb_id bigint not null,
  media_type text not null default 'movie' check (media_type in ('movie', 'tv')),
  encontrado boolean not null default false,
  consenso text check (consenso is null or char_length(consenso) between 10 and 2000),
  traduzido text check (traduzido is null or char_length(traduzido) between 10 and 2000),
  sentimento text,
  titulo_rt text,
  ano_rt integer,
  temporada integer,
  url text check (url is null or url like 'https://www.rottentomatoes.com/%'),
  updated_at timestamptz not null default now(),
  primary key (tmdb_id, media_type),
  check (not encontrado or consenso is not null)
);

alter table public.cena_rt_consenso enable row level security;

drop policy if exists "cena_rt_consenso_leitura" on public.cena_rt_consenso;
create policy "cena_rt_consenso_leitura" on public.cena_rt_consenso
  for select using (true);

drop policy if exists "cena_rt_consenso_inserir" on public.cena_rt_consenso;
create policy "cena_rt_consenso_inserir" on public.cena_rt_consenso
  for insert to authenticated with check (true);

-- Atualizar só para completar tradução que falta ou refrescar
-- registro com mais de 6 horas: ninguém reescreve consenso fresco.
drop policy if exists "cena_rt_consenso_atualizar" on public.cena_rt_consenso;
create policy "cena_rt_consenso_atualizar" on public.cena_rt_consenso
  for update to authenticated
  using (traduzido is null or updated_at < now() - interval '6 hours')
  with check (true);

revoke all on public.cena_rt_consenso from public;
grant select on public.cena_rt_consenso to anon, authenticated;
grant insert, update on public.cena_rt_consenso to authenticated;
