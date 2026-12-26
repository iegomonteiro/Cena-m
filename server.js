// CENA — servidor mínimo sem dependências.
// Serve o site estático e a rota /api/rt-consenso: lê o Critics
// Consensus oficial do Rotten Tomatoes no servidor (o navegador não
// consegue, o RT não manda CORS) e devolve só o texto validado.
// Descoberta da página: identificador do Wikidata (P1258) primeiro,
// slug por título original + ano como reserva. Toda página candidata
// é validada por título e ano de lançamento antes de valer — o P1258
// às vezes aponta pra outra obra, e remake tem o mesmo título.
const http = require('http');
const fs = require('fs');
const path = require('path');

const DIR = __dirname;
const PORT = process.env.PORT || 3000;
const UA = 'Mozilla/5.0 (compatible; CENA/1.0; diario pessoal de filmes)';

// Ícones viajam no repositório como .b64 (snapshot só aceita texto).
for (const nome of ['icon-192.png', 'icon-512.png', 'apple-touch-icon.png']) {
  try {
    const b64 = fs.readFileSync(path.join(DIR, nome + '.b64'), 'utf8');
    fs.writeFileSync(path.join(DIR, nome), Buffer.from(b64.trim(), 'base64'));
  } catch { /* segue com o PNG local, se houver */ }
}

const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.css': 'text/css',
  '.json': 'application/json', '.webmanifest': 'application/manifest+json',
  '.png': 'image/png', '.svg': 'image/svg+xml', '.jpg': 'image/jpeg', '.ico': 'image/x-icon'
};
// Só o site é público: SQL, README e o próprio servidor não são servidos.
const PUBLICOS = new Set(['/index.html', '/manifest.webmanifest',
  '/icon-192.png', '/icon-512.png', '/apple-touch-icon.png']);

const cache = new Map();
function cacheGet(chave, ttlMs) {
  const hit = cache.get(chave);
  return hit && Date.now() - hit.t < ttlMs ? hit.v : undefined;
}
function cacheSet(chave, v) {
  cache.set(chave, { t: Date.now(), v });
  if (cache.size > 500) cache.delete(cache.keys().next().value);
}

async function buscarTexto(url, timeoutMs) {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs || 10000);
  try {
    const r = await fetch(url, {
      signal: ctrl.signal, redirect: 'follow',
      headers: { 'User-Agent': UA, 'Accept': 'text/html,application/json' }
    });
    return { status: r.status, url: r.url, texto: r.ok ? await r.text() : '' };
  } finally { clearTimeout(timer); }
}

const decodificar = s => String(s || '')
  .replace(/&#(\d+);/g, (m, n) => String.fromCodePoint(Number(n)))
  .replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'")
  .replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&nbsp;/g, ' ')
  .replace(/&amp;/g, '&');
const semTags = s => decodificar(String(s || '').replace(/<[^>]+>/g, ''))
  .replace(/\s+/g, ' ').trim();
