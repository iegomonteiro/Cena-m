-- CENA: campo Onde troca HAVEN por TV (pedido do Iego em 25/12/2026).
-- Registros antigos salvos como HAVEN passam a TV no banco.
alter table public.cena_diary_entries
  drop constraint if exists cena_diary_entries_where_watched_check;
update public.cena_diary_entries
  set where_watched = 'TV'
  where where_watched = 'HAVEN';
alter table public.cena_diary_entries
  add constraint cena_diary_entries_where_watched_check
  check (where_watched in ('', 'Cinema', 'Streaming', 'TV', 'DVD', 'Blu-ray'));
