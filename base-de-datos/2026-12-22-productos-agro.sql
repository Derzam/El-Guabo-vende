-- "Agro y mariscos" pasa a "Productos agro" también en el buscador. Requiere Postgres 17.
-- Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
alter table public.listings alter column buscar set expression as (
lower(regexp_replace(normalize(
title || ' ' || descr || ' ' || who || ' ' || coalesce(zones, '') || ' ' ||
case cat when 'agro' then 'Productos agro' when 'hogar' then 'Hogar'
when 'ropa' then 'Ropa y calzado' when 'tecno' then 'Celulares y tecnología' when 'moto' then 'Vehículos y repuestos'
when 'arreglo' then 'Arreglos y oficios' when 'belleza' then 'Belleza y salud' when 'flete' then 'Transporte y fletes'
else 'Otros' end, NFD), '[\u0300-\u036f]', '', 'g'))
);
