import { createRequire } from 'module';
import assert from 'node:assert';
const { lerPaginaRT, paginaConfere, slugTitulo } = createRequire(import.meta.url)('../server.js');

const pagina = (og, consenso, rel) => `<meta property="og:title" content="${og}">` +
  (rel ? `<script>{"releaseDate":"${rel}"}</script>` : '') +
  (consenso ? `<div id="critics-consensus" class="consensus"><p>${consenso}</p></div>` : '');

// Filme elogiado: consenso extraído, título/ano conferem
let p = lerPaginaRT(pagina('Parasite (2019) | Rotten Tomatoes',
  'An urgent look, <em>Parasite</em> finds Bong Joon Ho in command.', 'Nov 8, 2019'));
assert.equal(p.consenso, 'An urgent look, Parasite finds Bong Joon Ho in command.');
assert.ok(paginaConfere(p, 'Parasite', 2019, 'movie'));

// P1258 errado (Battlefield Earth apontando pra Training Day): rejeita
p = lerPaginaRT(pagina('Training Day (2001) | Rotten Tomatoes', 'Consenso de outro filme.'));
assert.equal(paginaConfere(p, 'Battlefield Earth', 2000, 'movie'), false);

// Remake mesmo título: ano errado rejeita, ano certo aceita
p = lerPaginaRT(pagina('King Kong | Rotten Tomatoes', 'Consenso de 2005.', 'Dec 14, 2005'));
assert.equal(paginaConfere(p, 'King Kong', 1933, 'movie'), false);
assert.equal(paginaConfere(p, 'King Kong', 2005, 'movie'), true);

// Série: página da temporada, data é o fim da série
p = lerPaginaRT(pagina('Breaking Bad: Season 1 | Rotten Tomatoes',
  'Darkly gripping.', 'Sep 29, 2013'));
assert.equal(p.titulo, 'Breaking Bad');
assert.ok(paginaConfere(p, 'Breaking Bad', 2008, 'tv'));

// Sem consenso: página certa, consenso nulo (estado honesto)
p = lerPaginaRT(pagina('Dark | Rotten Tomatoes', null, 'Jun 27, 2020'));
assert.equal(p.consenso, null);
assert.ok(paginaConfere(p, 'Dark', 2017, 'tv'));

assert.equal(slugTitulo("Amélie: O Fabuloso Destino"), 'amelie_o_fabuloso_destino');
console.log('rt-consenso: todos os testes passaram');
