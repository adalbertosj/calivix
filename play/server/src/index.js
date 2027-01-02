// Servidor do Calivix: catálogo dos seus vídeos (pastas do Umbrel e discos), categorias, progresso entre
// aparelhos e entrega por streaming (arquivo original com Range ou HLS mais leve), Ao vivo (placas de captura)
// e as TVs (ajustes por ADB, controle remoto e o MCP do Claude, em src/tvs). Node puro, sem dependências.
import http from 'node:http';
import { Readable } from 'node:stream';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { abrirBanco } from './banco.js';
import { listarPastas, dentroDasRaizes, varrer, legendaVtt } from './midia.js';
import { playlist, segmento, faxina, situacao, QUALIDADES } from './hls.js';
import { criarAoVivo } from './aovivo.js';
import { criarControle } from './controle.js';
import { criarTvs } from './tvs/index.js';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
const PUBLICO = path.resolve(AQUI, '../public');
const VERSAO = JSON.parse(fs.readFileSync(path.resolve(AQUI, '../package.json'), 'utf8')).version;
const PORTA = Number(process.env.PORT || 8798);
const DADOS = process.env.DATA_DIR || path.resolve(AQUI, '../dados');
const CACHE_HLS = process.env.HLS_DIR || path.join(DADOS, 'hls');

const banco = abrirBanco(DADOS);
const db = banco.dados;
const novoId = () => crypto.randomBytes(8).toString('hex');
const agora = () => new Date().toISOString();
faxina(CACHE_HLS);
const aoVivo = criarAoVivo({ dados: DADOS, db, gravar: banco.gravar });
// TVs (o antigo app Calivix): dados em <dados>/tvs, com a mesma chave ADB que as TVs já aprovaram
const tvs = await criarTvs({ dados: process.env.TVS_DIR || path.join(DADOS, 'tvs'), versao: VERSAO });
const controle = criarControle({ tvs, aoVivo, db, banco, dados: DADOS });
for (const sinal of ['SIGTERM', 'SIGINT']) process.prependListener(sinal, () => tvs.gravarJa());

// ---------- senha e sessões ----------
const hashSenha = (senha, sal) => crypto.pbkdf2Sync(senha, sal, 210000, 32, 'sha256').toString('hex');
const tentativas = new Map();
function sessaoDe(req, url) {
  const h = req.headers.authorization || '';
  const ck = /(?:^|;\s*)cpt=([\w-]+)/.exec(req.headers.cookie || '');
  const tok = h.startsWith('Bearer ') ? h.slice(7) : (url.searchParams.get('t') || url.searchParams.get('token') || ck?.[1] || '');
  const s = tok && db.sessoes[tok];
  if (!s) return null;
  if (Date.now() - Date.parse(s.visto || 0) > 60000) { s.visto = agora(); banco.gravar(); }
  return { token: tok, ...s };
}

