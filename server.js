// CENA — servidor mínimo sem dependências.
// Serve o site estático e a rota /api/rt-consenso: lê o Critics
// Consensus oficial do Rotten Tomatoes no servidor (o navegador não
// consegue, o RT não manda CORS) e devolve só o texto validado.
// Descoberta da página: identificador do Wikidata (P1258) primeiro,
// slug por título original + ano como reserva. Toda página candidata
// é validada por título e ano de lançamento antes de valer — o P1258
// às vezes aponta pra outra obra, e remake tem o mesmo título.
const http = require('http');
const zlib = require('zlib');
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
  const timer = setTimeout(() => ctrl.abort(), timeoutMs || 6000);
  try {
    const r = await fetch(url, {
      signal: ctrl.signal, redirect: 'follow',
      headers: { 'User-Agent': UA, 'Accept': 'text/html,application/json', 'Accept-Encoding': 'gzip, deflate, br' }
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
  // Ano de estreia de verdade: cag[release]. O "releaseDate" solto
  // costuma ser relançamento (The Terminator: 2015) e fazia a
  // validação rejeitar a obra certa — clássico não puxava consenso.
  const cag = (html.match(/"cag\[release\]"\s*:\s*"[^"]*?(\d{4})"/) || [])[1];
  const rel = (html.match(/"releaseDate"\s*:\s*"[^"]*?(\d{4})"/) || [])[1];
  const bloco = html.match(/id="critics-consensus"[\s\S]*?<p>([\s\S]*?)<\/p>/);
  const consenso = bloco ? semTags(bloco[1]) : null;
  const sentimento = (html.match(/score-icon-critics[^>]*sentiment="([^"]*)"/i) || [])[1] || null;
  return { titulo, ano: Number(cag || anoOg || rel) || null, consenso, sentimento };
}

// A página é mesmo desta obra? Título tem que bater; ano, quando a
// página informa, tem que bater (±1, estreia em festival x lançamento).
function paginaConfere(pagina, titulo, ano, tipo) {
  if (!pagina.titulo) return false;
  const titulos = (Array.isArray(titulo) ? titulo : [titulo]).filter(Boolean);
  const daPagina = normalizarTitulo(pagina.titulo);
  // Título igual a algum dos nomes conhecidos (original, português,
  // inglês do TMDB) ou um é o outro com subtítulo a mais/menos
  // (Star Wars x Star Wars: Episode IV - A New Hope). Prefixo só
  // vale com ano batendo, para não aceitar obra vizinha da franquia.
  let tituloBate = false, prefixo = false;
  for (const t of titulos) {
    const n = normalizarTitulo(t);
    if (!n) continue;
    if (n === daPagina) tituloBate = true;
    else if (n.length >= 4 && (daPagina.startsWith(n + ' ') || n.startsWith(daPagina + ' ')))
      prefixo = true;
  }
  if (!tituloBate && !prefixo) return false;
  if (ano && pagina.ano) {
    // Série: a data da página é o fim da série, não a estreia — só
    // rejeita se a página terminou antes de a série começar.
    if (tipo === 'tv') { if (pagina.ano < ano - 1) return false; }
    else if (Math.abs(pagina.ano - ano) > 2) return false; // estreia no pais de origem x lancamento nos EUA (Oldboy 2003/2005)
  } else if (prefixo && !tituloBate && tipo !== 'tv') return false;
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


// Cache compartilhado no Supabase (tabela cena_rt_consenso, leitura
// pública): consenso já buscado por qualquer conta responde daqui,
// sem baixar página do RT de novo. Chave publicável, a mesma do
// site — não é segredo.
const SUPABASE_URL = 'https://ywjvyohrgzlzoapjtbzt.supabase.co';
const SUPABASE_PUBLISHABLE = 'sb_publishable_pXGlfxPXjsrYqTefQgpIGQ_Ejv0A2Cx';
async function consensoCompartilhado(tmdb, tipo) {
  if (!/^\d+$/.test(String(tmdb || ''))) return null;
  try {
    const url = SUPABASE_URL + '/rest/v1/cena_rt_consenso?select=*&tmdb_id=eq.' +
      tmdb + '&media_type=eq.' + tipo;
    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), 2500);
    let linhas;
    try {
      const r = await fetch(url, { signal: ctrl.signal, headers: {
        apikey: SUPABASE_PUBLISHABLE,
        Authorization: 'Bearer ' + SUPABASE_PUBLISHABLE } });
      if (!r.ok) return null;
      linhas = await r.json();
    } finally { clearTimeout(timer); }
    const d = Array.isArray(linhas) && linhas[0];
    if (!d) return null;
    const idade = Date.now() - new Date(d.updated_at).getTime();
    if (idade > (d.encontrado ? 30 * 24 * 3600e3 : 24 * 3600e3)) return null;
    return { encontrado: Boolean(d.encontrado), consenso: d.consenso || null,
      traduzido: d.traduzido || null, sentimento: d.sentimento || null,
      tituloRT: d.titulo_rt || null, anoRT: d.ano_rt || null,
      temporada: d.temporada || null, url: d.url || null, fonte: 'cache-compartilhado' };
  } catch { return null; }
}

const consensoEmVoo = new Map();
async function consensoRT(args) {
  const chave = 'rt2:' + args.tipo + ':' + (args.titulos||[args.titulo]).map(normalizarTitulo).join('|') + ':' + (args.ano || '');
  const hit = cacheGet(chave, 7 * 24 * 3600e3);
  if (hit !== undefined) return hit;
  if (consensoEmVoo.has(chave)) return consensoEmVoo.get(chave);
  const promessa = buscarConsensoRT(args, chave);
  consensoEmVoo.set(chave, promessa);
  try { return await promessa; } finally { consensoEmVoo.delete(chave); }
}

async function buscarConsensoRT({ tipo, titulo, titulos, ano, wikidata }, chave) {
  const prefixo = tipo === 'tv' ? 'tv' : 'm';
  titulos = (titulos && titulos.length ? titulos : [titulo]).filter(Boolean);
  // Candidatas em paralelo: slug sai já, sem esperar o Wikidata.
  // A prioridade continua wikidata > slug-ano > slug na escolha.
  // Slugs de todos os nomes conhecidos (original, português, inglês):
  // Cidade de Deus só existe no RT como city_of_god. Variante com
  // hífen colado: Spider-Man mora em spiderman_2. Ano ±1 no slug:
  // festival num ano, lançamento no outro.
  const promessaWiki = candidatosWikidata(wikidata);
  const caminhosSlug = [];
  const vistos = new Set();
  const addSlug = (caminho, fonte, prioridade) => {
    if (!caminho || vistos.has(caminho) || caminhosSlug.length >= 16) return;
    vistos.add(caminho);
    caminhosSlug.push({ caminho, fonte, prioridade });
  };
  for (const t of titulos) {
    const slugs = new Set([slugTitulo(t), slugTitulo(String(t).replace(/-/g, ''))]);
    for (const slug of slugs) {
      if (!slug) continue;
      if (ano) {
        addSlug(prefixo + '/' + slug + '_' + ano, 'slug-ano', 1);
        addSlug(prefixo + '/' + slug + '_' + (ano - 1), 'slug-ano', 3);
        addSlug(prefixo + '/' + slug + '_' + (ano + 1), 'slug-ano', 3);
      }
      addSlug(prefixo + '/' + slug, 'slug', 2);
    }
  }

  async function tentar(t) {
    // Série: o consenso mora na página da temporada; a principal não tem.
    const caminhos = tipo === 'tv' ? [t.caminho + '/s01', t.caminho] : [t.caminho];
    for (const caminho of caminhos) {
      try {
        const r = await buscarTexto('https://www.rottentomatoes.com/' + caminho);
        if (r.status !== 200 || !r.texto) continue;
        const pagina = lerPaginaRT(r.texto);
        if (!paginaConfere(pagina, titulos, ano, tipo)) continue;
        return {
          encontrado: Boolean(pagina.consenso),
          consenso: pagina.consenso || null,
          sentimento: pagina.sentimento,
          tituloRT: pagina.titulo,
          anoRT: pagina.ano,
          temporada: /\/s\d+$/.test(caminho) ? 1 : null,
          url: 'https://www.rottentomatoes.com/' + t.caminho,
          fonte: t.fonte, prioridade: t.prioridade
        };
      } catch { continue; }
    }
    return null;
  }

  // Corrida por ondas: a primeira candidata VALIDADA com consenso
  // vence e responde na hora — sem esperar Wikidata (que pode
  // demorar) nem as candidatas lentas. Onda 1 é o caminho provável
  // (slug-ano de cada nome, slug do nome principal, Wikidata);
  // só se ela não achar é que a onda 2 tenta o resto (±1 ano etc.).
  // Antes eram até 16 páginas do RT baixadas em paralelo e a
  // resposta ainda esperava o Wikidata: 0,5–2,8s medidos.
  const corrida = promessas => new Promise(resolve => {
    let restantes = promessas.length;
    const achados = [];
    if (!restantes) return resolve(null);
    for (const p of promessas) p.then(a => {
      if (a) achados.push(a);
      if (a && a.encontrado) return resolve(a);
      if (--restantes === 0)
        resolve(achados.sort((x, y) => x.prioridade - y.prioridade)[0] || null);
    }, () => { if (--restantes === 0) resolve(achados[0] || null); });
  });
  const slugPrincipal = prefixo + '/' + slugTitulo(titulos[0]);
  const onda1 = caminhosSlug.filter(t => t.prioridade === 1 || t.caminho === slugPrincipal);
  const onda2 = caminhosSlug.filter(t => !onda1.includes(t));
  const promessaWikiTentativas = promessaWiki.then(valores => {
    const novas = valores
      .filter(v => v.startsWith(prefixo + '/') && !caminhosSlug.some(t => t.caminho === v))
      .map(v => ({ caminho: v, fonte: 'wikidata', prioridade: 0 }));
    return corrida(novas.map(tentar));
  }).catch(() => null);
  let resultado = await corrida([promessaWikiTentativas, ...onda1.map(tentar)]);
  if (!resultado?.encontrado && onda2.length) {
    const r2 = await corrida(onda2.map(tentar));
    if (r2?.encontrado || !resultado) resultado = r2;
  }
  if (resultado) delete resultado.prioridade;
  if (!resultado) resultado = { encontrado: false, consenso: null, url: null };
  // Achou: cache de 7 dias. Não achou: 1 dia, pode entrar depois.
  cache.set(chave, { t: Date.now() - (resultado.encontrado ? 0 : 6 * 24 * 3600e3), v: resultado });
  if (cache.size > 500) cache.delete(cache.keys().next().value);
  return resultado;
}

function json(req, res, code, obj, cacheSegundos) {
  const corpo = Buffer.from(JSON.stringify(obj));
  const headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Cache-Control': cacheSegundos ? 'public, max-age=' + cacheSegundos : 'no-store',
    'Access-Control-Allow-Origin': '*'
  };
  if (corpo.length > 512 && /gzip/.test(req.headers['accept-encoding'] || '')) {
    headers['Content-Encoding'] = 'gzip';
    res.writeHead(code, headers);
    return res.end(zlib.gzipSync(corpo));
  }
  res.writeHead(code, headers);
  res.end(corpo);
}

const server = http.createServer(async (req, res) => {
  try {
    const u = new URL(req.url, 'http://localhost');
    if (u.pathname === '/healthz') return json(req, res, 200, { ok: true, app: 'cena' });
    if (u.pathname === '/api/rt-consenso') {
      const tipo = u.searchParams.get('tipo') === 'tv' ? 'tv' : 'movie';
      const titulo = (u.searchParams.get('titulo') || '').trim().slice(0, 200);
      const titulos = [titulo,
        (u.searchParams.get('tituloAlt') || '').trim().slice(0, 200),
        (u.searchParams.get('tituloEN') || '').trim().slice(0, 200)]
        .filter((t, i, a) => t && a.indexOf(t) === i);
      const ano = Number(u.searchParams.get('ano')) || null;
      const wikidata = (u.searchParams.get('wikidata') || '').trim();
      if (!titulo) return json(req, res, 400, { error: 'titulo obrigatorio' });
      // Cache compartilhado primeiro (leitura rápida, teto curto):
      // se tem, responde dele e o RT nem é baixado.
      const compartilhado = await consensoCompartilhado(u.searchParams.get('tmdb'), tipo);
      const dados = compartilhado || await consensoRT({ tipo, titulo, titulos, ano, wikidata });
      return json(req, res, 200, dados, dados.encontrado ? 7 * 24 * 3600 : 3600);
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
    json(req, res, 502, { error: 'consenso indisponivel', detail: String(e && e.message || e) });
  }
});

if (require.main === module)
  server.listen(PORT, () => console.log('cena ouvindo em ' + PORT));
module.exports = { lerPaginaRT, paginaConfere, normalizarTitulo, slugTitulo };
