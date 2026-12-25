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