// ---------- respostas ----------
const json = (res, status, obj, extra = {}) => { res.writeHead(status, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store', ...extra }); res.end(JSON.stringify(obj)); };
// O player (/app/) usa o mesmo endereço do servidor: o cookie da sessão vale para vídeo, legenda e miniatura.
const cookieSessao = (token) => `cpt=${token}; Path=/; HttpOnly; SameSite=Lax; Max-Age=${400 * 86400}`;
const erro = (res, status, msg) => json(res, status, { erro: msg });
const quadrosPedidos = {}; // placa -> pedido de quadro em andamento (um só por vez)
async function corpo(req) {
  let t = '';
  for await (const c of req) { t += c; if (t.length > 1e6) throw Object.assign(new Error('Corpo grande demais'), { status: 413 }); }
  return t ? JSON.parse(t) : {};
}
async function texto(req) {
  let t = '';
  for await (const c of req) { t += c; if (t.length > 1e5) throw Object.assign(new Error('Corpo grande demais'), { status: 413 }); }
  return t;
}
const TIPOS = { '.mp4': 'video/mp4', '.m4v': 'video/mp4', '.mkv': 'video/x-matroska', '.mov': 'video/quicktime', '.webm': 'video/webm', '.avi': 'video/x-msvideo', '.ts': 'video/mp2t', '.m2ts': 'video/mp2t', '.mts': 'video/mp2t', '.wmv': 'video/x-ms-wmv', '.flv': 'video/x-flv', '.mpg': 'video/mpeg', '.mpeg': 'video/mpeg',
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.png': 'image/png', '.svg': 'image/svg+xml', '.jpg': 'image/jpeg', '.ico': 'image/x-icon', '.json': 'application/json', '.webmanifest': 'application/manifest+json',
  '.exe': 'application/vnd.microsoft.portable-executable', '.apk': 'application/vnd.android.package-archive', '.dmg': 'application/x-apple-diskimage' };

// ---------- instaladores dos apps (atualização automática) ----------
// A cada versão, os instaladores vão para <dados>/apps; o app pergunta se há versão mais nova e baixa daqui.
const APPS = path.join(DADOS, 'apps');
const INSTALADORES = {
  // até a 2.0.0 os instaladores se chamavam Calivix-Play-*; a partir da 2.0.1, Calivix-*
  windows: /^Calivix-(?:Play-)?Instalador-(\d+\.\d+\.\d+)\.exe$/,
  mac: /^Calivix-(?:Play-)?(\d+\.\d+\.\d+)\.dmg$/,
  android: /^Calivix-(?:Play-)?(\d+\.\d+\.\d+)\.apk$/,
};
const numeroVersao = (v) => v.split('.').reduce((n, p) => n * 1000 + Number(p), 0);
const somas = new Map();
function instalador(plataforma) {
  const re = INSTALADORES[plataforma];
  if (!re) return null;
  let nomes = [];
  try { nomes = fs.readdirSync(APPS); } catch {}
  const achado = nomes.map((n) => [n, re.exec(n)?.[1]]).filter(([, v]) => v).sort((a, b) => numeroVersao(b[1]) - numeroVersao(a[1]))[0];
  if (!achado) return { versao: null };
  const [arquivo, versao] = achado, arq = path.join(APPS, arquivo), st = fs.statSync(arq);
  let sm = somas.get(arq);
  if (sm?.mtime !== st.mtimeMs) { sm = { mtime: st.mtimeMs, sha256: crypto.createHash('sha256').update(fs.readFileSync(arq)).digest('hex') }; somas.set(arq, sm); }
  return { versao, arquivo, tamanho: st.size, sha256: sm.sha256 };
}

// Arquivo com suporte a Range (pular para qualquer ponto do vídeo sem baixar tudo)
function enviarArquivo(req, res, arq, tipo, extra = {}) {
  let st;
  try { st = fs.statSync(arq); } catch { return erro(res, 404, 'Arquivo não encontrado (o disco está ligado?)'); }
  const cab = { 'content-type': tipo, 'accept-ranges': 'bytes', ...extra };
  const r = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '');
  if (r && (r[1] || r[2])) {
    let ini = r[1] ? Number(r[1]) : st.size - Number(r[2]);
    let fim = r[1] && r[2] ? Number(r[2]) : st.size - 1;
    if (ini >= st.size || ini > fim) { res.writeHead(416, { 'content-range': `bytes */${st.size}` }); return res.end(); }
    fim = Math.min(fim, st.size - 1);
    res.writeHead(206, { ...cab, 'content-range': `bytes ${ini}-${fim}/${st.size}`, 'content-length': fim - ini + 1 });
    if (req.method === 'HEAD') return res.end();
    return fs.createReadStream(arq, { start: ini, end: fim, highWaterMark: 1 << 20 }).pipe(res);
  }
  res.writeHead(200, { ...cab, 'content-length': st.size });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(arq, { highWaterMark: 1 << 20 }).pipe(res);
}

// ---------- catálogo ----------
const bibDe = (id) => db.bibliotecas.find((b) => b.id === id);
const caminhoDo = (v) => { const b = bibDe(v.bib); return b ? path.join(b.caminho, v.rel) : null; };
function resumo(v) {
  return { id: v.id, bib: v.bib, titulo: v.titulo, pasta: v.pasta, duracao: v.duracao, largura: v.largura, altura: v.altura, formato: path.extname(v.rel || '').slice(1).toLowerCase(),
    vcodec: v.vcodec, acodec: v.acodec, tamanho: v.tamanho, legendas: (v.legendas || []).map((l, i) => ({ i, idioma: l.idioma, nome: l.nome, tipo: l.tipo })),
    categorias: v.categorias || [], adicionado: v.adicionado };
}
function catalogo() {
  return {
    versao: VERSAO,
    bibliotecas: db.bibliotecas.map((b) => ({ id: b.id, nome: b.nome, origem: b.origem, varrida: b.varrida, disponivel: fs.existsSync(b.caminho) })),
    categorias: [...db.categorias].sort((a, b) => a.ordem - b.ordem),
    videos: Object.values(db.videos).filter((v) => !v.ausente && bibDe(v.bib)).map(resumo),
    progresso: db.progresso,
    qualidades: Object.keys(QUALIDADES),
  };
}

// Varreduras: uma por vez por biblioteca; atualização automática a cada 20 min.
const varrendo = new Map();
function pedirVarredura(bib) {
  if (varrendo.has(bib.id)) return varrendo.get(bib.id);
  const p = varrer(bib, db, { dirDados: DADOS, gravar: banco.gravar })
    .then((r) => { console.log(`Biblioteca ${bib.nome}: ${r.total} vídeos (${r.novos} novos)`); return r; })
    .catch((e) => { console.log(`Biblioteca ${bib.nome}: ${e.message}`); bib.erro = e.message; throw e; })
    .finally(() => varrendo.delete(bib.id));
  varrendo.set(bib.id, p);
  p.catch(() => {});
  return p;
}
setInterval(() => { for (const b of db.bibliotecas) pedirVarredura(b); }, 20 * 60000).unref();
setTimeout(() => { for (const b of db.bibliotecas) pedirVarredura(b); }, 5000).unref();

function validarPasta(c) {
  const abs = path.resolve(String(c || ''));
  if (!c || !dentroDasRaizes(abs)) throw Object.assign(new Error('Escolha uma pasta dentro das pastas do Umbrel ou de um disco'), { status: 400 });
  if (!fs.existsSync(abs) || !fs.statSync(abs).isDirectory()) throw Object.assign(new Error('Pasta não encontrada'), { status: 400 });
  return abs;
}

// ---------- rotas ----------
async function api(req, res, url) {
  const p = url.pathname, m = req.method;
  // marca: os apps de Mac/Windows 2.0.0 reconhecem o servidor por ela (ou pelo nome)
  if (p === '/api/situacao') return json(res, 200, { versao: VERSAO, configurado: !!db.senha, nome: 'Calivix', marca: 'Calivix' });

  if (p === '/api/configurar' && m === 'POST') {
    if (db.senha) return erro(res, 409, 'A senha já foi criada');
    const b = await corpo(req);
    if (!b.senha || String(b.senha).length < 6) return erro(res, 400, 'A senha precisa ter pelo menos 6 caracteres');
    const sal = crypto.randomBytes(16).toString('hex');
    db.senha = { sal, hash: hashSenha(String(b.senha), sal) };
    banco.gravarJa();
    return entrar(res, b);
  }
  if (p === '/api/entrar' && m === 'POST') {
    const ip = req.socket.remoteAddress;
    const t = tentativas.get(ip) || { n: 0, ate: 0 };
    if (t.ate > Date.now()) return erro(res, 429, 'Muitas tentativas. Espere um minuto.');
    const b = await corpo(req);
    if (!db.senha || hashSenha(String(b.senha || ''), db.senha.sal) !== db.senha.hash) {
      t.n++; if (t.n >= 5) { t.n = 0; t.ate = Date.now() + 60000; } tentativas.set(ip, t);
      return erro(res, 401, 'Senha incorreta');
    }
    tentativas.delete(ip);
    return entrar(res, b);
  }

  const s = sessaoDe(req, url);
  if (!s) return erro(res, 401, 'Entre com a senha do Calivix');
  let r0;

  if (p === '/api/sair' && m === 'POST') { delete db.sessoes[s.token]; banco.gravar(); return json(res, 200, { ok: true }, { 'set-cookie': 'cpt=; Path=/; Max-Age=0' }); }
  if (p === '/api/sessao' && m === 'GET') return json(res, 200, { aparelho: s.nome });
  if (p === '/api/sessao' && m === 'PATCH') {
    const b = await corpo(req);
    if (b.aparelho && db.sessoes[s.token]) { db.sessoes[s.token].nome = String(b.aparelho).trim().slice(0, 60); banco.gravar(); }
    return json(res, 200, { aparelho: db.sessoes[s.token]?.nome });
  }
  if (p === '/api/progresso' && m === 'GET') return json(res, 200, db.progresso);
  if (p === '/api/apps' && m === 'GET') return json(res, 200, Object.fromEntries(Object.keys(INSTALADORES).map((k) => [k, instalador(k)])));
  if (p === '/api/apps/atualizacao' && m === 'GET') {
    const i = instalador(url.searchParams.get('plataforma'));
    return i ? json(res, 200, i) : erro(res, 400, 'Plataforma desconhecida');
  }
  if ((r0 = /^\/api\/apps\/baixar\/([\w.-]+)$/.exec(p)) && m === 'GET') {
    if (!Object.values(INSTALADORES).some((re) => re.test(r0[1]))) return erro(res, 404, 'Instalador não encontrado');
    return enviarArquivo(req, res, path.join(APPS, r0[1]), TIPOS[path.extname(r0[1])], { 'content-disposition': `attachment; filename="${r0[1]}"` });
  }
  if (p === '/api/catalogo' && m === 'GET') return json(res, 200, catalogo());
  if (p === '/api/pastas' && m === 'GET') return json(res, 200, await listarPastas(url.searchParams.get('caminho') || ''));
  if (p === '/api/servidor' && m === 'GET') return json(res, 200, { versao: VERSAO, conversoes: situacao(), varrendo: [...varrendo.keys()] });

  // bibliotecas
  if (p === '/api/bibliotecas' && m === 'GET') return json(res, 200, db.bibliotecas.map((b) => ({ ...b, disponivel: fs.existsSync(b.caminho), videos: Object.values(db.videos).filter((v) => v.bib === b.id && !v.ausente).length, varrendo: varrendo.has(b.id) })));
  if (p === '/api/bibliotecas' && m === 'POST') {
    const b = await corpo(req);
    const caminho = validarPasta(b.caminho);
    const bib = { id: novoId(), nome: String(b.nome || path.basename(caminho)).slice(0, 80), origem: 'servidor', caminho, criada: agora(), varrida: null };
    db.bibliotecas.push(bib); banco.gravar();
    pedirVarredura(bib);
    return json(res, 201, bib);
  }
  let r;
  if ((r = /^\/api\/bibliotecas\/([\w-]+)$/.exec(p))) {
    const bib = bibDe(r[1]);
    if (!bib) return erro(res, 404, 'Biblioteca não encontrada');
    if (m === 'PATCH') {
      const b = await corpo(req);
      if (b.nome) bib.nome = String(b.nome).slice(0, 80);
      // trocar a pasta (outro disco, outra pasta): os vídeos com o mesmo caminho relativo mantêm categorias e progresso
      if (b.caminho && path.resolve(b.caminho) !== bib.caminho) { bib.caminho = validarPasta(b.caminho); pedirVarredura(bib); }
      banco.gravar();
      return json(res, 200, bib);
    }
    if (m === 'DELETE') {
      db.bibliotecas = db.bibliotecas.filter((x) => x !== bib);
      for (const v of Object.values(db.videos)) if (v.bib === bib.id) { delete db.videos[v.id]; delete db.progresso[v.id]; fs.rm(path.join(DADOS, 'miniaturas', v.id + '.jpg'), { force: true }, () => {}); }
      banco.gravar();
      return json(res, 200, { ok: true });
    }
  }
  if ((r = /^\/api\/bibliotecas\/([\w-]+)\/atualizar$/.exec(p)) && m === 'POST') {
    const bib = bibDe(r[1]);
    if (!bib) return erro(res, 404, 'Biblioteca não encontrada');
    const espera = url.searchParams.get('esperar') === '1';
    const pr = pedirVarredura(bib);
    if (espera) return json(res, 200, await pr);
    return json(res, 202, { ok: true });
  }

  // categorias
  if (p === '/api/categorias' && m === 'POST') {
    const b = await corpo(req);
    const nome = String(b.nome || '').trim().slice(0, 60);
    if (!nome) return erro(res, 400, 'Dê um nome à categoria');
    const c = { id: novoId(), nome, ordem: db.categorias.length };
    db.categorias.push(c); banco.gravar();
    return json(res, 201, c);
  }
  if ((r = /^\/api\/categorias\/([\w-]+)$/.exec(p))) {
    const c = db.categorias.find((x) => x.id === r[1]);
    if (!c) return erro(res, 404, 'Categoria não encontrada');
    if (m === 'PATCH') {
      const b = await corpo(req);
      if (b.nome) c.nome = String(b.nome).trim().slice(0, 60);
      if (Number.isFinite(b.ordem)) c.ordem = b.ordem;
      banco.gravar(); return json(res, 200, c);
    }
    if (m === 'DELETE') {
      db.categorias = db.categorias.filter((x) => x !== c);
      for (const v of Object.values(db.videos)) if (v.categorias?.includes(c.id)) v.categorias = v.categorias.filter((x) => x !== c.id);
      banco.gravar(); return json(res, 200, { ok: true });
    }
  }

  // vídeos
  if ((r = /^\/api\/videos\/(\w+)(\/.*)?$/.exec(p))) {
    const v = db.videos[r[1]];
    if (!v) return erro(res, 404, 'Vídeo não encontrado');
    const resto = r[2] || '';
    if (!resto && m === 'GET') return json(res, 200, { ...resumo(v), progresso: db.progresso[v.id] || null });
    if (!resto && m === 'PATCH') {
      const b = await corpo(req);
      if (typeof b.titulo === 'string' && b.titulo.trim()) v.titulo = b.titulo.trim().slice(0, 200);
      if (Array.isArray(b.categorias)) v.categorias = b.categorias.filter((id) => db.categorias.some((c) => c.id === id));
      banco.gravar(); return json(res, 200, resumo(v));
    }
    if (resto === '/miniatura') {
      const arq = path.join(DADOS, 'miniaturas', v.id + '.jpg');
      if (!fs.existsSync(arq)) return erro(res, 404, 'Sem miniatura');
      return enviarArquivo(req, res, arq, 'image/jpeg', { 'cache-control': 'private, max-age=86400' });
    }
    const arquivo = caminhoDo(v);
    if (resto === '/arquivo') return enviarArquivo(req, res, arquivo, TIPOS[path.extname(arquivo).toLowerCase()] || 'application/octet-stream');
    let h;
    if ((h = /^\/hls\/(\d+)\/index\.m3u8$/.exec(resto))) {
      if (!QUALIDADES[h[1]]) return erro(res, 404, 'Qualidade desconhecida');
      res.writeHead(200, { 'content-type': 'application/vnd.apple.mpegurl', 'cache-control': 'no-store' });
      // sessão no endereço (?t=): repassa aos pedaços, para quem não manda cookie (AirPlay do app nativo do iPhone)
      const t = url.searchParams.get('t');
      const lista = playlist(v.duracao);
      return res.end(t && /^[\w-]+$/.test(t) ? lista.replace(/^(\d+\.ts)$/gm, `$1?t=${t}`) : lista);
    }
    if ((h = /^\/hls\/(\d+)\/(\d+)\.ts$/.exec(resto))) {
      if (!fs.existsSync(arquivo)) return erro(res, 404, 'Arquivo não encontrado (o disco está ligado?)');
      const seg = await segmento(v, arquivo, h[1], Number(h[2]), CACHE_HLS);
      return enviarArquivo(req, res, seg, 'video/mp2t', { 'cache-control': 'no-store' });
    }
    if ((h = /^\/legendas\/(\d+)\.vtt$/.exec(resto))) {
      const l = v.legendas?.[Number(h[1])];
      if (!l) return erro(res, 404, 'Legenda não encontrada');
      const destino = path.join(DADOS, 'legendas', `${v.id}-${h[1]}-${v.mtime}.vtt`);
      if (!fs.existsSync(destino)) {
        if (l.tipo === 'arquivo') await legendaVtt(path.join(path.dirname(arquivo), l.arquivo), destino);
        else await legendaVtt(arquivo, destino, l.indice);
      }
      return enviarArquivo(req, res, destino, 'text/vtt; charset=utf-8', { 'cache-control': 'private, max-age=3600' });
    }
  }

  // ao vivo pelo servidor ("No Ar"): placas de captura ligadas no Umbrel; nomes e qualidade valem para todos os aparelhos
  if (p === '/api/aovivo' && m === 'GET') return json(res, 200, await aoVivo.lista());
  // câmeras compartilhadas por outros aplicativos (docs/cameras-compartilhadas.md) e câmeras de rede
  if (p === '/api/aovivo/procurar' && m === 'POST') return json(res, 200, await aoVivo.origens.procurar(await corpo(req)));
  if (p === '/api/aovivo/conexoes' && m === 'POST') return json(res, 200, await aoVivo.origens.conectar(await corpo(req)));
  if ((r = /^\/api\/aovivo\/conexoes\/([\w-]+)$/.exec(p)) && m === 'DELETE') return json(res, 200, await aoVivo.origens.desconectar(r[1]));
  if (p === '/api/aovivo/rede' && m === 'POST') return json(res, 200, await aoVivo.origens.adicionarRede(await corpo(req)));
  if ((r = /^\/api\/aovivo\/rede\/(\w+)$/.exec(p)) && m === 'DELETE') return json(res, 200, await aoVivo.origens.removerRede(r[1]));
  // grupos da aba No Ar
  if (p === '/api/aovivo/grupos' && m === 'POST') return json(res, 200, aoVivo.criarGrupo(await corpo(req)));
  if ((r = /^\/api\/aovivo\/grupos\/(\w+)$/.exec(p)) && m === 'PATCH') return json(res, 200, aoVivo.alterarGrupo(r[1], await corpo(req)));
  if ((r = /^\/api\/aovivo\/grupos\/(\w+)$/.exec(p)) && m === 'DELETE') return json(res, 200, aoVivo.apagarGrupo(r[1]));
  if ((r = /^\/api\/aovivo\/(\w+)$/.exec(p)) && m === 'PATCH') return json(res, 200, await aoVivo.alterar(r[1], await corpo(req)));
  // miniatura da placa: um quadro da imagem dela, renovado no máximo a cada minuto e guardado em disco (se a placa
  // não responder agora, vale o último). A aba Ao vivo dos apps mostra o que está passando, como as capturas das TVs.
  if ((r = /^\/api\/aovivo\/(\w+)\/quadro\.jpg$/.exec(p)) && m === 'GET') {
    const id = r[1], arq = path.join(DADOS, 'quadros', id + '.jpg');
    const st = fs.statSync(arq, { throwIfNoEntry: false });
    if (!st || Date.now() - st.mtimeMs > 60000) {
      quadrosPedidos[id] ||= aoVivo.quadro(id)
        .then((b) => { fs.mkdirSync(path.dirname(arq), { recursive: true }); fs.writeFileSync(arq + '.novo', b); fs.renameSync(arq + '.novo', arq); })
        .catch(() => {}).finally(() => { delete quadrosPedidos[id]; });
      await quadrosPedidos[id];
    }
    if (!fs.existsSync(arq)) return erro(res, 404, 'A placa ainda não tem imagem');
    return enviarArquivo(req, res, arq, 'image/jpeg', { 'cache-control': 'no-store' });
  }
  // modo Estável (box do carro): a placa em pedaços de 1 s, em várias qualidades (HLS)
  if ((r = /^\/api\/aovivo\/(\w+)\/hls\/([\w.]+)$/.exec(p)) && m === 'GET') {
    const a = await aoVivo.hls(r[1], r[2]);
    if (a.texto != null) { res.writeHead(200, { 'content-type': a.tipo, 'cache-control': 'no-store' }); return res.end(a.texto); }
    return enviarArquivo(req, res, a.caminho, a.tipo, { 'cache-control': 'private, max-age=60' });
  }
  // medidas que a box manda de tempos em tempos (para entender resolução, quadros por segundo e rede no carro)
  if ((r = /^\/api\/aovivo\/(\w+)\/medidas$/.exec(p)) && m === 'POST') {
    const b = await corpo(req), n = (v, d = 0) => (Number.isFinite(Number(v)) ? Number(Number(v).toFixed(d)) : '-');
    console.log(`[aovivo] medidas ${r[1]} ${s.nome || 'aparelho'}: nível ${n(b.nivel)} ${n(b.largura)}x${n(b.altura)} ${n(b.fps, 1)} q/s (placa ${n(b.fpsAlvo)}), ida e volta ${n(b.rtt * 1000)} ms (mín ${n(b.rttMin * 1000)}), perda ${n(b.perda * 100, 1)}%, decodificar ${n(b.msQuadro, 1)} ms/quadro, jogados ${n(b.pulados)}${b.mostrados != null ? `, na tela ${n(b.mostrados, 1)} q/s` : ''}${b.congel != null ? `, congelou ${n(b.congel)}x (${n(b.congelMs)} ms), reserva ${n(b.reservaMs)} ms, som remendado ${n(b.somFalho * 100, 2)}%` : ''}, motivo ${String(b.motivo || '-').slice(0, 80)}`);
    return json(res, 200, { ok: true });
  }
  // Ao vivo contínuo da box (2.0.41): repassa o MP4 sem fim do go2rtc enquanto a box estiver lendo
  if ((r = /^\/api\/aovivo\/(\w+)\/continuo\.mp4$/.exec(p)) && m === 'GET') {
    const ac = new AbortController();
    res.on('close', () => ac.abort());
    const g = await aoVivo.continuo(r[1], Number(url.searchParams.get('nivel')) || 0, ac.signal);
    res.writeHead(200, { 'content-type': 'video/mp4', 'cache-control': 'no-store' });
    res.flushHeaders?.();
    const vindo = Readable.fromWeb(g.body).on('error', () => res.destroy());
    // 2.0.52: a box que perde a internet ou é desligada não avisa: a transmissão ficava aberta para ninguém, com a
    // imagem parada, e podia ser entregue assim a quem voltasse. 30 s sem nada passar = fecha (a box abre outra).
    let ultimo = Date.now();
    vindo.on('data', () => { ultimo = Date.now(); });
    const vigia = setInterval(() => { if (Date.now() - ultimo > 30000) res.destroy(); }, 5000);
    res.on('close', () => clearInterval(vigia));
    vindo.pipe(res);
    return;
  }
  if ((r = /^\/api\/aovivo\/(\w+)\/webrtc$/.exec(p)) && m === 'POST') {
    const resposta = await aoVivo.webrtc(r[1], await texto(req), Number(url.searchParams.get('nivel')) || 0);
    res.writeHead(200, { 'content-type': 'application/sdp', 'cache-control': 'no-store' });
    return res.end(resposta);
  }

  // controle remoto (Calivix Remote): o motor das TVs atende direto (antes era uma ponte para o app Calivix)
  if (p.startsWith('/api/controle') && await controle.tratar(req, res, p, s)) return;

  // progresso (continuar em outro aparelho)
  if ((r = /^\/api\/progresso\/(\w+)$/.exec(p))) {
    const v = db.videos[r[1]];
    if (!v) return erro(res, 404, 'Vídeo não encontrado');
    if (m === 'PUT') {
      const b = await corpo(req);
      const posicao = Math.max(0, Number(b.posicao) || 0), duracao = Number(b.duracao) || v.duracao || 0;
      db.progresso[v.id] = { posicao, duracao, aparelho: s.nome || 'aparelho', em: agora(), concluido: duracao > 0 && posicao > duracao * 0.93 };
      banco.gravar(); return json(res, 200, db.progresso[v.id]);
    }
    if (m === 'DELETE') { delete db.progresso[v.id]; banco.gravar(); return json(res, 200, { ok: true }); }
  }
  return erro(res, 404, 'Rota desconhecida');
}

function entrar(res, b) {
  const token = crypto.randomBytes(24).toString('base64url');
  db.sessoes[token] = { nome: String(b.aparelho || 'Navegador').slice(0, 60), criada: agora(), visto: agora() };
  banco.gravar();
  return json(res, 200, { token }, { 'set-cookie': cookieSessao(token) });
}

const servidor = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  try {
    // TVs: /tvs/ (interface), /tvs/api/..., /mcp (Claude) e /launcher.apk
    if (await tvs.tratar(req, res, url, sessaoDe(req, url))) return;
    if (url.pathname.startsWith('/api/')) return await api(req, res, url);
    // interface web (gestão das bibliotecas e categorias)
    // /app/ é o player (computador, iPhone/iPad e navegador); a raiz é a gestão das pastas e categorias
    let rel = decodeURIComponent(url.pathname);
    if (rel === '/app' ) { res.writeHead(302, { location: '/app/' + url.search }); return res.end(); }
    if (rel.startsWith('/app/') && !path.extname(rel)) rel = '/app/index.html';
    else if (rel === '/' || !path.extname(rel)) rel = '/index.html';
    const arq = path.join(PUBLICO, path.normalize(rel));
    if (!arq.startsWith(PUBLICO) || !fs.existsSync(arq)) return erro(res, 404, 'Não encontrado');
    res.writeHead(200, { 'content-type': TIPOS[path.extname(arq)] || 'application/octet-stream', 'cache-control': 'no-cache' });
    fs.createReadStream(arq).pipe(res);
  } catch (e) {
    if (!res.headersSent) erro(res, e.status || 500, e.message);
    else res.destroy();
    if (!e.status) console.error(e);
  }
});
// Controles remotos (iPhone, relógio, navegador) reaproveitam a mesma conexão entre uma tecla e outra: com os 5 s
// padrão do Node, a conexão caía entre as consultas e a tecla seguinte pagava uma conexão nova (mais atraso).
servidor.keepAliveTimeout = 75000;
servidor.headersTimeout = 80000;
servidor.listen(PORTA, () => console.log(`Calivix ${VERSAO} na porta ${PORTA} (dados em ${DADOS})`));
