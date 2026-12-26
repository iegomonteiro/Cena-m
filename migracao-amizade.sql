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
