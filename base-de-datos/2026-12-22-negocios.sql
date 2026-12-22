-- Páginas de negocios. Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
begin;

-- Negocios: cada cuenta puede tener uno. Aquí solo está lo aprobado, que es público y nadie escribe directo.
create table public.shops (
  owner uuid primary key references auth.users (id) on delete cascade,
  slug text not null unique,                     -- dirección: /negocio/slug. No cambia al editar.
  name text not null, descr text not null, tel text not null, place text not null,
  addr text, hours text, logo text,
  approved_at timestamptz not null default now()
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

-- Los negocios aprobados cambian precios sin revisión y pueden tener 40 anuncios pendientes.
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
    if (new.kind, new.title, new.cat, new.descr, new.who, new.tel, new.place, new.ship, new.photo, new.zones, new.hours)
       is distinct from
       (old.kind, old.title, old.cat, old.descr, old.who, old.tel, old.place, old.ship, old.photo, old.zones, old.hours)
       or ((new.price, new.price_from) is distinct from (old.price, old.price_from) and not (shop and old.status = 'approved')) then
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

-- El logo aprobado o en revisión no se puede cambiar ni borrar.
create or replace function public.photo_in_use(p text) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.listings l where l.photo = regexp_replace(p, '-m(\.[a-z]+)$', '\1'))
  or exists (select 1 from public.shops s where s.logo = p)
  or exists (select 1 from public.shop_requests q where q.logo = p) $$;

commit;
