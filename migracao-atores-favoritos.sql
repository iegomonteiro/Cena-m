-- CENA: atores favoritos no Perfil (25/12/2026)
-- Migração aditiva: só adiciona a coluna jsonb, nada é removido.
-- Formato: [{"position":1,"tmdb_id":123,"name":"...","profile_path":"/x.jpg","known_for":"..."}]
alter table public.cena_profiles
  add column if not exists atores_favoritos jsonb not null default '[]'::jsonb;

-- A RLS "cena_profiles_own" e os GRANTs de cena_profiles já existem
-- (supabase-setup.sql); reforça o grant para a coluna nova ser acessível.
grant select, insert, update on public.cena_profiles to authenticated;
