// Sirve index.html en /negocio/... y /anuncio/... con el nombre, el precio y la foto que
// WhatsApp y otras redes leen para la vista previa. La página funciona igual si esto falla.
const fs = require('fs'), path = require('path');
const leer = n => fs.readFileSync(path.join(process.cwd(), n), 'utf8');
const html = leer('index.html'), w = {};
new Function('window', leer('config.js'))(w);
const { url, key } = w.CONFIG;

const esc = s => String(s).replace(/[&<>"']/g, c => '&#' + c.charCodeAt(0) + ';');
const corto = s => { s = s.replace(/\s+/g, ' ').trim(); return s.length > 180 ? s.slice(0, 177).trimEnd() + '…' : s; };
const pedir = (u, o) => fetch(u, { ...o, signal: AbortSignal.timeout(3000) });
async function fila(tabla, q) {
  const r = await pedir(`${url}/rest/v1/${tabla}?${new URLSearchParams(q)}&limit=1`, { headers: { apikey: key } });
  if (!r.ok) throw Error('Supabase ' + r.status);
  return (await r.json())[0];
}
// Copia JPEG para redes (…-s.jpg): WhatsApp no garantiza WebP. Las fotos antiguas no la tienen.
async function imagen(p) {
  if (!p) return null;
  const base = `${url}/storage/v1/object/public/fotos/`, s = base + p.replace(/\.\w+$/, '-s.jpg');
  return (await pedir(s, { method: 'HEAD' }).catch(() => ({}))).ok ? s : base + p;
}
const precio = a => a.price == null ? 'A convenir' : (a.price_from ? 'Desde $' : '$') + Number(a.price).toFixed(a.price % 1 ? 2 : 0);

module.exports = async (req, res) => {
  const { negocio, anuncio } = req.query, sitio = 'https://' + req.headers.host;
  let salida = html, estado = 200;
  try {
    let d;
    if (negocio) {
      const n = await fila('shops', { select: 'name,descr,logo', slug: 'eq.' + negocio });
      if (n) d = { t: n.name, x: n.descr, i: await imagen(n.logo), u: '/negocio/' + encodeURIComponent(negocio) };
    } else if (/^[0-9a-f-]{36}$/.test(anuncio || '')) {
      const a = await fila('listings', { select: 'title,price,price_from,place,descr,photo', id: 'eq.' + anuncio, status: 'eq.approved', sold: 'eq.false' });
      if (a) d = { t: `${a.title} · ${precio(a)}`, x: `${a.place}. ${a.descr}`, i: await imagen(a.photo), u: '/anuncio/' + anuncio };
    }
    if (!d) estado = 404;
    else {
      const t = esc(d.t), x = esc(corto(d.x)), i = esc(d.i || sitio + '/portada.jpg');
      const og = `<title>${t} · Guabo Vende</title>\n<meta name="description" content="${x}">\n<meta property="og:site_name" content="Guabo Vende">\n<meta property="og:type" content="website">\n<meta property="og:title" content="${t}">\n<meta property="og:description" content="${x}">\n<meta property="og:url" content="${esc(sitio + d.u)}">\n<meta property="og:image" content="${i}">\n<meta name="twitter:card" content="summary_large_image">`;
      salida = html.replace(/<!--og-->[^]*?<!--\/og-->/, () => og);
    }
  } catch (e) { console.error(e); }
  res.statusCode = estado;
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'public, max-age=0, s-maxage=60');
  res.end(salida);
};
