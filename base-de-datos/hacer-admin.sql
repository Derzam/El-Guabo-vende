-- Primero crea tu cuenta en el sitio. Después cambia el correo y ejecuta esto en Supabase > SQL Editor.
insert into public.admins (user_id)
select id from auth.users where email = 'TU-CORREO@ejemplo.com'
returning user_id;
-- Si no devuelve ninguna fila, el correo no coincide con una cuenta.
