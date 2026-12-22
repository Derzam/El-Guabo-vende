-- Hasta cinco fotos por anuncio y copia JPEG para la vista previa en redes.
-- Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
begin;

alter table public.listings add column photos text[] not null default '{}' check (cardinality(photos) <= 4 and (photo is not null or cardinality(photos) = 0));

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
    new.rev := 1; new.created_at := now(); new.approved_at := null;
  else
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

-- La miniatura (…-m) y la copia para redes (…-s.jpg) quedan tan protegidas como su foto.
create or replace function public.photo_in_use(p text) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.listings l where l.photo = any (f.n) or l.photos && f.n)
  or exists (select 1 from public.shops s where s.logo = any (f.n))
  or exists (select 1 from public.shop_requests q where q.logo = any (f.n))
  from (select array[b || '.webp', b || '.jpg'] n from regexp_replace(p, '(-[ms])?\.[a-z]+$', '') b) f $$;

commit;
