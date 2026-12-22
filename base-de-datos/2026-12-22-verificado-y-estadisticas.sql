-- Distintivo y estadísticas. Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
begin;

alter table public.shops add column verified boolean not null default false;

-- Distintivo "Verificado": solo lo pone o lo quita el administrador, y se conserva al editar el negocio.
create function public.verify_shop(p_owner uuid, p_yes boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'SOLO_ADMIN' using errcode = '42501'; end if;
  update public.shops set verified = p_yes where owner = p_owner;
  return found;
end $$;
revoke execute on function public.verify_shop(uuid, boolean) from public, anon;
grant execute on function public.verify_shop(uuid, boolean) to authenticated;

-- Visitas y toques en WhatsApp: un total por anuncio y día, sin datos de quien visita.
-- Es una medida aproximada: el navegador evita repetir, pero alguien podría inflarla.
create table public.listing_stats (
  listing_id uuid not null references public.listings (id) on delete cascade,
  day date not null default (now() at time zone 'America/Guayaquil')::date,
  views integer not null default 0,
  taps integer not null default 0,
  primary key (listing_id, day)
);
alter table public.listing_stats enable row level security;
create policy "ver mis estadísticas" on public.listing_stats for select to authenticated
  using (exists (select 1 from public.listings l where l.id = listing_id and l.owner = (select auth.uid())));
revoke all on public.listing_stats from anon, authenticated;
grant select on public.listing_stats to authenticated;

-- Solo cuenta anuncios publicados, y no cuenta al dueño ni al administrador.
create function public.count_event(p_listing uuid, p_tap boolean) returns void
language sql volatile security definer set search_path = '' as $$
  insert into public.listing_stats as s (listing_id, views, taps)
  select l.id, (not p_tap)::int, p_tap::int from public.listings l
  where l.id = p_listing and l.status = 'approved' and not l.sold
    and l.owner is distinct from (select auth.uid()) and not public.is_admin()
  on conflict (listing_id, day) do update set views = s.views + excluded.views, taps = s.taps + excluded.taps;
$$;
revoke execute on function public.count_event(uuid, boolean) from public;
grant execute on function public.count_event(uuid, boolean) to anon, authenticated;

create function public.my_stats() returns table (listing_id uuid, views int, taps int, views7 int, taps7 int)
language sql stable security invoker set search_path = '' as $$
  select s.listing_id, sum(s.views)::int, sum(s.taps)::int,
    coalesce(sum(s.views) filter (where s.day > d.hoy - 7), 0)::int, coalesce(sum(s.taps) filter (where s.day > d.hoy - 7), 0)::int
  from public.listing_stats s, (select (now() at time zone 'America/Guayaquil')::date hoy) d group by s.listing_id;
$$;
revoke execute on function public.my_stats() from public, anon;
grant execute on function public.my_stats() to authenticated;

commit;
