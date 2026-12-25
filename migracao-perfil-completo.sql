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
