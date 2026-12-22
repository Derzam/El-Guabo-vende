# Guabo Vende

Clasificados de productos y servicios para El Guabo, Ecuador. Los vendedores publican con su cuenta, un administrador aprueba cada anuncio y los compradores escriben por WhatsApp.

## Archivos
- `index.html`: el sitio completo.
- `privacidad.html` y `terminos.html`: textos legales, en `/privacidad` y `/terminos`, con estilos en `legal.css`. Si cambia lo que el sitio guarda o un servicio externo (por ejemplo, el de correo), actualiza la política. Si cambian los términos, cambia su fecha y `TERMINOS` en `index.html`: esa fecha se guarda en cada cuenta nueva.
- `config.js`: dirección y clave pública de Supabase. Nunca pongas aquí una clave "secret" o "service_role".
- `supabase-2.120.0.js`: biblioteca oficial de Supabase, versión 2.120.0.
- `base-de-datos/esquema.sql`: tablas, permisos y reglas de aprobación. Ya está aplicado en el proyecto `guabo-vende`.
- `base-de-datos/2026-12-22-fotos-livianas.sql`: actualiza copias creadas antes de esa fecha. Ya está aplicado en `guabo-vende`.
- `base-de-datos/2026-12-22-sin-comida.sql`: quita la categoría de comida. También aplicado.
- `base-de-datos/2026-12-22-negocios.sql`: agrega las páginas de negocios. También aplicado.
- `base-de-datos/2026-12-22-productos-agro.sql`: quita los mariscos del buscador. También aplicado.
- `base-de-datos/2026-12-22-varias-fotos.sql`: hasta cinco fotos por anuncio. También aplicado.
- `base-de-datos/2026-12-22-verificado-y-estadisticas.sql`: distintivo y conteo de visitas. También aplicado.
- `api/pagina.js`: función de Vercel que agrega nombre, precio y foto a los enlaces compartidos.
- `base-de-datos/hacer-admin.sql`: da acceso al panel de revisión.

## Negocios
- Cada cuenta puede tener un negocio, con su página en `/negocio/nombre`. Muestra todos los anuncios de esa cuenta.
- El administrador aprueba el negocio y cada cambio de sus datos. Mientras tanto sigue visible la versión anterior (`shops`); lo enviado espera en `shop_requests`.
- La dirección no cambia aunque cambie el nombre.
- Un negocio aprobado cambia precios y marca productos como agotados sin revisión. Lo demás sí se revisa.
- `/negocios` los muestra todos.

## Verificado y estadísticas
- El administrador pone o quita "Verificado" desde la página del negocio. Se conserva cuando el negocio cambia sus datos y se pierde si se retira.
- `listing_stats` guarda totales por anuncio y día. Cada navegador suma una visita y un toque de WhatsApp por anuncio y día; no cuentan el dueño ni el administrador. Es una medida aproximada: no sirve para cobrar por visita.

## Destacados
- Al abrir un anuncio publicado, el administrador puede destacarlo por 7, 14 o 30 días. El tiempo se suma al que queda y vence solo (`listings.top_until`).
- Los destacados salen primero en la portada, las categorías y la búsqueda. Si alguien ordena por precio, manda el precio.
- Si el vendedor edita el anuncio y vuelve a revisión, el tiempo sigue corriendo.
- El sitio no cobra: el pago, si lo hay, se acuerda aparte.

## Portada
- `el-guabo-*.webp` es la foto de la bienvenida en varios anchos; la de 480 es el fondo difuminado en celular. Para cambiarla, crea todos los anchos, conserva la proporción 3:2 y las letras completas. Las cintas de categorías cuelgan debajo.
- Las franjas (Destacados, Negocios de aquí, Busca cerca de ti, Vende en tres pasos) solo se ven sin filtros. Una franja sin contenido no aparece.
- Con menos de 10 anuncios, el espacio libre invita a publicar. Nunca se muestran anuncios de ejemplo.

