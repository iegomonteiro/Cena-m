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
