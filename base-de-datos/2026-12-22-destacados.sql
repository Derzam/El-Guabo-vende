-- Anuncios destacados. Solo para copias creadas antes de este cambio: esquema.sql ya lo incluye.
begin;

alter table public.listings add column top_until timestamptz;

-- Igual que antes, pero el vendedor no puede tocar top_until.
create or replace function public.guard_listing() returns trigger
language plpgsql security definer set search_path = '' as $$
declare admin boolean := public.is_admin();
  shop boolean := exists (select 1 from public.shops s where s.owner = case when tg_op = 'INSERT' then new.owner else old.owner end);
begin
  if tg_op = 'INSERT' then
    -- Un candado por vendedor evita pasar el límite con envíos simultáneos.
    perform pg_advisory_xact_lock(hashtextextended(new.owner::text, 0));
    if (select count(*) from public.listings l where l.owner = new.owner and l.status = 'pending') >= (case when shop then 40 else 10 end) then
      raise exception 'LIMITE_PENDIENTES';
    end if;
    new.status := 'pending'; new.reason := null; new.sold := false;
    new.rev := 1; new.created_at := now(); new.approved_at := null; new.top_until := null;
  else
    if not admin then new.top_until := old.top_until; end if;
    new.id := old.id; new.owner := old.owner; new.created_at := old.created_at;
    new.approved_at := old.approved_at; new.rev := old.rev + 1;
    -- Un negocio aprobado cambia el precio de sus anuncios publicados sin pasar por revisión.
    if (new.kind, new.title, new.cat, new.descr, new.who, new.tel, new.place, new.ship, new.photo, new.photos, new.zones, new.hours)
       is distinct from
       (old.kind, old.title, old.cat, old.descr, old.who, old.tel, old.place, old.ship, old.photo, old.photos, old.zones, old.hours)
       or ((new.price, new.price_from) is distinct from (old.price, old.price_from) and not (shop and old.status = 'approved')) then
      new.status := 'pending'; new.reason := null;
    elsif not admin then
      new.status := old.status; new.reason := old.reason;
    elsif new.status = 'approved' then
      new.reason := null;
      if old.status <> 'approved' then new.approved_at := now(); end if;
    end if;
  end if;
  if new.photo !~ ('^' || new.owner::text || '/[0-9a-f-]{36}\.(jpg|webp)$')
     or exists (select 1 from unnest(new.photos) x where x is null or x !~ ('^' || new.owner::text || '/[0-9a-f-]{36}\.(jpg|webp)$')) then
    raise exception 'FOTO_NO_VALIDA';
  end if;
  return new;
end $$;

-- Destacados: solo los pone o los quita el administrador, y vencen solos.
-- El tiempo nuevo se suma al que queda. Con 0 días se quita. Devuelve hasta cuándo queda destacado.
create function public.feature_listing(p_id uuid, p_days integer) returns timestamptz
language plpgsql security definer set search_path = '' as $$
declare hasta timestamptz;
begin
  if not public.is_admin() then raise exception 'SOLO_ADMIN' using errcode = '42501'; end if;
  if p_days is null or p_days not between 0 and 90 then raise exception 'DIAS_NO_VALIDOS'; end if;
  update public.listings set top_until = case when p_days > 0 then greatest(top_until, now()) + make_interval(days => p_days) end
    where id = p_id and status = 'approved' and not sold returning top_until into hasta;
  if not found then raise exception 'NO_PUBLICADO'; end if;
  return hasta;
end $$;
revoke execute on function public.feature_listing(uuid, integer) from public, anon;
grant execute on function public.feature_listing(uuid, integer) to authenticated;

-- Campo calculado: la API lo usa para ordenar, así un destacado vencido vuelve solo a su lugar.
create function public.destacado(l public.listings) returns boolean
language sql stable set search_path = '' as $$ select coalesce(l.top_until > now(), false) $$;
revoke execute on function public.destacado(public.listings) from public;
grant execute on function public.destacado(public.listings) to anon, authenticated;

commit;
