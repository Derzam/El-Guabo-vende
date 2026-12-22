-- Guabo Vende: tablas, permisos y reglas de aprobación.
-- Ya aplicado en el proyecto guabo-vende (21-dic-2026). Sirve para crear otra copia desde cero.
begin;

create table public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

create table public.listings (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null default auth.uid() references auth.users (id) on delete cascade,
  kind text not null check (kind in ('p', 's')),
  title text not null check (char_length(btrim(title)) between 4 and 70),
  price numeric(10, 2) check (price >= 0),
  cat text not null check (cat in ('agro','hogar','ropa','tecno','moto','arreglo','belleza','flete','otros')),
  descr text not null check (char_length(btrim(descr)) between 1 and 800),
  who text not null check (char_length(btrim(who)) between 1 and 50),
  tel text not null check (tel ~ '^09[0-9]{8}$'),
  place text not null check (place in ('El Guabo','Barbones','La Iberia','Tendales','Río Bonito')),
  ship boolean not null default false,
  zones text check (char_length(zones) <= 120),   -- servicios: zonas que atiende
  hours text check (char_length(hours) <= 120),   -- horario de atención
  price_from boolean not null default false,      -- el precio es "desde"
  photo text,                                     -- portada
  photos text[] not null default '{}' check (cardinality(photos) <= 4 and (photo is not null or cardinality(photos) = 0)),  -- otras fotos
  sold boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reason text check (char_length(reason) <= 300),
  rev integer not null default 1,
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  top_until timestamptz,                          -- destacado hasta
  -- Texto sin tildes ni mayúsculas para buscar. Las etiquetas son las de "cats" en index.html.
  buscar text generated always as (
    lower(regexp_replace(normalize(
      title || ' ' || descr || ' ' || who || ' ' || coalesce(zones, '') || ' ' ||
      case cat when 'agro' then 'Productos agro' when 'hogar' then 'Hogar'
        when 'ropa' then 'Ropa y calzado' when 'tecno' then 'Celulares y tecnología' when 'moto' then 'Vehículos y repuestos'
        when 'arreglo' then 'Arreglos y oficios' when 'belleza' then 'Belleza y salud' when 'flete' then 'Transporte y fletes'
        else 'Otros' end, NFD), '[\u0300-\u036f]', '', 'g'))
  ) stored
);
create index listings_public_idx on public.listings (approved_at desc) where status = 'approved' and not sold;
create index listings_owner_idx on public.listings (owner);
create index listings_photo_idx on public.listings (photo);

-- Reportes: una persona con cuenta puede reportar cada anuncio una vez. Solo los lee el administrador.
create table public.reports (
  id bigint generated always as identity primary key,
  listing_id uuid not null references public.listings (id) on delete cascade,
  reporter uuid not null default auth.uid() references auth.users (id) on delete cascade,
  reason text not null check (char_length(btrim(reason)) between 1 and 300),
  created_at timestamptz not null default now(),
  unique (listing_id, reporter)
);
create index reports_reporter_idx on public.reports (reporter);

-- Negocios: cada cuenta puede tener uno. Aquí solo está lo aprobado, que es público y nadie escribe directo.
create table public.shops (
  owner uuid primary key references auth.users (id) on delete cascade,
  slug text not null unique,                     -- dirección: /negocio/slug. No cambia al editar.
  name text not null, descr text not null, tel text not null, place text not null,
  addr text, hours text, logo text,
  approved_at timestamptz not null default now(),
  verified boolean not null default false
);