## Paso a Netlify
El sitio sigue en Vercel. `netlify.toml` y `netlify/functions/pagina.mjs` ya hacen lo mismo que `vercel.json`: si cambias uno, cambia el otro. En Netlify el plan gratis descuenta 15 créditos por cada publicación de `main`, así que conviene juntar los cambios.

El día del cambio:
1. En Netlify, importa este repositorio, rama `main`, sin comando de compilación. Prueba la dirección `.netlify.app`.
2. Conecta el dominio, si ya lo hay.
3. En Supabase, Authentication > URL Configuration, cambia "Site URL" y agrega la dirección nueva en "Redirect URLs".
4. Cambia la dirección de `og:image` en `index.html`, y Vercel por Netlify en `privacidad.html` (dos menciones y la fecha).
5. Deja en Vercel solo una redirección a la dirección nueva, para que sigan sirviendo los enlaces ya compartidos.

Las cuentas, los anuncios y las fotos no se mueven. En una dirección nueva, cada persona debe volver a entrar y pierde sus anuncios guardados, porque eso vive en su navegador.

## Enlaces compartidos
`/negocio/...` y `/anuncio/...` pasan por `api/pagina.js`, según `rewrites` en `vercel.json`. Si Supabase no responde, la función entrega la página normal. Otro hosting necesita un equivalente. WhatsApp guarda la vista previa por un tiempo, así que un cambio de foto puede tardar en verse.

## Fotos y carga de anuncios
- Cada foto se reduce en el teléfono de quien publica y se guarda en WebP, junto con una miniatura (`-m`) para la lista y una copia JPEG (`-s.jpg`) para la vista previa en redes, porque WhatsApp no garantiza WebP.
- Cada anuncio admite hasta cinco fotos: `photo` es la portada y `photos`, las demás.
- Safari no crea WebP por su cuenta. En ese caso se descarga `webp/`, un codificador de unos 320 KB. Si también falla, la foto se guarda en JPEG.
- La lista trae 24 anuncios a la vez. El buscador, los filtros y el orden se resuelven en la base y cubren todos los anuncios.
- Si agregas o renombras una categoría, cambia `cats` en `index.html` y la columna `buscar` y la lista de `cat` en la base.

## Desplegar
Es una página estática. En el hosting, conecta este repositorio y usa:
- Rama: `main`
- Framework: ninguno (en Vercel, "Other")
- Comando de compilación: vacío
- Carpeta de salida: la raíz del repositorio

Cada cambio en `main` actualiza el sitio. Después del primer despliegue, escribe la dirección del sitio en Supabase, en Authentication > URL Configuration.

## Probar en tu computadora
`python3 -m http.server 8000` y abre http://localhost:8000

## Correo
Sin un servicio SMTP propio, Supabase solo envía correos a los miembros de tu equipo. Para una prueba, desactiva "Confirm email" en Authentication. Antes de abrir al público, configura SMTP y vuelve a activarlo: sin eso no funciona "Olvidé mi contraseña".

## Reglas
- No se acepta comida, bebidas ni mariscos. Lo decide quien revisa: el sitio no lo bloquea solo.
- Todo anuncio nuevo o editado queda pendiente hasta que se aprueba.
- Marcar como vendido no requiere aprobación.
- Cada vendedor puede tener hasta 10 anuncios en revisión; un negocio aprobado, hasta 40.
- Los reportes aparecen en "Revisión". Para reportar hace falta una cuenta.

## Límites conocidos
- El número de WhatsApp no se verifica con un código.
- Un proyecto gratis de Supabase se pausa tras una semana sin actividad.

## Cerrar una cuenta
La política de privacidad promete responder en 10 días. En Supabase, borra primero la carpeta de esa cuenta en Storage > fotos (lleva su identificador) y después la cuenta en Authentication > Users: sus anuncios, negocio y reportes se borran solos, pero las fotos no.
