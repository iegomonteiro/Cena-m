-- Precisão da data do registro: dia exato, mês e ano ou só o ano.
-- watched_on continua guardando a data-base (1º do mês/ano quando a
-- precisão é menor); a exibição e o agrupamento usam date_precision,
-- sem inventar dia nem mês. Registros existentes ficam 'dia'.
alter table public.cena_diary_entries
  add column if not exists date_precision text not null default 'dia'
  check (date_precision in ('dia', 'mes', 'ano'));
