-- Fotos en WebP con miniatura, y búsqueda en la base para cargar los anuncios por partes.
-- Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
begin;

update storage.buckets set allowed_mime_types = array['image/webp', 'image/jpeg'] where id = 'fotos';

-- La miniatura (…-m.webp) queda tan protegida como su foto.
create or replace function public.photo_in_use(p text) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.listings l where l.photo = regexp_replace(p, '-m(\.[a-z]+)$', '\1')) $$;

-- Texto del anuncio sin tildes ni mayúsculas. Las etiquetas son las de "cats" en index.html.
alter table public.listings add column buscar text generated always as (
  lower(regexp_replace(normalize(
    title || ' ' || descr || ' ' || who || ' ' || coalesce(zones, '') || ' ' ||
    case cat when 'comida' then 'Comida' when 'agro' then 'Agro y mariscos' when 'hogar' then 'Hogar'
      when 'ropa' then 'Ropa y calzado' when 'tecno' then 'Celulares y tecnología' when 'moto' then 'Vehículos y repuestos'
      when 'arreglo' then 'Arreglos y oficios' when 'belleza' then 'Belleza y salud' when 'flete' then 'Transporte y fletes'
      else 'Otros' end, NFD), '[\u0300-\u036f]', '', 'g'))
) stored;

-- Acepta fotos .webp además de .jpg; el resto de la regla no cambia.
create or replace function public.guard_listing() returns trigger
language plpgsql security definer set search_path = '' as $$
declare admin boolean := public.is_admin();
begin
  if tg_op = 'INSERT' then
    -- Un candado por vendedor evita pasar el límite con envíos simultáneos.
    perform pg_advisory_xact_lock(hashtextextended(new.owner::text, 0));
    if (select count(*) from public.listings l where l.owner = new.owner and l.status = 'pending') >= 10 then
      raise exception 'LIMITE_PENDIENTES';
    end if;
    new.status := 'pending'; new.reason := null; new.sold := false;
    new.rev := 1; new.created_at := now(); new.approved_at := null;
  else
    new.id := old.id; new.owner := old.owner; new.created_at := old.created_at;
    new.approved_at := old.approved_at; new.rev := old.rev + 1;
    if (new.kind, new.title, new.price, new.cat, new.descr, new.who, new.tel, new.place, new.ship, new.photo, new.zones, new.hours, new.price_from)
       is distinct from
       (old.kind, old.title, old.price, old.cat, old.descr, old.who, old.tel, old.place, old.ship, old.photo, old.zones, old.hours, old.price_from) then
      new.status := 'pending'; new.reason := null;
    elsif not admin then
      new.status := old.status; new.reason := old.reason;
    elsif new.status = 'approved' then
      new.reason := null;
      if old.status <> 'approved' then new.approved_at := now(); end if;
    end if;
  end if;
  if new.photo is not null and new.photo !~ ('^' || new.owner::text || '/[0-9a-f-]{36}\.(jpg|webp)$') then
    raise exception 'FOTO_NO_VALIDA';
  end if;
  return new;
end $$;
commit;
