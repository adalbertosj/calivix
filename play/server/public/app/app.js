// Calivix — o player dos seus vídeos para computador (Mac e Windows), iPhone, iPad e navegador.
// A página vem do próprio servidor (sempre a versão mais nova); os apps de Mac/Windows/iPhone/iPad
// são só a moldura dela. A sessão fica num cookie, que vale também para o vídeo, a legenda e a miniatura.
'use strict';
const $ = (s, el = document) => el.querySelector(s);
const h = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// ---------- moldura (app) em que a página está ----------
const SHELL = window.CalivixPlayShell || null; // app de Mac/Windows
const parametros = new URLSearchParams(location.search);
try { if (parametros.get('shell')) localStorage.setItem('play.shell', parametros.get('shell')); } catch {}
const shellIos = (() => { try { return localStorage.getItem('play.shell') === 'ios'; } catch { return false; } })();
const ua = navigator.userAgent;
const ehIpad = /iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
const ehApple = /iPhone|iPad|iPod/.test(ua) || ehIpad || (/Safari/.test(ua) && !/Chrome|Chromium|Edg|Electron|Firefox/.test(ua));

function aparelhoPadrao() {
  if (SHELL?.aparelho) return SHELL.aparelho;
  if (/iPhone/.test(ua)) return 'iPhone';
  if (ehIpad) return 'iPad';
  if (/Android/.test(ua)) return 'Android';
  if (/Macintosh/.test(ua)) return 'Mac';
  if (/Windows/.test(ua)) return 'PC';
  return 'Navegador';
}

// ---------- preferências deste aparelho ----------
const pref = {
  get(k, padrao) { try { const v = localStorage.getItem('play.' + k); return v == null ? padrao : JSON.parse(v); } catch { return padrao; } },
  set(k, v) { try { localStorage.setItem('play.' + k, JSON.stringify(v)); } catch {} },
};
const QUAL_NOMES = { auto: 'Automática', original: 'Original', 1080: '1080p', 720: '720p', 480: '480p', 360: '360p' };
const LEGENDA_TAM = { p: '.8em', m: '1em', g: '1.35em' };
function aplicarTamanhoLegenda() { document.documentElement.style.setProperty('--legenda', LEGENDA_TAM[pref.get('tamLegenda', 'm')] || '1em'); }
aplicarTamanhoLegenda();

// ---------- servidor ----------
async function api(caminho, metodo = 'GET', corpo, extra = {}) {
  const r = await fetch(caminho, { method: metodo, credentials: 'same-origin', headers: corpo ? { 'content-type': 'application/json' } : {}, body: corpo ? JSON.stringify(corpo) : undefined, ...extra });
  const j = await r.json().catch(() => ({}));
  if (r.status === 401 && !caminho.startsWith('/api/entrar') && !caminho.startsWith('/api/configurar')) { telaEntrada(); throw new Error('Entre de novo'); }
  if (!r.ok) throw new Error(j.erro || `Falhou (${r.status})`);
  return j;
}

let cat = null;          // catálogo
let prog = {};           // progresso por vídeo (de todos os aparelhos)
let eu = '';             // nome deste aparelho
let aba = pref.get('aba', 'todos');
let busca = '';
let pastaAtual = null;   // { bib, pasta }

function aviso(msg, ms = 4000) {
  document.querySelectorAll('.aviso').forEach((e) => e.remove());
  const d = document.createElement('div');
  d.className = 'aviso'; d.textContent = msg;
  document.body.appendChild(d);
  setTimeout(() => d.remove(), ms);
}

const tempo = (s) => {
  s = Math.max(0, Math.floor(s || 0));
  const hh = Math.floor(s / 3600), mm = Math.floor((s % 3600) / 60), ss = s % 60;
  return hh ? `${hh}:${String(mm).padStart(2, '0')}:${String(ss).padStart(2, '0')}` : `${mm}:${String(ss).padStart(2, '0')}`;
};
const duracaoCurta = (s) => { s = Math.round(s || 0); const hh = Math.floor(s / 3600), mm = Math.round((s % 3600) / 60); return hh ? `${hh}h${String(mm).padStart(2, '0')}` : `${Math.max(1, mm)} min`; };
const quando = (iso) => {
  const d = (Date.now() - Date.parse(iso)) / 1000;
  if (d < 90) return 'agora há pouco';
  if (d < 3600) return `há ${Math.round(d / 60)} min`;
  if (d < 86400) return `há ${Math.round(d / 3600)} h`;
  const dias = Math.round(d / 86400);
  return dias === 1 ? 'ontem' : `há ${dias} dias`;
};

// ---------- entrada ----------
async function iniciar() {
  let s;
  try { s = await api('/api/situacao'); } catch (e) { $('#app').innerHTML = `<div class="entrada"><h1>Calivix</h1><p class="erro">O servidor não respondeu (${h(e.message)}).</p><button class="b" onclick="location.reload()">Tentar de novo</button></div>`; return; }
  if (!s.configurado) return telaEntrada(true);
  try { eu = (await api('/api/sessao')).aparelho; } catch { return; }
  await carregarCatalogo();
  confereAtualizacao();
}