-- Lo que envía el vendedor. Mientras se revisa, la página aprobada sigue visible sin cambios.
create table public.shop_requests (
  owner uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 2 and 50),
  descr text not null check (char_length(btrim(descr)) between 1 and 600),
  tel text not null check (tel ~ '^09[0-9]{8}$'),
  place text not null check (place in ('El Guabo','Barbones','La Iberia','Tendales','Río Bonito')),
  addr text check (char_length(addr) <= 120),
  hours text check (char_length(hours) <= 120),
  logo text,
  status text not null default 'pending' check (status in ('pending', 'rejected')),
  reason text check (char_length(reason) <= 300),
  rev integer not null default 1,
  created_at timestamptz not null default now()
);

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.admins a where a.user_id = (select auth.uid())) $$;

-- Aquí vive la regla principal: lo que envía un vendedor siempre queda pendiente.
create function public.guard_listing() returns trigger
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
create trigger guard_listing before insert or update on public.listings
for each row execute function public.guard_listing();

-- Al enviar o cambiar los datos, la solicitud vuelve a quedar pendiente.
create function public.guard_shop_request() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    new.status := 'pending'; new.reason := null; new.rev := old.rev + 1; new.created_at := now();
  end if;
  if new.logo is not null and new.logo !~ ('^' || new.owner::text || '/[0-9a-f-]{36}\.(jpg|webp)$') then
    raise exception 'FOTO_NO_VALIDA';
  end if;
  return new;
end $$;
create trigger guard_shop_request before insert or update of name, descr, tel, place, addr, hours, logo
on public.shop_requests for each row execute function public.guard_shop_request();

-- p_rev: si el vendedor cambió los datos mientras se revisaban, no se aprueban y devuelve null.
create function public.approve_shop(p_owner uuid, p_rev integer) returns text
language plpgsql security definer set search_path = '' as $$
declare q public.shop_requests; base text; s text; n integer := 1;
begin
  if not public.is_admin() then raise exception 'SOLO_ADMIN' using errcode = '42501'; end if;
  select * into q from public.shop_requests where owner = p_owner and rev = p_rev and status = 'pending' for update;
  if not found then return null; end if;
  select slug into s from public.shops where owner = p_owner;
  if s is null then
    base := coalesce(nullif(btrim(regexp_replace(lower(regexp_replace(normalize(q.name, NFD), '[\u0300-\u036f]', '', 'g')), '[^a-z0-9]+', '-', 'g'), '-'), ''), 'negocio');
    s := base;
    while exists (select 1 from public.shops where slug = s) loop n := n + 1; s := base || '-' || n; end loop;
  end if;
  insert into public.shops as t (owner, slug, name, descr, tel, place, addr, hours, logo)
  values (q.owner, s, q.name, q.descr, q.tel, q.place, q.addr, q.hours, q.logo)
  on conflict (owner) do update set name = excluded.name, descr = excluded.descr, tel = excluded.tel,
    place = excluded.place, addr = excluded.addr, hours = excluded.hours, logo = excluded.logo;
  delete from public.shop_requests where owner = p_owner;
  return s;
end $$;

create function public.reject_shop(p_owner uuid, p_rev integer, p_reason text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'SOLO_ADMIN' using errcode = '42501'; end if;
  update public.shop_requests set status = 'rejected', reason = p_reason
  where owner = p_owner and rev = p_rev and status = 'pending';
  return found;
end $$;

-- Quita del sitio un negocio ya aprobado y le deja el motivo al vendedor. Sus anuncios no cambian.
create function public.retire_shop(p_owner uuid, p_reason text) returns boolean
language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'SOLO_ADMIN' using errcode = '42501'; end if;
  insert into public.shop_requests (owner, name, descr, tel, place, addr, hours, logo)
  select owner, name, descr, tel, place, addr, hours, logo from public.shops where owner = p_owner
  on conflict (owner) do nothing;
  update public.shop_requests set status = 'rejected', reason = p_reason where owner = p_owner;
  delete from public.shops where owner = p_owner;
  return found;
end $$;

alter table public.admins enable row level security;
alter table public.listings enable row level security;
alter table public.reports enable row level security;

create policy "reportar" on public.reports for insert to authenticated
  with check (reporter = (select auth.uid())
    and exists (select 1 from public.listings l where l.id = listing_id and l.status = 'approved' and not l.sold));
create policy "admin lee reportes" on public.reports for select to authenticated
  using ((select public.is_admin()));
create policy "admin cierra reportes" on public.reports for delete to authenticated
  using ((select public.is_admin()));

create policy "ver aprobados" on public.listings for select to anon, authenticated
  using (status = 'approved' and not sold);
create policy "ver los propios" on public.listings for select to authenticated
  using (owner = (select auth.uid()));
create policy "admin ve todo" on public.listings for select to authenticated
  using ((select public.is_admin()));
create policy "crear propios" on public.listings for insert to authenticated
  with check (owner = (select auth.uid()));
create policy "cambiar propios" on public.listings for update to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));
create policy "admin cambia" on public.listings for update to authenticated
  using ((select public.is_admin())) with check ((select public.is_admin()));
