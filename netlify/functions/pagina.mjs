// Versión para Netlify de api/pagina.js: solo adapta la petición y la respuesta.
import pagina from '../../api/pagina.js';

export default async req => {
  const u = new URL(req.url), [, tipo, resto = ''] = u.pathname.split('/');
  let valor = resto;
  try { valor = decodeURIComponent(resto); } catch {}
  let cuerpo = '';
  const headers = new Headers({
    // Las cabeceras de netlify.toml no se aplican a las funciones.
    'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'strict-origin-when-cross-origin',
  });
  const res = { statusCode: 200, setHeader: (k, v) => headers.set(k, v), end: s => { cuerpo = s; } };
  await pagina({ query: { [tipo]: valor }, headers: { host: u.host } }, res);
  return new Response(cuerpo, { status: res.statusCode, headers });
};

export const config = { path: ['/negocio/:id', '/anuncio/:id'] };
