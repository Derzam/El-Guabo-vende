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
  cat text not null check (cat in ('comida','agro','hogar','ropa','tecno','moto','arreglo','belleza','flete','otros')),
  descr text not null check (char_length(btrim(descr)) between 1 and 800),
  who text not null check (char_length(btrim(who)) between 1 and 50),
  tel text not null check (tel ~ '^09[0-9]{8}$'),
  place text not null check (place in ('El Guabo','Barbones','La Iberia','Tendales','Río Bonito')),
  ship boolean not null default false,
  zones text check (char_length(zones) <= 120),   -- servicios: zonas que atiende
  hours text check (char_length(hours) <= 120),   -- horario de atención
  price_from boolean not null default false,      -- el precio es "desde"
  photo text,
  sold boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reason text check (char_length(reason) <= 300),
  rev integer not null default 1,
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  -- Texto sin tildes ni mayúsculas para buscar. Las etiquetas son las de "cats" en index.html.
  buscar text generated always as (
    lower(regexp_replace(normalize(
      title || ' ' || descr || ' ' || who || ' ' || coalesce(zones, '') || ' ' ||
      case cat when 'comida' then 'Comida' when 'agro' then 'Agro y mariscos' when 'hogar' then 'Hogar'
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

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.admins a where a.user_id = (select auth.uid())) $$;

-- Aquí vive la regla principal: lo que envía un vendedor siempre queda pendiente.
create function public.guard_listing() returns trigger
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
create trigger guard_listing before insert or update on public.listings
for each row execute function public.guard_listing();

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

-- Fotos: cada vendedor sube a su carpeta. Una foto en uso no se puede cambiar ni borrar,
-- para que nadie la reemplace después de la aprobación.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 1048576, array['image/webp', 'image/jpeg']);

-- La miniatura (…-m.webp) queda tan protegida como su foto.
create function public.photo_in_use(p text) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.listings l where l.photo = regexp_replace(p, '-m(\.[a-z]+)$', '\1')) $$;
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
