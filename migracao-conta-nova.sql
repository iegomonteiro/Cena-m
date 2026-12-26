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
