# ⌜CENA⌟

Seu diário de filmes, sessão por sessão. `index.html` na raiz,
Supabase para conta e dados, TMDB para o catálogo de filmes (capas,
sinopse, elenco e onde assistir no Brasil) e um servidor mínimo sem
dependências (`server.js`) que serve o site e lê o consenso da
crítica do Rotten Tomatoes ao tocar no tomate.

## O que tem

- Conta por e-mail e senha, dados privados por usuário (RLS)
- Busca de filmes reais em pt-BR, com filtros de gênero, ano e nota
- Página do filme com abas Sinopse, Elenco e Onde ver
- Registrar sessão: data, meias-estrelas, coração, review, tags,
  reassistido, com quem e onde (Cinema, Streaming, TV)
- **Trocar capa**: outras opções reais de cartaz do filme, prévia
  antes de aplicar, volta à padrão e envio de capa própria; a
  escolhida vale em todas as telas
- Diário por mês, estante (Assistidos e Quero ver), listas com
  reordenação, quatro favoritos e estatísticas do ano
- Continuar vendo opcional, só com marcação manual de onde parou
- Exportar e importar CSV (aceita também o CSV do Letterboxd)

## Configuração (uma vez só)

### 1. Supabase

1. Crie um projeto em [supabase.com](https://supabase.com)
   (pode ser um projeto novo, só do CENA).
2. Abra **SQL Editor**, cole o conteúdo de `supabase-setup.sql`
   inteiro e rode. Ele cria as tabelas `cena_*`, o RLS privado,
   o bucket de capas e pode ser rodado de novo sem duplicar.
3. Em **Authentication → URL Configuration**, coloque a URL do
   site publicado (passo 4) como *Site URL* e nas *Redirect URLs*.
4. Em **Project Settings → API**, copie a **Project URL** e a
   chave **anon public**.

### 2. TMDB

1. Crie a conta gratuita em [themoviedb.org](https://www.themoviedb.org).
2. Em **Configurações → API**, crie uma chave de desenvolvedor
   e copie a **API Key (v3 auth)**.

### 3. Preencher a configuração

No topo do `index.html`, no bloco `CONFIG`, preencha:

```js
const CONFIG = {
  SUPABASE_URL: "https://SEU-PROJETO.supabase.co",
  SUPABASE_ANON_KEY: "sua-chave-anon-public",
  TMDB_API_KEY: "sua-chave-do-tmdb"
};
```

As duas chaves ficam visíveis no navegador, como em qualquer site
estático: a anon key é pública por desenho (quem protege os dados
é o RLS) e a do TMDB é gratuita e só lê o catálogo. Nunca coloque
a `service_role` do Supabase aqui.

Enquanto o `CONFIG` estiver vazio, o site mostra o aviso de
configuração pendente e um modo de exemplo identificado, que não
salva nada.

### 4. Publicar no Render

1. Suba esta pasta para o repositório no GitHub.
2. No [Render](https://render.com): **New → Web Service** (Node),
   conecte o repositório, *Build Command* vazio,
   *Start Command* `npm start`, health check `/healthz`.
3. Depois do deploy, volte ao Supabase (passo 1.3) e confirme a
   URL final do Render nas configurações de autenticação.

## Rodar local

```sh
npm start
```

e abra `http://localhost:8000`. Sem o `CONFIG` preenchido, você
vê o aviso de configuração e pode navegar pelo modo de exemplo.

## Depois

Uso pessoal por enquanto. A estrutura já deixa espaço para abrir:
contas já existem, listas têm `is_public`, perfil tem `username`;
seguir pessoas, feed, comentários e listas públicas entram com
políticas de leitura novas no RLS, sem mudar as tabelas.

Desenvolvido por [Iego](https://iego.onrender.com).