// Título comparável: sem acento, sem pontuação, sem artigo inicial.
function normalizarTitulo(t) {
  return String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLowerCase().replace(/&/g, ' and ')
    .replace(/[^a-z0-9 ]+/g, ' ').replace(/\s+/g, ' ').trim()
    .replace(/^(the|a|an) /, '');
}
function slugTitulo(t) {
  return String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLowerCase().replace(/&/g, ' and ').replace(/['’]/g, '')
    .replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');
}

// Lê uma página do RT e extrai consenso + identidade da obra.
function lerPaginaRT(html) {
  const og = (html.match(/property="og:title" content="([^"]*)"/) || [])[1] || '';
  const tituloOg = decodificar(og).replace(/\s*\|\s*Rotten Tomatoes\s*$/, '').trim();
  const anoOg = (tituloOg.match(/\((\d{4})\)\s*$/) || [])[1];
  const titulo = tituloOg.replace(/\s*\(\d{4}\)\s*$/, '')
    .replace(/:\s*Season\s+\d+\s*$/i, '').trim();
  const rel = (html.match(/"releaseDate"\s*:\s*"[^"]*?(\d{4})"/) || [])[1];
  const bloco = html.match(/id="critics-consensus"[\s\S]*?<p>([\s\S]*?)<\/p>/);
  const consenso = bloco ? semTags(bloco[1]) : null;
  const sentimento = (html.match(/score-icon-critics[^>]*sentiment="([^"]*)"/i) || [])[1] || null;
  return { titulo, ano: Number(anoOg || rel) || null, consenso, sentimento };
}

// A página é mesmo desta obra? Título tem que bater; ano, quando a
// página informa, tem que bater (±1, estreia em festival x lançamento).
function paginaConfere(pagina, titulo, ano, tipo) {
  if (!pagina.titulo) return false;
  if (normalizarTitulo(pagina.titulo) !== normalizarTitulo(titulo)) return false;
  if (ano && pagina.ano) {
    // Série: a data da página é o fim da série, não a estreia — só
    // rejeita se a página terminou antes de a série começar.
    if (tipo === 'tv') { if (pagina.ano < ano - 1) return false; }
    else if (Math.abs(pagina.ano - ano) > 1) return false;
  }
  return true;
}

async function candidatosWikidata(qid) {
  if (!/^Q\d+$/.test(qid || '')) return [];
  const chave = 'wd:' + qid;
  const hit = cacheGet(chave, 30 * 24 * 3600e3);
  if (hit) return hit;
  try {
    const url = 'https://www.wikidata.org/w/api.php?action=wbgetclaims&entity=' +
      qid + '&property=P1258&format=json';
    const r = await buscarTexto(url);
    const d = JSON.parse(r.texto || '{}');
    const valores = ((d.claims || {}).P1258 || [])
      .map(c => c && c.mainsnak && c.mainsnak.datavalue && c.mainsnak.datavalue.value)
      .filter(v => typeof v === 'string' && /^(m|tv)\/[a-z0-9][a-z0-9_-]*$/i.test(v.trim()))
      .map(v => v.trim().toLowerCase());
    cacheSet(chave, valores);
    return valores;
  } catch { return []; }
}

async function consensoRT({ tipo, titulo, ano, wikidata }) {
  const chave = 'rt:' + tipo + ':' + normalizarTitulo(titulo) + ':' + (ano || '');
  const hit = cacheGet(chave, 7 * 24 * 3600e3);
  if (hit !== undefined) return hit;

  const prefixo = tipo === 'tv' ? 'tv' : 'm';
  const slug = slugTitulo(titulo);
  const tentativas = [];
  const add = (caminho, fonte) => {
    if (caminho && !tentativas.some(t => t.caminho === caminho))
      tentativas.push({ caminho, fonte });
  };
  // 1) Identificador confiável do Wikidata, do mesmo tipo da obra.
  for (const v of await candidatosWikidata(wikidata))
    if (v.startsWith(prefixo + '/')) add(v, 'wikidata');
  // 2) Reserva: slug do título original, com ano primeiro (remake).
  if (slug && ano) add(prefixo + '/' + slug + '_' + ano, 'slug-ano');
  if (slug) add(prefixo + '/' + slug, 'slug');

  let resultado = null;
  for (const t of tentativas) {
    // Série: o consenso mora na página da temporada; a principal não tem.
    const caminhos = tipo === 'tv' ? [t.caminho + '/s01', t.caminho] : [t.caminho];
    for (const caminho of caminhos) {
      let pagina;
      try {
        const r = await buscarTexto('https://www.rottentomatoes.com/' + caminho);
        if (r.status !== 200 || !r.texto) continue;
        pagina = lerPaginaRT(r.texto);
        pagina.url = r.url;
      } catch { continue; }
      if (!paginaConfere(pagina, titulo, ano, tipo)) continue;
      // Página certa. Com consenso, acabou. Sem consenso, guarda como
      // estado honesto mas segue tentando os outros candidatos da
      // MESMA obra (ex.: slug com hífen sem temporada x com underline).
      const achado = {
        encontrado: Boolean(pagina.consenso),
        consenso: pagina.consenso || null,
        sentimento: pagina.sentimento,
        tituloRT: pagina.titulo,
        anoRT: pagina.ano,
        temporada: /\/s\d+$/.test(caminho) ? 1 : null,
        url: 'https://www.rottentomatoes.com/' + t.caminho,
        fonte: t.fonte
      };
      if (achado.encontrado) { resultado = achado; break; }
      if (!resultado) resultado = achado;
    }
    if (resultado && resultado.encontrado) break;
  }
  if (!resultado) resultado = { encontrado: false, consenso: null, url: null };
  // Achou: cache de 7 dias. Não achou: 1 dia, pode entrar depois.
  cache.set(chave, { t: Date.now() - (resultado.encontrado ? 0 : 6 * 24 * 3600e3), v: resultado });
  if (cache.size > 500) cache.delete(cache.keys().next().value);
  return resultado;
}

function json(res, code, obj) {
  res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'Access-Control-Allow-Origin': '*' });
  res.end(JSON.stringify(obj));
}

const server = http.createServer(async (req, res) => {
  try {
    const u = new URL(req.url, 'http://localhost');
    if (u.pathname === '/healthz') return json(res, 200, { ok: true, app: 'cena' });
    if (u.pathname === '/api/rt-consenso') {
      const tipo = u.searchParams.get('tipo') === 'tv' ? 'tv' : 'movie';
      const titulo = (u.searchParams.get('titulo') || '').trim().slice(0, 200);
      const ano = Number(u.searchParams.get('ano')) || null;
      const wikidata = (u.searchParams.get('wikidata') || '').trim();
      if (!titulo) return json(res, 400, { error: 'titulo obrigatorio' });
      return json(res, 200, await consensoRT({ tipo, titulo, ano, wikidata }));
    }
    const file = u.pathname === '/' ? '/index.html' : u.pathname;
    if (!PUBLICOS.has(file) || !fs.existsSync(path.join(DIR, file))) {
      const idx = fs.readFileSync(path.join(DIR, 'index.html'));
      res.writeHead(200, { 'Content-Type': MIME['.html'], 'Cache-Control': 'no-cache' });
      return res.end(idx);
    }
    const ext = path.extname(file);
    res.writeHead(200, {
      'Content-Type': MIME[ext] || 'application/octet-stream',
      'Cache-Control': ext === '.html' ? 'no-cache' : 'public, max-age=86400'
    });
    fs.createReadStream(path.join(DIR, file)).pipe(res);
  } catch (e) {
    json(res, 502, { error: 'consenso indisponivel', detail: String(e && e.message || e) });
  }
});

if (require.main === module)
  server.listen(PORT, () => console.log('cena ouvindo em ' + PORT));
module.exports = { lerPaginaRT, paginaConfere, normalizarTitulo, slugTitulo };