create policy "borrar propios" on public.listings for delete to authenticated
  using (owner = (select auth.uid()));

revoke all on public.admins, public.listings, public.reports from anon, authenticated;
grant select on public.listings to anon;
grant select, insert, update, delete on public.listings to authenticated;
grant select, delete on public.reports to authenticated;
grant insert (listing_id, reason) on public.reports to authenticated;
revoke execute on function public.guard_listing() from public, anon, authenticated;
revoke execute on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

alter table public.shops enable row level security;
alter table public.shop_requests enable row level security;
create policy "ver negocios" on public.shops for select to anon, authenticated using (true);
create policy "borrar mi negocio" on public.shops for delete to authenticated using (owner = (select auth.uid()));
create policy "ver solicitudes" on public.shop_requests for select to authenticated
  using (owner = (select auth.uid()) or (select public.is_admin()));
create policy "crear mi solicitud" on public.shop_requests for insert to authenticated
  with check (owner = (select auth.uid()));
create policy "cambiar mi solicitud" on public.shop_requests for update to authenticated
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));
create policy "borrar mi solicitud" on public.shop_requests for delete to authenticated
  using (owner = (select auth.uid()));
revoke all on public.shops, public.shop_requests from anon, authenticated;
grant select on public.shops to anon, authenticated;
grant delete on public.shops to authenticated;
grant select, delete on public.shop_requests to authenticated;
grant insert (name, descr, tel, place, addr, hours, logo), update (name, descr, tel, place, addr, hours, logo)
  on public.shop_requests to authenticated;
revoke execute on function public.guard_shop_request() from public, anon, authenticated;
revoke execute on function public.approve_shop(uuid, integer), public.reject_shop(uuid, integer, text), public.retire_shop(uuid, text) from public, anon;
grant execute on function public.approve_shop(uuid, integer), public.reject_shop(uuid, integer, text), public.retire_shop(uuid, text) to authenticated;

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

-- Fotos: cada vendedor sube a su carpeta. Una foto en uso no se puede cambiar ni borrar,
-- para que nadie la reemplace después de la aprobación.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 1048576, array['image/webp', 'image/jpeg']);

-- La miniatura (…-m) y la copia para redes (…-s.jpg) quedan tan protegidas como su foto.
create function public.photo_in_use(p text) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.listings l where l.photo = any (f.n) or l.photos && f.n)
  or exists (select 1 from public.shops s where s.logo = any (f.n))
  or exists (select 1 from public.shop_requests q where q.logo = any (f.n))
  from (select array[b || '.webp', b || '.jpg'] n from regexp_replace(p, '(-[ms])?\.[a-z]+$', '') b) f $$;
revoke execute on function public.photo_in_use(text) from public, anon;
grant execute on function public.photo_in_use(text) to authenticated;

create policy "ver fotos propias" on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "subir fotos propias" on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text
    and not public.photo_in_use(name));
create policy "borrar fotos sin uso" on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text
    and not public.photo_in_use(name));

commit;
