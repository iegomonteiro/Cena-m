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