function telaEntrada(criar = false) {
  pararPlayer();
  $('#app').innerHTML = `<div class="entrada">
    <div class="marca"><img src="/icone.png" alt=""><div><h1>Calivix</h1><div class="fraco">Seus vídeos, em qualquer tela</div></div></div>
    <p class="fraco">${criar ? 'Crie a senha que os seus aparelhos vão usar para entrar.' : 'Entre com a senha do Calivix.'}</p>
    <label for="senha">Senha</label><input id="senha" type="password" autocomplete="current-password" enterkeyhint="go">
    ${criar ? '<label for="senha2">Repita a senha</label><input id="senha2" type="password" autocomplete="new-password">' : ''}
    <label for="aparelho">Nome deste aparelho</label><input id="aparelho" value="${h(aparelhoPadrao())}" autocomplete="off">
    <p class="erro" id="e"></p>
    <button class="b p" id="ok" style="width:100%">${criar ? 'Criar senha e entrar' : 'Entrar'}</button>
    ${SHELL?.trocarServidor || shellIos ? '<p style="text-align:center"><button class="b" id="trocar" style="background:none;border:0;color:var(--fraco)">Trocar o endereço do servidor</button></p>' : ''}
  </div>`;
  const ir = async () => {
    const senha = $('#senha').value;
    if (criar && senha !== $('#senha2').value) { $('#e').textContent = 'As senhas não são iguais'; return; }
    $('#ok').disabled = true;
    try {
      const r = await api(criar ? '/api/configurar' : '/api/entrar', 'POST', { senha, aparelho: $('#aparelho').value.trim() || aparelhoPadrao() });
      try { localStorage.setItem('play.token', r.token); } catch {}
      // a página das TVs (/tvs/) manda entrar aqui e volta depois
      const voltar = new URLSearchParams(location.search).get('voltar');
      if (voltar && /^\/tvs\/[\w/#-]*$/.test(voltar)) { location.href = voltar; return; }
      iniciar();
    } catch (e) { $('#e').textContent = e.message; $('#ok').disabled = false; }
  };
  $('#ok').onclick = ir;
  $('#senha').onkeydown = (e) => { if (e.key === 'Enter') ir(); };
  $('#trocar')?.addEventListener('click', trocarServidor);
  $('#senha').focus();
}

function trocarServidor() {
  if (SHELL?.trocarServidor) return SHELL.trocarServidor();
  if (shellIos) location.href = 'capacitor://localhost/?trocar=1';
}

// ---------- catálogo ----------
async function carregarCatalogo() {
  cat = await api('/api/catalogo');
  prog = cat.progresso || {};
  desenhar();
}

const videoPorId = (id) => cat?.videos.find((v) => v.id === id);
function emAndamento() {
  return Object.entries(prog).filter(([id, p]) => !p.concluido && p.posicao > 10 && videoPorId(id))
    .sort((a, b) => Date.parse(b[1].em) - Date.parse(a[1].em)).map(([id]) => videoPorId(id));
}

function desenhar() {
  if (!cat) return;
  const andamento = emAndamento();
  const abas = [];
  if (andamento.length) abas.push(['continuar', 'Continuar']);
  abas.push(['todos', 'Todos'], ['pastas', 'Pastas']);
  abas.push(['aovivo', 'Ao vivo']); // Na Mão (placa neste aparelho) e No Ar (placas do Umbrel)
  abas.push(['tvs', 'TVs']); // ajustes e controle das TVs (outra página: /tvs/)
  for (const c of cat.categorias) abas.push(['c:' + c.id, c.nome]);
  if (!abas.some(([k]) => k === aba)) aba = andamento.length ? 'continuar' : 'todos';
  $('#app').innerHTML = `<header>
      <div class="topo"><img src="/icone.png" alt=""><h1>Calivix</h1>
        <div class="busca"><input id="busca" type="search" placeholder="Buscar" value="${h(busca)}" enterkeyhint="search"></div>
        <button class="icone" id="ajustes" title="Ajustes" aria-label="Ajustes"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/></svg></button>
      </div>
      <div class="abas">${abas.map(([k, n]) => `<button class="aba ${k === aba ? 'on' : ''}" data-aba="${h(k)}">${h(n)}</button>`).join('')}</div>
    </header><main><div id="agora"></div><div id="lista"></div></main>`;
  document.querySelectorAll('[data-aba]').forEach((b) => b.onclick = () => { if (b.dataset.aba === 'tvs') { location.href = '/tvs/'; return; } aba = b.dataset.aba; pref.set('aba', aba); pastaAtual = null; desenhar(); });
  $('#busca').oninput = (e) => { busca = e.target.value; desenharLista(); };
  $('#ajustes').onclick = abrirAjustes;
  desenharAgora();
  desenharLista();
}

function filtrar(lista) {
  const q = busca.trim().toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
  if (!q) return lista;
  return lista.filter((v) => (v.titulo + ' ' + (v.pasta || '')).toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').includes(q));
}

function desenharLista() {
  const el = $('#lista');
  if (!el) return;
  if (aba === 'aovivo' && !busca.trim()) return AoVivo.desenharAba(el);
  if (!cat.videos.length) {
    el.innerHTML = `<div class="vazio"><p>Nenhum vídeo ainda.</p><p class="fraco">Escolha as pastas dos seus vídeos na página de gestão do Calivix no servidor.</p><a class="b" href="/" style="text-decoration:none;display:inline-block">Abrir a gestão das pastas</a></div>`;
    return;
  }
  let lista;
  if (busca.trim()) lista = filtrar(cat.videos);
  else if (aba === 'continuar') lista = emAndamento();
  else if (aba === 'pastas') return desenharPastas(el);
  else if (aba.startsWith('c:')) lista = cat.videos.filter((v) => v.categorias.includes(aba.slice(2)));
  else lista = [...cat.videos].sort((a, b) => a.titulo.localeCompare(b.titulo, 'pt', { numeric: true }));
  el.innerHTML = lista.length ? `<div class="grade">${lista.map(cartao).join('')}</div>` : '<div class="vazio">Nada por aqui.</div>';
  ligarCartoes(el);
}

function desenharPastas(el) {
  const bibs = new Map(cat.bibliotecas.map((b) => [b.id, b]));
  if (!pastaAtual) {
    const grupos = new Map();
    for (const v of cat.videos) {
      const k = v.bib + '\u0000' + (v.pasta || '');
      if (!grupos.has(k)) grupos.set(k, { bib: v.bib, pasta: v.pasta || '', n: 0 });
      grupos.get(k).n++;
    }
    const lista = [...grupos.values()].sort((a, b) => (a.pasta || '').localeCompare(b.pasta || '', 'pt', { numeric: true }));
    el.innerHTML = `<div class="pastas">${lista.map((g) => `<button class="pasta" data-bib="${h(g.bib)}" data-pasta="${h(g.pasta)}">
        <svg viewBox="0 0 24 24" fill="currentColor"><path d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/></svg>
        <div><div style="font-weight:600">${h(g.pasta || bibs.get(g.bib)?.nome || 'Pasta')}</div><div class="fraco">${h(bibs.get(g.bib)?.nome || '')} · ${g.n} ${g.n === 1 ? 'vídeo' : 'vídeos'}</div></div></button>`).join('')}</div>`;
    el.querySelectorAll('.pasta').forEach((b) => b.onclick = () => { pastaAtual = { bib: b.dataset.bib, pasta: b.dataset.pasta }; desenharLista(); });
    return;
  }
  const lista = cat.videos.filter((v) => v.bib === pastaAtual.bib && (v.pasta || '') === pastaAtual.pasta)
    .sort((a, b) => a.titulo.localeCompare(b.titulo, 'pt', { numeric: true }));
  el.innerHTML = `<div class="migalha"><button id="voltarPastas">Pastas</button> › <span>${h(pastaAtual.pasta || bibs.get(pastaAtual.bib)?.nome)}</span></div><div class="grade">${lista.map(cartao).join('')}</div>`;
  $('#voltarPastas').onclick = () => { pastaAtual = null; desenharLista(); };
  ligarCartoes(el);
}

function cartao(v) {
  const p = prog[v.id];
  const pct = p && v.duracao ? Math.min(100, (p.concluido ? 100 : (p.posicao / v.duracao) * 100)) : 0;
  const sub = p && !p.concluido && p.posicao > 10 ? `Parou em ${tempo(p.posicao)} · ${h(p.aparelho)}` : p?.concluido ? 'Assistido' : (v.pasta ? h(v.pasta) : '');
  return `<div class="card" data-id="${v.id}">
    <button class="abrir" style="all:unset;display:block;cursor:pointer;width:100%" aria-label="${h(v.titulo)}">
      <div class="capa"><img loading="lazy" src="/api/videos/${v.id}/miniatura" alt="" onerror="this.remove()"><span class="dur">${duracaoCurta(v.duracao)}</span>${pct ? `<div class="barra"><i style="width:${pct.toFixed(1)}%"></i></div>` : ''}</div>
      <div class="t">${h(v.titulo)}</div><div class="s">${sub}</div>
    </button>
    <button class="mais" aria-label="Mais opções"><svg width="18" height="18" viewBox="0 0 24 24" fill="#fff"><circle cx="5" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19" cy="12" r="2"/></svg></button>
  </div>`;
}

function ligarCartoes(el) {
  el.querySelectorAll('.card').forEach((c) => {
    const v = videoPorId(c.dataset.id);
    c.querySelector('.abrir').onclick = () => escolherInicio(v);
    c.querySelector('.mais').onclick = (e) => { e.stopPropagation(); menuVideo(v); };
    c.oncontextmenu = (e) => { e.preventDefault(); menuVideo(v); };
  });
}

// "Tocando agora em outro aparelho": continua daqui, do ponto em que está lá.
function desenharAgora() {
  const el = $('#agora');
  if (!el) return;
  const [id, p] = Object.entries(prog).filter(([vid, x]) => !x.concluido && x.aparelho !== eu && Date.now() - Date.parse(x.em) < 40000 && videoPorId(vid))
    .sort((a, b) => Date.parse(b[1].em) - Date.parse(a[1].em))[0] || [];
  if (!id) { el.innerHTML = ''; return; }
  const v = videoPorId(id);
  el.innerHTML = `<div class="agora"><img src="/api/videos/${v.id}/miniatura" alt="" onerror="this.remove()"><div class="cresce"><div class="fraco">Tocando agora em ${h(p.aparelho)} · ${tempo(p.posicao)}</div><div class="t">${h(v.titulo)}</div></div><button class="b p" id="continuarAqui">Continuar aqui</button></div>`;
  $('#continuarAqui').onclick = () => abrirPlayer(v, p.posicao);
}

setInterval(async () => {
  if (!cat || document.hidden || $('#player:not(.escondido)')) return;
  try { prog = await api('/api/progresso'); desenharAgora(); } catch {}
}, 15000);
document.addEventListener('visibilitychange', () => { if (!document.hidden && cat && !$('#player')) carregarCatalogo().catch(() => {}); });

// ---------- janelas ----------
function janela(html, aoMontar) {
  const m = document.createElement('div');
  m.className = 'modal';
  m.innerHTML = `<div class="caixa">${html}</div>`;
  m.onclick = (e) => { if (e.target === m) m.remove(); };
  document.body.appendChild(m);
  aoMontar?.(m, () => m.remove());
  return m;
}

function escolherInicio(v) {
  const p = prog[v.id];
  if (!p || p.concluido || p.posicao < 15) return abrirPlayer(v, 0);
  janela(`<h2>${h(v.titulo)}</h2>
    <button class="opcao" id="cont"><b>Continuar de ${tempo(p.posicao)}</b><div class="fraco">Parou em ${h(p.aparelho)}, ${quando(p.em)}</div></button>
    <button class="opcao" id="comeco"><b>Assistir do começo</b></button>`, (m, fechar) => {
    $('#cont', m).onclick = () => { fechar(); abrirPlayer(v, p.posicao); };
    $('#comeco', m).onclick = () => { fechar(); abrirPlayer(v, 0); };
  });
}

function menuVideo(v) {
  const p = prog[v.id];
  janela(`<h2>${h(v.titulo)}</h2>
    <button class="opcao" data-a="comeco">Assistir do começo</button>
    <button class="opcao" data-a="cats">Categorias…</button>
    <button class="opcao" data-a="nome">Renomear…</button>
    ${p?.concluido ? '<button class="opcao" data-a="nao">Marcar como não assistido</button>' : '<button class="opcao" data-a="sim">Marcar como assistido</button>'}
    ${p && !p.concluido ? '<button class="opcao" data-a="limpar">Tirar de "Continuar"</button>' : ''}
    <div class="fraco" style="padding:8px 12px">${[v.largura && v.altura ? `${v.largura}×${v.altura}` : '', (v.vcodec || '').toUpperCase(), v.formato?.toUpperCase(), v.legendas.length ? `${v.legendas.length} legenda(s)` : ''].filter(Boolean).join(' · ')}</div>`, (m, fechar) => {
    m.querySelectorAll('[data-a]').forEach((b) => b.onclick = async () => {
      fechar();
      try {
        const a = b.dataset.a;
        if (a === 'comeco') return abrirPlayer(v, 0);
        if (a === 'cats') return escolherCategorias(v);
        if (a === 'nome') {
          const t = prompt('Novo nome', v.titulo);
          if (t && t.trim()) { Object.assign(v, await api(`/api/videos/${v.id}`, 'PATCH', { titulo: t.trim() })); desenharLista(); }
          return;
        }
        if (a === 'sim') prog[v.id] = await api(`/api/progresso/${v.id}`, 'PUT', { posicao: v.duracao, duracao: v.duracao });
        if (a === 'nao' || a === 'limpar') { await api(`/api/progresso/${v.id}`, 'DELETE'); delete prog[v.id]; }
        desenhar();
      } catch (e) { aviso(e.message); }
    });
  });
}

function escolherCategorias(v) {
  const sel = new Set(v.categorias);
  janela(`<h2>Categorias</h2><div class="fraco">${h(v.titulo)}</div><div id="cs" style="margin-top:10px"></div>
    <div class="linha" style="margin-top:14px"><input id="nova" placeholder="Nova categoria" style="flex:1"><button class="b" id="criar">Criar</button></div>
    <div class="acoes"><button class="b p" id="ok">Pronto</button></div>`, (m, fechar) => {
    const pintar = () => { $('#cs', m).innerHTML = cat.categorias.length ? cat.categorias.map((c) => `<button class="chip ${sel.has(c.id) ? 'on' : ''}" data-c="${c.id}">${h(c.nome)}</button>`).join('') : '<span class="fraco">Nenhuma categoria ainda: crie a primeira.</span>';
      m.querySelectorAll('[data-c]').forEach((b) => b.onclick = () => { sel.has(b.dataset.c) ? sel.delete(b.dataset.c) : sel.add(b.dataset.c); pintar(); }); };
    pintar();
    $('#criar', m).onclick = async () => {
      const nome = $('#nova', m).value.trim();
      if (!nome) return;
      try { const c = await api('/api/categorias', 'POST', { nome }); cat.categorias.push(c); sel.add(c.id); $('#nova', m).value = ''; pintar(); } catch (e) { aviso(e.message); }
    };
    $('#ok', m).onclick = async () => {
      fechar();
      try { Object.assign(v, await api(`/api/videos/${v.id}`, 'PATCH', { categorias: [...sel] })); desenhar(); } catch (e) { aviso(e.message); }
    };
  });
}

function abrirAjustes() {
  const q = pref.get('qualidade', 'auto');
  const versaoApp = SHELL?.versao ? `App ${h(SHELL.versao)} · ` : '';
  janela(`<h2>Ajustes</h2>
    <label class="campo"><span>Qualidade do vídeo</span><select id="q">${['auto', 'original', ...(cat?.qualidades || [])].map((k) => `<option value="${k}" ${k === q ? 'selected' : ''}>${QUAL_NOMES[k] || k}</option>`).join('')}</select>
      <div class="fraco" style="margin-top:4px">Automática mede a conexão e baixa a qualidade se o vídeo travar.</div></label>
    <label class="campo linha" style="flex-wrap:nowrap"><input type="checkbox" id="leg" style="width:auto" ${pref.get('legendas', true) ? 'checked' : ''}><span style="margin:0;color:var(--texto)">Mostrar legendas quando houver</span></label>
    <label class="campo"><span>Tamanho da legenda</span><select id="tam">${[['p', 'Pequena'], ['m', 'Média'], ['g', 'Grande']].map(([k, n]) => `<option value="${k}" ${k === pref.get('tamLegenda', 'm') ? 'selected' : ''}>${n}</option>`).join('')}</select></label>
    <div class="campo"><span>Visual (neste aparelho)</span><div class="visuais">${Object.entries(Vidro.VISUAIS).map(([k, n]) => `<button type="button" class="b ${Vidro.atual() === k ? 'p' : ''}" data-v="${k}">${n}</button>`).join('')}</div></div>
    <label class="campo"><span>Nome deste aparelho (aparece em "Continuar")</span><input id="nome" value="${h(eu)}"></label>
    <div class="linha" style="margin-top:6px">
      <a class="b" href="/" style="text-decoration:none">Pastas e categorias</a>
      ${SHELL?.trocarServidor || shellIos ? '<button class="b" id="srv">Trocar servidor</button>' : ''}
      ${SHELL?.atualizar ? '<button class="b" id="atu">Procurar atualização</button>' : ''}
      <button class="b x" id="sair">Sair</button>
    </div>
    <div class="fraco" style="margin-top:14px">${versaoApp}Servidor ${h(cat?.versao || '')} · ${h(location.host)}</div>
    <div class="acoes"><button class="b p" id="ok">Pronto</button></div>`, (m, fechar) => {
    m.querySelectorAll('[data-v]').forEach((b) => b.onclick = () => { Vidro.aplicar(b.dataset.v); m.querySelectorAll('[data-v]').forEach((x) => x.classList.toggle('p', x === b)); });
    $('#ok', m).onclick = async () => {
      pref.set('qualidade', $('#q', m).value);
      pref.set('legendas', $('#leg', m).checked);
      pref.set('tamLegenda', $('#tam', m).value);
      aplicarTamanhoLegenda();
      const nome = $('#nome', m).value.trim();
      if (nome && nome !== eu) { try { eu = (await api('/api/sessao', 'PATCH', { aparelho: nome })).aparelho; } catch (e) { aviso(e.message); } }
      fechar();
    };
    $('#srv', m)?.addEventListener('click', trocarServidor);
    $('#atu', m)?.addEventListener('click', () => { fechar(); confereAtualizacao(true); });
    $('#sair', m).onclick = async () => { try { await api('/api/sair', 'POST'); } catch {} try { localStorage.removeItem('play.token'); } catch {} fechar(); telaEntrada(); };
  });
}

// ---------- atualização automática dos apps de Mac e Windows ----------
const maisNova = (a, b) => {
  const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0);
  return false;
};
async function confereAtualizacao(manual = false) {
  if (!SHELL?.atualizar || !SHELL.versao) return;
  try {
    const i = await api(`/api/apps/atualizacao?plataforma=${encodeURIComponent(SHELL.plataforma)}`);
    if (!i.versao || !maisNova(i.versao, SHELL.versao)) { if (manual) aviso(`O app já está na versão mais nova (${SHELL.versao}).`); return; }
    let token = ''; try { token = localStorage.getItem('play.token') || ''; } catch {}
    aviso(`Atualizando o app para a versão ${i.versao}… ele fecha e abre de novo sozinho.`, 20000);
    await SHELL.atualizar({ url: `${location.origin}/api/apps/baixar/${encodeURIComponent(i.arquivo)}`, token, sha256: i.sha256, arquivo: i.arquivo });
  } catch (e) { if (manual || !/Entre de novo/.test(e.message)) aviso(`Não deu para atualizar o app agora (${e.message}).`, 8000); }
}

// ---------- player ----------
const NECESSARIO = { 1080: 9000, 720: 4500, 480: 2000, 360: 0 }; // kbit/s para cada versão sem travar
let P = null; // estado do player aberto

function podeOriginal(v, video) {
  const vc = (v.vcodec || '').toLowerCase(), ac = (v.acodec || '').toLowerCase(), f = v.formato;
  const audio = !ac || ['aac', 'mp3'].includes(ac) || (!ehApple && ['opus', 'flac', 'vorbis'].includes(ac)) || (ehApple && ['ac3', 'eac3', 'alac', 'flac'].includes(ac));
  if (!audio) return false;
  if (['mp4', 'm4v', 'mov'].includes(f)) {
    if (vc === 'h264') return true;
    if (vc === 'hevc') return !!video.canPlayType('video/mp4; codecs="hvc1.1.6.L120.90"');
    if (vc === 'av1') return !!video.canPlayType('video/mp4; codecs="av01.0.08M.08"');
    return false;
  }
  if (f === 'webm') return ['vp8', 'vp9', 'av1'].includes(vc) && !!video.canPlayType(`video/webm; codecs="${vc === 'av1' ? 'av01.0.08M.08' : vc}"`);
  return false;
}

async function medirBanda(v) {
  // baixa um pedaço do arquivo por até 3 s e mede a velocidade (kbit/s)
  const ctl = new AbortController();
  const t0 = performance.now();
  let bytes = 0;
  const limite = setTimeout(() => ctl.abort(), 3000);
  try {
    const r = await fetch(`/api/videos/${v.id}/arquivo`, { headers: { range: 'bytes=0-6291455' }, signal: ctl.signal, credentials: 'same-origin' });
    const leitor = r.body.getReader();
    for (;;) { const { done, value } = await leitor.read(); if (done) break; bytes += value.length; }
  } catch {}
  clearTimeout(limite);
  const s = Math.max(0.3, (performance.now() - t0) / 1000);
  return (bytes * 8) / 1000 / s;
}

function escada(v, video) {
  const qs = (cat.qualidades || ['1080', '720', '480', '360']).filter((q) => Number(q) <= Math.max(360, v.altura || 1080)).sort((a, b) => b - a);
  return [...(podeOriginal(v, video) ? ['original'] : []), ...qs];
}

async function abrirPlayer(v, inicio = 0) {
  pararPlayer();
  AoVivo.fechar();
  const el = document.createElement('div');
  el.id = 'player';
  el.innerHTML = `<video playsinline controls autoplay preload="auto" ${'disableRemotePlayback' in HTMLMediaElement.prototype ? '' : ''}></video>
    <div class="barraTopo">
      <button class="icone" id="voltar" aria-label="Voltar">${Icones.svg('voltar')}</button>
      <div class="t">${h(v.titulo)}</div>
      ${v.legendas.length ? `<button class="pilula" id="cc">${Icones.pilula('legenda', 'Legendas')}</button>` : ''}
      <button class="pilula" id="qual">${Icones.pilula('ajustes', '…')}</button>
      <button class="pilula" id="mini" title="Miniatura: o vídeo continua numa janelinha enquanto você usa o app ou outros apps">${Icones.pilula('miniatura', 'Miniatura')}</button>
    </div>
    <div class="estado" id="estado">Preparando…</div>`;
  document.body.appendChild(el);
  const video = $('video', el);
  P = { v, video, el, hls: null, fonte: null, modo: pref.get('qualidade', 'auto'), esperas: [], timerEspera: null, ultimoEnvio: 0, inicioCarga: 0, trocando: false };
  P.escada = escada(v, video);

  // legendas ao lado do vídeo (WebVTT gerado pelo servidor)
  v.legendas.forEach((l, i) => {
    const t = document.createElement('track');
    t.kind = 'subtitles'; t.src = `/api/videos/${v.id}/legendas/${l.i}.vtt`; t.label = l.nome || l.idioma || `Legenda ${i + 1}`;
    if (l.idioma) t.srclang = l.idioma.slice(0, 2);
    video.appendChild(t);
  });
  const ligarLegenda = (n) => { [...video.textTracks].forEach((t, i) => { t.mode = i === n ? 'showing' : 'disabled'; }); P.legenda = n; const b = $('#cc', el); Icones.rotular(b, 'legenda', n >= 0 ? (video.textTracks[n]?.label || 'Legenda') : 'Sem legenda'); };
  setTimeout(() => ligarLegenda(pref.get('legendas', true) && v.legendas.length ? 0 : -1), 50);
  $('#cc', el)?.addEventListener('click', () => { const n = P.legenda + 1 >= video.textTracks.length ? -1 : P.legenda + 1; ligarLegenda(n); });

  // miniatura: com ela aberta, Voltar só esconde o player e o vídeo segue na janelinha
  P.mini = Miniatura.preparar(el, video, $('#mini', el), { fechar: () => { if (P?.el === el) fecharPlayer(); }, aviso });
  $('#voltar', el).onclick = () => { if (P.mini.voltar()) desenhar(); else fecharPlayer(); };
  $('#qual', el).onclick = menuQualidade;

  // barra de cima some quando o vídeo está tocando e ninguém mexe
  let quieto;
  const acordar = () => { el.classList.remove('quieto'); clearTimeout(quieto); quieto = setTimeout(() => { if (!video.paused) el.classList.add('quieto'); }, 3000); };
  el.addEventListener('mousemove', acordar); el.addEventListener('touchstart', acordar, { passive: true });
  video.addEventListener('pause', () => el.classList.remove('quieto'));
  acordar();

  video.addEventListener('playing', () => { $('#estado', el)?.remove(); fimEspera(); });
  video.addEventListener('waiting', inicioEspera);
  video.addEventListener('timeupdate', () => { if (Date.now() - P.ultimoEnvio > 10000 && !video.paused) salvarProgresso(); });
  video.addEventListener('pause', () => salvarProgresso());
  video.addEventListener('ended', () => salvarProgresso(true));
  video.addEventListener('error', () => {
    if (!P || P.trocando) return;
    if (P.fonte === 'original') { aviso('Este aparelho não toca o arquivo original: usando uma versão convertida.'); descer(true); }
    else estado('Não deu para tocar o vídeo. Tente outra qualidade.');
  });

  // qualidade inicial
  let fonte = P.modo;
  if (fonte === 'auto') {
    estado('Medindo a conexão…');
    const kbps = await medirBanda(v);
    if (!P || P.v !== v) return;
    const taxa = v.duracao ? (v.tamanho * 8) / 1000 / v.duracao : Infinity;
    fonte = P.escada.find((q) => (q === 'original' ? kbps > taxa * 1.6 : kbps >= NECESSARIO[q])) || P.escada[P.escada.length - 1];
  } else if (fonte === 'original' && !P.escada.includes('original')) {
    aviso('Este aparelho não toca o arquivo original deste vídeo: usando 1080p.');
    fonte = P.escada.find((q) => q !== 'original');
  }
  carregarFonte(fonte, inicio);
}

function estado(msg) {
  if (!P) return;
  let e = $('#estado', P.el);
  if (!e) { e = document.createElement('div'); e.className = 'estado'; e.id = 'estado'; P.el.appendChild(e); }
  e.textContent = msg;
}

function carregarFonte(fonte, inicio) {
  const { v, video } = P;
  P.trocando = true;
  if (P.hls) { P.hls.destroy(); P.hls = null; }
  P.fonte = fonte;
  P.esperas = [];
  P.inicioCarga = Date.now();
  Icones.rotular($('#qual', P.el), 'ajustes', (P.modo === 'auto' ? 'Auto · ' : '') + h(QUAL_NOMES[fonte] || fonte));
  estado('Carregando…');
  const posicionar = () => { if (inicio > 1 && Math.abs(video.currentTime - inicio) > 2) video.currentTime = inicio; };
  if (fonte === 'original') {
    video.src = `/api/videos/${v.id}/arquivo`;
    video.addEventListener('loadedmetadata', posicionar, { once: true });
  } else {
    const url = `/api/videos/${v.id}/hls/${fonte}/index.m3u8`;
    const nativo = !!video.canPlayType('application/vnd.apple.mpegurl');
    if (window.Hls?.isSupported() && !(ehApple && nativo)) {
      const hls = new Hls({ startPosition: inicio > 1 ? inicio : -1, maxBufferLength: 60, maxMaxBufferLength: 180, backBufferLength: 60,
        fragLoadingTimeOut: 45000, fragLoadingMaxRetry: 6, manifestLoadingMaxRetry: 4, xhrSetup: (xhr) => { xhr.withCredentials = true; } });
      hls.on(Hls.Events.ERROR, (_e, d) => {
        if (!d.fatal) return;
        if (d.type === Hls.ErrorTypes.MEDIA_ERROR) hls.recoverMediaError();
        else if (P?.hls === hls) descer(true);
      });
      hls.loadSource(url);
      hls.attachMedia(video);
      P.hls = hls;
    } else {
      video.src = url;
      video.addEventListener('loadedmetadata', posicionar, { once: true });
    }
  }
  video.play().catch(() => { estado('Toque em ▶ para começar'); });
  setTimeout(() => { if (P) P.trocando = false; }, 1500);
}

// Travou: com a qualidade automática, desce um degrau e continua do mesmo ponto.
function inicioEspera() {
  if (!P || P.video.seeking) return;
  clearTimeout(P.timerEspera);
  const limite = Date.now() - P.inicioCarga < 20000 ? 12000 : 8000;
  P.timerEspera = setTimeout(() => descer(), limite);
  P.esperas.push(Date.now());
  P.esperas = P.esperas.filter((t) => Date.now() - t < 90000);
  if (P.esperas.length >= 3 && Date.now() - P.inicioCarga > 15000) descer();
}
function fimEspera() { if (P) clearTimeout(P.timerEspera); }

function descer(forcar = false) {
  if (!P || (P.modo !== 'auto' && !forcar)) return;
  const i = P.escada.indexOf(P.fonte);
  const prox = P.escada[i + 1];
  if (!prox) return;
  const pos = P.video.currentTime;
  aviso(`Conexão lenta: mudando para ${QUAL_NOMES[prox]}.`);
  carregarFonte(prox, pos);
}

function menuQualidade() {
  const opcoes = ['auto', ...P.escada];
  janela(`<h2>Qualidade</h2>${opcoes.map((q) => `<button class="opcao" data-q="${q}">${QUAL_NOMES[q] || q}${(q === 'auto' && P.modo === 'auto') || (P.modo !== 'auto' && q === P.fonte) ? ' ✓' : ''}</button>`).join('')}`, (m, fechar) => {
    m.querySelectorAll('[data-q]').forEach((b) => b.onclick = async () => {
      fechar();
      const q = b.dataset.q, pos = P.video.currentTime;
      P.modo = q;
      if (q === 'auto') {
        const kbps = await medirBanda(P.v);
        const taxa = P.v.duracao ? (P.v.tamanho * 8) / 1000 / P.v.duracao : Infinity;
        carregarFonte(P.escada.find((x) => (x === 'original' ? kbps > taxa * 1.6 : kbps >= NECESSARIO[x])) || P.escada[P.escada.length - 1], pos);
      } else carregarFonte(q, pos);
    });
  });
}

function salvarProgresso(fim = false) {
  if (!P) return;
  const { v, video } = P;
  const posicao = fim ? v.duracao : video.currentTime;
  if (!posicao || posicao < 3) return;
  P.ultimoEnvio = Date.now();
  const corpo = { posicao, duracao: v.duracao || video.duration };
  prog[v.id] = { ...(prog[v.id] || {}), posicao, duracao: corpo.duracao, aparelho: eu, em: new Date().toISOString(), concluido: corpo.duracao > 0 && posicao > corpo.duracao * 0.93 };
  fetch(`/api/progresso/${v.id}`, { method: 'PUT', credentials: 'same-origin', keepalive: true, headers: { 'content-type': 'application/json' }, body: JSON.stringify(corpo) }).catch(() => {});
}

function pararPlayer() {
  if (!P) return;
  salvarProgresso();
  clearTimeout(P.timerEspera);
  if (P.hls) P.hls.destroy();
  Miniatura.sair(P.video);
  P.video.pause();
  P.video.removeAttribute('src');
  P.video.load();
  P.el.remove();
  P = null;
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
}
function fecharPlayer() { pararPlayer(); desenhar(); }

window.addEventListener('pagehide', () => salvarProgresso());
document.addEventListener('keydown', (e) => {
  if (!P || P.el.classList.contains('escondido') || /INPUT|SELECT|TEXTAREA/.test(document.activeElement?.tagName)) return;
  const v = P.video;
  if (e.key === 'Escape' && !document.fullscreenElement && !$('.modal')) fecharPlayer();
  else if (e.key === ' ' || e.key === 'k') { e.preventDefault(); v.paused ? v.play() : v.pause(); }
  else if (e.key === 'ArrowRight') { e.preventDefault(); v.currentTime = Math.min(v.duration || 1e9, v.currentTime + 10); }
  else if (e.key === 'ArrowLeft') { e.preventDefault(); v.currentTime = Math.max(0, v.currentTime - 10); }
  else if (e.key === 'f') { document.fullscreenElement ? document.exitFullscreen() : P.el.requestFullscreen?.(); }
});

iniciar();
