-- CENA: avaliação por nota de 0,5 a 10 (antes: estrelas de 0,5 a 5).
-- Idempotente: só converte se a regra antiga ainda estiver valendo.
do $$
declare
  regra text;
begin
  select pg_get_constraintdef(oid) into regra
  from pg_constraint
  where conrelid = 'public.cena_diary_entries'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) like '%rating%'
  limit 1;

  if regra is not null and regra like '%<= (5)%' then
    execute 'alter table public.cena_diary_entries drop constraint ' ||
      (select quote_ident(conname) from pg_constraint
       where conrelid = 'public.cena_diary_entries'::regclass
         and contype = 'c'
         and pg_get_constraintdef(oid) like '%rating%'
       limit 1);
    alter table public.cena_diary_entries
      alter column rating type numeric(3,1);
    update public.cena_diary_entries
      set rating = rating * 2
      where rating is not null;
    alter table public.cena_diary_entries
      add constraint cena_diary_entries_rating_check
      check (rating is null or (rating >= 0.5 and rating <= 10));
  end if;
end $$;
