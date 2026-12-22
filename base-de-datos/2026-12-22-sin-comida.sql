-- Quita la categoría de comida. Solo para copias creadas antes del 22-dic-2026: esquema.sql ya lo incluye.
-- Falla sin cambiar nada si todavía hay anuncios en esa categoría.
alter table public.listings drop constraint listings_cat_check,
  add constraint listings_cat_check check (cat in ('agro','hogar','ropa','tecno','moto','arreglo','belleza','flete','otros'));
