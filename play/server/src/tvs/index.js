// Servidor do Calivix: guarda as TVs, perfis, tarefas pendentes e pedidos ao Claude, e executa
// tarefas nas TVs que ele mesmo alcança (rede de casa ou Tailnet). Node puro, sem dependências.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { abrirBanco } from './db.js';
import { transporteNode, sondarPorta } from './transporte-node.js';
import { gerarChave } from '../../public/tvs/core/adb.js';
import { executarTarefa, ACOES, conectarTv, confirmarIdentidade } from '../../public/tvs/core/executor.js';
import { criarControle } from './controle.js';
import { tratarMcp } from './mcp.js';
import { credenciais, parear, sondarAdb, acharPortaTls } from './adb-tls.js';
import { normalizarPreset, acoesDoPreset, presetDaTv } from '../../public/tvs/core/presets.js';

const AQUI = path.dirname(fileURLToPath(import.meta.url));
const PUBLICO = path.resolve(AQUI, '../../public/tvs');
const APK_LAUNCHER = process.env.LAUNCHER_APK || path.resolve(PUBLICO, 'launcher/calivix-launcher.apk');
const APK_CARRO = path.resolve(PUBLICO, 'launcher/calivix-carro.apk');

// O módulo das TVs dentro do servidor do Calivix: as rotas ficam em /tvs/api/..., a interface em /tvs/ e o
// MCP do Claude em /mcp. Quem entra é a sessão do servidor (a mesma senha dos vídeos e do Ao vivo).
// Os dados ficam numa pasta própria (calivix.json, capturas, arquivos), igual à do antigo app Calivix,
// para a chave ADB aprovada nas TVs e os pareamentos passarem de um para o outro sem mudar nada.
export async function criarTvs({ dados: DADOS, versao: VERSAO }) {
const banco = abrirBanco(DADOS);
const db = banco.dados;
// A chave ADB é uma só para todos os aparelhos do usuário: a TV pergunta "Permitir depuração?" uma vez.
// CHAVE_ADB_ARQUIVO traz uma chave já aprovada nas TVs (ex.: de uma instalação anterior): se o arquivo
// existe, ele manda, mesmo que o servidor já tenha gerado uma chave própria.
if (process.env.CHAVE_ADB_ARQUIVO && fs.existsSync(process.env.CHAVE_ADB_ARQUIVO)) {
  const k = JSON.parse(fs.readFileSync(process.env.CHAVE_ADB_ARQUIVO, 'utf8'));
  if (k?.n && JSON.stringify(k) !== JSON.stringify(db.chaveAdb)) { db.chaveAdb = k; banco.gravarJa(); console.log('Chave ADB importada de ' + process.env.CHAVE_ADB_ARQUIVO); }
}
if (!db.chaveAdb) { db.chaveAdb = await gerarChave(); banco.gravarJa(); }
if (!db.ajustes.tokenClaude) { db.ajustes.tokenClaude = crypto.randomBytes(24).toString('base64url'); banco.gravar(); }

const id = () => crypto.randomBytes(8).toString('hex');
const agora = () => new Date().toISOString();

// ---------- sessões ----------
// Cada sessão do servidor (um aparelho que entrou com a senha) vira um "aparelho" das TVs, com id fixo
// tirado do token: é ele que aparece como autor das tarefas, dos pedidos e das descobertas.
function aparelhoDe(sessao) {
  const apId = crypto.createHash('sha256').update(String(sessao.token)).digest('hex').slice(0, 16);
  const ap = (db.aparelhos[apId] ||= { id: apId, nome: '', plataforma: 'calivix' });
  ap.nome = String(sessao.nome || ap.nome || 'Aparelho').slice(0, 60);
  ap.visto = agora();
  return { token: sessao.token, aparelho: apId };
}

// ---------- eventos em tempo real (SSE) ----------
const ouvintes = new Set();
function avisar(tipo, extra = {}) {
  const msg = `data: ${JSON.stringify({ tipo, ...extra })}\n\n`;
  for (const r of ouvintes) r.write(msg);
}
setInterval(() => { for (const r of ouvintes) r.write(': pulso\n\n'); }, 25000);

// ---------- estado público para os apps ----------
function estado(sessao) {
  const tvs = Object.values(db.tvs).map((t) => ({ ...t, registro: t.registro ? { criadoEm: t.registro.criadoEm, pacotes: Object.keys(t.registro.pacotes).length } : null,
    temCaptura: fs.existsSync(path.join(DADOS, 'capturas', t.id + '.png')) }));
  return {
    versao: VERSAO, aparelho: sessao.aparelho, aparelhos: db.aparelhos, tvs,
    tarefas: db.tarefas.slice(-300), pedidos: db.pedidos.slice(-200), descobertas: db.descobertas, presets: db.presets,
    ajustes: { redesDoServidor: db.ajustes.redesDoServidor }, acoes: ACOES,
  };
}

// ---------- tarefas ----------
function novaTarefa({ tvId, titulo, acoes, criadaPor, execucao = 'auto', status = 'pendente' }) {
  if (!db.tvs[tvId]) throw erro(404, 'TV não encontrada');
  if (!Array.isArray(acoes) || !acoes.length) throw erro(400, 'A tarefa precisa de pelo menos uma ação');
  for (const a of acoes) if (!ACOES[a.tipo]) throw erro(400, 'Ação desconhecida: ' + a.tipo);
  const t = { id: id(), tvId, titulo: String(titulo || acoes.map((a) => a.tipo).join(', ')).slice(0, 200), acoes, status, execucao,
    criadaPor, criadaEm: agora(), assumidaPor: status === 'executando' ? criadaPor : null, inicio: status === 'executando' ? agora() : null, fim: null, log: [], erro: null, resumo: null };
  db.tarefas.push(t);
  if (db.tarefas.length > 1000) db.tarefas.splice(0, db.tarefas.length - 1000);
  banco.gravar(); avisar('tarefas', { tvId });
  if (status === 'pendente') setTimeout(() => tentarNoServidor(t).catch(() => {}), 50);
  return t;
}

function resumir(r) {
  const p = [];
  if (r.desativar) p.push(`${r.desativar.desativados.length} desativados` + (r.desativar.pulados.length ? `, ${r.desativar.pulados.length} mantidos pelas travas` : ''));
  if (r.ativar) p.push(`${r.ativar.ativados.length} reativados`);
  if (r.restaurar) p.push('restaurada ao estado anterior');
  if (r.launcher) p.push('launcher limpo instalado');
  if (r.conferir) p.push(r.conferir.religados.length ? `${r.conferir.religados.length} religados pelo firmware` : 'nada religado');
  if (r.instalados) p.push(r.instalados.length + ' app(s) instalado(s)');
  if (r.papeis) p.push(r.papeis.length + ' papel(éis) de parede');
  if (r.testeLauncher === true) p.push('launcher em teste'); else if (r.testeLauncher === false) p.push('tela inicial de fábrica de volta');
  if (r.avisos) p.push(r.avisos.length + ' aviso(s)');
  if (r.captura) p.push('captura de tela');
  return p.join(' · ') || 'concluída';
}

// Aplica o relato de um executor (servidor ou aparelho) ao perfil da TV.
function aplicarRelato(tvId, r, quem) {
  let t = db.tvs[tvId];
  if (!t || !r) return;
  if (r.sondagem) {
    t.serial ||= r.sondagem.serial;
    t = juntarMesmaTv(t);   // a mesma TV cadastrada de novo (ex.: mudou de IP) volta a ser uma só
    tvId = t.id;
    t.sondagem = r.sondagem; if (r.sondagem.rede) t.rede = r.sondagem.rede;
  }
  if (r.inventario) t.inventario = r.inventario;
  if (r.registro) t.registro = r.registro;
  if (r.captura) {
    const b = typeof r.captura === 'string' ? Buffer.from(r.captura, 'base64') : Buffer.from(r.captura);
    fs.writeFileSync(path.join(DADOS, 'capturas', tvId + '.png'), b);
    t.capturaEm = agora();
  }
  if (r.launcher) { t.perfil.launcher = { ...(t.perfil.launcher || {}), instalado: true }; }
  if (r.launcherConfig) t.perfil.launcher = { ...(t.perfil.launcher || {}), config: r.launcherConfig };
  if (r.papeis) t.perfil.launcher = { ...(t.perfil.launcher || {}), papeis: r.papeis };
  if (r.papelSistema) t.perfil.papelSistema = r.papelSistema;
  if (r.homeDeFabrica) t.perfil.homeDeFabrica = r.homeDeFabrica;
  if (r.testeLauncher !== undefined) t.perfil.testeLauncher = r.testeLauncher;
  if (r.desativar) t.perfil.desativados = [...new Set([...(t.perfil.desativados || []), ...r.desativar.desativados])];
  if (r.ativar) t.perfil.desativados = (t.perfil.desativados || []).filter((p) => !r.ativar.ativados.includes(p));
  if (r.restaurar) { t.perfil.desativados = []; t.perfil.launcher = { ...(t.perfil.launcher || {}), instalado: false }; }
  t.visto = agora(); t.vistoPor = quem;
  banco.gravar(); avisar('tvs', { tvId });
}

// Cadastros com o mesmo número de série são a mesma TV: fica o mais antigo (com perfil, registro e
// histórico) com o endereço de quem acabou de ser lido; os outros somem e as tarefas deles passam para ele.
// Quem segura o objeto removido acha o que ficou em .juntadaA.
function juntarMesmaTv(lida) {
  if (!lida.serial) return lida;
  const mesmas = Object.values(db.tvs).filter((x) => (x.serial || x.sondagem?.serial) === lida.serial)
    .sort((a, b) => String(a.criadaEm || '').localeCompare(String(b.criadaEm || '')));
  if (mesmas.length < 2) return lida;
  const fica = mesmas[0];
  if (lida !== fica) {
    Object.assign(fica, { ip: lida.ip, porta: lida.porta, adbTls: lida.adbTls ?? fica.adbTls, tailnetIp: lida.tailnetIp || fica.tailnetIp,
      castId: fica.castId || lida.castId || '', local: fica.local || lida.local || '' });
  }
  for (const sai of mesmas.slice(1)) {
    for (const tar of db.tarefas) if (tar.tvId === sai.id) tar.tvId = fica.id;
    // o que o cadastro que sai sabe de mais recente (leitura, apps, captura) passa para o que fica
    if (String(sai.visto || '') > String(fica.visto || '')) {
      for (const k of ['sondagem', 'inventario', 'registro', 'rede', 'visto', 'vistoPor']) if (sai[k]) fica[k] = sai[k];
      const cap = path.join(DADOS, 'capturas', sai.id + '.png');
      if (fs.existsSync(cap)) { fs.renameSync(cap, path.join(DADOS, 'capturas', fica.id + '.png')); fica.capturaEm = sai.capturaEm || fica.capturaEm; }
    }
    // a ficha do controle remoto (método, pareamento, oculto) vai junto
    const ctl = db.controle?.aparelhos;
    if (ctl?.[sai.id]) { ctl[fica.id] ||= ctl[sai.id]; delete ctl[sai.id]; }
    fs.rmSync(path.join(DADOS, 'capturas', sai.id + '.png'), { force: true });
    delete db.tvs[sai.id]; sai.juntadaA = fica.id;
    console.log(`[tvs] ${sai.nome} (${sai.id}) juntada a ${fica.nome} (${fica.id}): mesmo número de série`);
  }
  banco.gravar(); avisar('tvs', { tvId: fica.id });
  return fica;
}

// Na partida: junta os cadastros repetidos que já existem (ex.: a BTV cadastrada de novo quando mudou de IP).
// O mais recente dá o endereço; o mais antigo fica com o id.
{
  const porSerie = {};
  for (const t of Object.values(db.tvs)) { const s = t.serial || t.sondagem?.serial; if (s) (porSerie[s] ||= []).push(t); }
  for (const l of Object.values(porSerie)) if (l.length > 1) {
    const lida = l.sort((a, b) => String(b.visto || '').localeCompare(String(a.visto || '')))[0];
    lida.serial ||= lida.sondagem?.serial;
    juntarMesmaTv(lida);
  }
}

// Por onde o servidor alcança a TV agora: { ip, porta } ou null. TV com Tailscale (100.x) vem primeiro.
// Na depuração por Wi-Fi (adbTls) a porta muda sempre que ela é religada: se a última não responde, o servidor
// varre as portas (~1 min), no máximo a cada 10 min por TV, e guarda a nova.
const varridas = new Map();
async function alcancarTv(t, { varrer = true, intervalo } = {}) {
  const hosts = [t.tailnetIp, t.ip].filter(Boolean);
  if (!t.adbTls) {
    for (const ip of hosts) if (await sondarPorta(ip, t.porta || 5555, 1500)) return { ip, porta: t.porta || 5555 };
    return reencontrarTv(t, intervalo);
  }
  for (const ip of hosts) if (t.porta && await sondarAdb(ip, t.porta) === 'tls') return { ip, porta: t.porta };
  if (!varrer || Date.now() - (varridas.get(t.id) || 0) < 10 * 60000) return null;
  varridas.set(t.id, Date.now());
  for (const ip of hosts) {
    const porta = await acharPortaTls(ip, []);
    if (porta) { t.porta = porta; banco.gravar(); avisar('tvs', { tvId: t.id }); return { ip, porta }; }
  }
  return null;
}

// 2.0.52: a TV que mudou de endereço (o roteador deu outro depois de um reinício). Procura na rede de casa dela quem
// responde na mesma porta do ADB e fica com o que tiver o número de série dela. Nunca pede permissão a um aparelho
// desconhecido (soConhecida): só entra em quem já aceita a chave do Calivix. Quem usa o controle busca no máximo
// a cada 15 s e as tarefas à espera, a cada 10 min; quem pedir durante uma busca (uns 5 s) espera a mesma.
const buscas = new Map(); // id -> { em, p }
function reencontrarTv(t, intervalo = 15000) {
  const serie = t.serial || t.sondagem?.serial;
  if (!serie || !/^(192\.168|10|172\.(1[6-9]|2\d|3[01]))\./.test(t.ip || '')) return null;
  const b = buscas.get(t.id);
  if (b && (b.correndo || Date.now() - b.em < intervalo)) return b.p;
  const nova = { em: Date.now(), correndo: true };
  nova.p = (async () => {
    const porta = t.porta || 5555, rede = t.ip.split('.').slice(0, 3).join('.'), antes = t.ip;
    const outras = new Set(Object.values(db.tvs).filter((x) => x.id !== t.id && x.ip).map((x) => x.ip));
    const ips = Array.from({ length: 254 }, (_, i) => `${rede}.${i + 1}`), abertas = [];
    for (let i = 0; i < ips.length; i += 64) {
      const r = await Promise.all(ips.slice(i, i + 64).map((ip) => sondarPorta(ip, porta, 1200)));
      r.forEach((ok, k) => { if (ok) abertas.push(ips[i + k]); });
    }
    // os endereços guardados das outras TVs por último: duas TVs podem ter trocado de endereço entre si
    abertas.sort((a, b) => outras.has(a) - outras.has(b));
    for (const ip of abertas) {
      let adb = null;
      try {
        adb = await conectarTv({ transporte: transporteNode, jwk: db.chaveAdb, aparelho: 'servidor' }, { ip, porta }, { soConhecida: true });
        if ((await adb.shell('getprop ro.serialno', 5000)).trim() !== serie) continue;
      } catch { continue; } finally { try { adb?.fechar(); } catch {} }
      if (db.tvs[t.id] !== t) return null; // foi apagada ou juntada a outra durante a busca
      if (t.ip === antes && ip !== antes) {
        console.log(`[tvs] ${t.nome}: mudou de ${antes} para ${ip}`);
        t.ip = ip; banco.gravar(); avisar('tvs', { tvId: t.id });
      }
      return { ip, porta };
    }
    return null;
  })().catch(() => null).finally(() => { nova.correndo = false; nova.em = Date.now(); });
  buscas.set(t.id, nova);
  return nova.p;
}

let ocupado = new Set();
async function tentarNoServidor(tarefa) {
  // TVS_SO_LEITURA=1: teste com uma cópia dos dados reais, sem o servidor de teste mexer nas TVs
  if (process.env.TVS_SO_LEITURA === '1') return false;
  if (tarefa.status !== 'pendente' || !['auto', 'servidor'].includes(tarefa.execucao)) return false;
  const t = db.tvs[tarefa.tvId];
  if (!t || ocupado.has(t.id)) return false;
  ocupado.add(t.id);
  let alvo = null;
  try { alvo = await alcancarTv(t, { intervalo: 10 * 60000 }); } finally { ocupado.delete(t.id); }
  if (!alvo || tarefa.status !== 'pendente' || ocupado.has(t.id)) return false;
  ocupado.add(t.id);
  tarefa.status = 'executando'; tarefa.assumidaPor = 'servidor'; tarefa.inicio = agora();
  avisar('tarefas', { tvId: t.id });
  const log = (l) => { tarefa.log.push({ em: agora(), l }); avisar('log', { tarefa: tarefa.id, l }); };
  try {
    const r = await executarTarefa({
      transporte: transporteNode, jwk: db.chaveAdb, aparelho: 'servidor', log, registro: t.registro || null, tls: async () => credenciais(db.chaveAdb),
      salvarRegistro: async (reg) => { t.registro = reg; banco.gravar(); },
      apkLauncher: async () => new Uint8Array(fs.readFileSync(APK_LAUNCHER)),
      apkCarro: async () => new Uint8Array(fs.readFileSync(APK_CARRO)),
      arquivo: async (nome) => new Uint8Array(fs.readFileSync(path.join(DADOS, 'arquivos', path.basename(nome)))),
    }, { ...t, ip: alvo.ip, porta: alvo.porta }, tarefa);
    aplicarRelato(t.id, r, 'servidor');
    tarefa.status = 'concluida'; tarefa.erro = null; tarefa.resumo = resumir(r);
    if (r.comandos) tarefa.saidas = r.comandos;
  } catch (e) {
    tarefa.status = /outra rede|não está alcançável|recusou a porta/.test(e.message) ? 'pendente' : 'falhou';
    tarefa.erro = e.message; log('✗ ' + e.message);
    if (tarefa.status === 'pendente') { tarefa.assumidaPor = null; tarefa.inicio = null; }
  } finally {
    ocupado.delete(t.id);
    tarefa.fim = tarefa.status === 'pendente' ? null : agora();
    banco.gravar(); avisar('tarefas', { tvId: t.id });
  }
  return tarefa.status === 'concluida';
}
// De minuto em minuto, o servidor tenta as pendentes das TVs que ele alcança.
setInterval(() => { for (const t of db.tarefas.filter((x) => x.status === 'pendente')) tentarNoServidor(t).catch(() => {}); }, 60000);
// Tarefa presa em "executando" por um aparelho que sumiu volta para a fila depois de 15 min.
setInterval(() => {
  const lim = Date.now() - 15 * 60000;
  for (const t of db.tarefas) if (t.status === 'executando' && t.assumidaPor !== 'servidor' && Date.parse(t.inicio) < lim) {
    t.status = 'pendente'; t.assumidaPor = null; t.log.push({ em: agora(), l: '↺ o aparelho não terminou; tarefa voltou para a fila' });
  }
}, 60000);

// ---------- HTTP ----------
const erro = (s, m) => Object.assign(new Error(m), { status: s });
const json = (res, s, o) => { res.writeHead(s, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' }); res.end(JSON.stringify(o)); };
async function corpo(req, max = 40e6) {
  const partes = []; let n = 0;
  for await (const c of req) { n += c.length; if (n > max) throw erro(413, 'Envio grande demais'); partes.push(c); }
  const b = Buffer.concat(partes);
  if (!b.length) return {};
  try { return JSON.parse(b); } catch { throw erro(400, 'JSON inválido'); }
}
const TIPOS = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json',
  '.png': 'image/png', '.svg': 'image/svg+xml', '.webmanifest': 'application/manifest+json', '.apk': 'application/vnd.android.package-archive', '.woff2': 'font/woff2' };

function estatico(req, res, p) {
  let arq = path.normalize(path.join(PUBLICO, decodeURIComponent(p)));
  if (!arq.startsWith(PUBLICO)) return json(res, 403, { erro: 'proibido' });
  if (fs.existsSync(arq) && fs.statSync(arq).isDirectory()) arq = path.join(arq, 'index.html');
  if (!fs.existsSync(arq)) arq = path.join(PUBLICO, 'index.html');
  res.writeHead(200, { 'content-type': TIPOS[path.extname(arq)] || 'application/octet-stream', 'cache-control': arq.endsWith('index.html') || arq.endsWith('sw.js') ? 'no-cache' : 'public, max-age=300' });
  fs.createReadStream(arq).pipe(res);
}

const rotas = [];
const rota = (metodo, padrao, fn, publica = false) => rotas.push({ metodo, re: new RegExp('^' + padrao.replace(/:(\w+)/g, '(?<$1>[^/]+)') + '$'), fn, publica });

rota('GET', '/api/situacao', () => ({ versao: VERSAO, configurado: true, nome: 'Calivix' }), true);
rota('GET', '/api/estado', (req, s) => estado(s));
rota('GET', '/api/chave-adb', () => ({ jwk: db.chaveAdb }));
rota('GET', '/api/claude', () => ({ token: db.ajustes.tokenClaude }));
rota('POST', '/api/claude/novo-token', () => { db.ajustes.tokenClaude = crypto.randomBytes(24).toString('base64url'); banco.gravar(); return { token: db.ajustes.tokenClaude }; });
rota('PATCH', '/api/ajustes', async (req) => {
  const b = await corpo(req);
  if (typeof b.redesDoServidor === 'string') db.ajustes.redesDoServidor = b.redesDoServidor.slice(0, 300);
  banco.gravar(); return { ok: true };
});
rota('PATCH', '/api/aparelhos/:id', async (req, s, { id: a }) => {
  const b = await corpo(req);
  if (!db.aparelhos[a]) throw erro(404, 'Aparelho não encontrado');
  if (b.nome) db.aparelhos[a].nome = String(b.nome).slice(0, 60);
  if (b.rede !== undefined) db.aparelhos[a].rede = String(b.rede).slice(0, 80);
  banco.gravar(); avisar('aparelhos'); return db.aparelhos[a];
});

// TVs
// Porta do ADB: 5555 por padrão; algumas TV boxes abrem outra (ex.: 5188).
function portaValida(p, atual = 5555) {
  if (p === undefined || p === null || p === '') return atual;
  const n = Number(p);
  if (!Number.isInteger(n) || n < 1 || n > 65535) throw erro(400, 'Porta inválida: ' + p);
  return n;
}
const TIPOS_TV = ['tv', 'carro'];
rota('POST', '/api/tvs', async (req) => cadastrarTv(await corpo(req)));

// Pareamento da depuração por Wi-Fi (Android 11+): a TV mostra "Parear com código" com um código de 6 dígitos e
// um endereço IP:porta (porta só do pareamento). O servidor pareia a chave do Calivix, acha a porta de conexão
// e cadastra (ou atualiza) a TV com adbTls. b: { nome, local, ip, tailnetIp, tipo, portaPareamento, codigo, tvId? }
async function parearTv(b) {
  const atual = b.tvId ? db.tvs[b.tvId] : null;
  if (b.tvId && !atual) throw erro(404, 'TV não encontrada');
  const ip = String(b.ip || atual?.ip || '').trim(), tailnetIp = String(b.tailnetIp ?? atual?.tailnetIp ?? '').trim();
  const hosts = [tailnetIp, ip].filter(Boolean);
  if (!hosts.length) throw erro(400, 'Informe o IP da TV');
  const portaPar = portaValida(b.portaPareamento, 0);
  if (!portaPar) throw erro(400, 'Informe a porta de pareamento que aparece na TV');
  let r = null, ultimo = null;
  for (const host of hosts) {
    try { r = await parear({ host, porta: portaPar, codigo: b.codigo, jwk: db.chaveAdb }); break; }
    catch (e) { ultimo = e; if (/Código|6 dígitos/.test(e.message)) break; }
  }
  if (!r) throw erro(400, ultimo?.message || 'Não foi possível parear');
  // a porta de conexão é outra; se veio do usuário, tenta primeiro
  let porta = null;
  for (const host of hosts) { porta = await acharPortaTls(host, [Number(b.porta) || 0, atual?.porta]); if (porta) break; }
  let tv;
  if (atual) {
    Object.assign(atual, { ip: ip || atual.ip, tailnetIp, porta: porta || atual.porta, adbTls: true, tipo: TIPOS_TV.includes(b.tipo) ? b.tipo : atual.tipo || 'tv' });
    banco.gravar(); avisar('tvs', { tvId: atual.id }); tv = atual;
  } else tv = cadastrarTv({ nome: b.nome || 'TV box', local: b.local, ip: ip || tailnetIp, tailnetIp, tipo: b.tipo, porta: porta || 5555, adbTls: true });
  const t = novaTarefa({ tvId: tv.id, titulo: 'Leitura inicial', acoes: [{ tipo: 'sondar' }, { tipo: 'inventario' }, { tipo: 'captura' }], criadaPor: b.criadaPor || 'app' });
  return { tv, pareado: r, portaConexao: porta, tarefa: t };
}
rota('POST', '/api/tvs/parear', async (req, s) => parearTv({ ...(await corpo(req)), criadaPor: s.aparelho }));
rota('POST', '/api/tvs/:id/parear', async (req, s, { id: tvId }) => parearTv({ ...(await corpo(req)), tvId, criadaPor: s.aparelho }));
function cadastrarTv(b) {
  if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(String(b.ip || ''))) throw erro(400, 'IP inválido: ' + (b.ip || '(vazio)'));
  // mesma TV (pelo número de série) não é cadastrada duas vezes
  const existente = b.serial && Object.values(db.tvs).find((t) => t.serial === b.serial);
  const t = existente || { id: id(), criadaEm: agora(), perfil: { desativados: [], recursos: {}, launcher: { instalado: false, config: null } } };
  Object.assign(t, {
    nome: String(b.nome || t.nome || 'TV').slice(0, 60), local: String(b.local ?? t.local ?? '').slice(0, 60),
    ip: b.ip || t.ip, porta: portaValida(b.porta, t.porta || 5555),
    // tipo: 'tv' (padrão) ou 'carro' (box de CarPlay/Android Auto com Android de tablet: a tela inicial de
    // fábrica é quem se adapta ao painel do carro, então o launcher limpo não entra e o papel vai para o sistema).
    tipo: TIPOS_TV.includes(b.tipo) ? b.tipo : t.tipo || 'tv', adbTls: b.adbTls ?? t.adbTls ?? false, serial: b.serial || t.serial || '', castId: b.castId || t.castId || '',
    tailnetIp: b.tailnetIp ?? t.tailnetIp ?? '', sondagem: b.sondagem || t.sondagem || null, rede: b.rede || t.rede || b.sondagem?.rede || '',
    lista: b.lista ?? t.lista ?? null,
  });
  db.tvs[t.id] = t; banco.gravar(); avisar('tvs', { tvId: t.id });
  return t;
}
rota('PATCH', '/api/tvs/:id', async (req, s, { id: tvId }) => {
  const t = db.tvs[tvId]; if (!t) throw erro(404, 'TV não encontrada');
  const b = await corpo(req);
  if (b.porta !== undefined) b.porta = portaValida(b.porta);
  if (b.tipo !== undefined && !TIPOS_TV.includes(b.tipo)) throw erro(400, 'Tipo inválido: ' + b.tipo);
  for (const k of ['nome', 'local', 'ip', 'porta', 'tailnetIp', 'lista', 'tipo', 'adbTls']) if (b[k] !== undefined) t[k] = b[k];
  if (b.perfil) t.perfil = { ...t.perfil, ...b.perfil };
  banco.gravar(); avisar('tvs', { tvId }); return t;
});
rota('DELETE', '/api/tvs/:id', (req, s, { id: tvId }) => {
  delete db.tvs[tvId]; db.tarefas = db.tarefas.filter((t) => t.tvId !== tvId || t.status !== 'pendente');
  fs.rmSync(path.join(DADOS, 'capturas', tvId + '.png'), { force: true });
  banco.gravar(); avisar('tvs'); return { ok: true };
});
rota('POST', '/api/tvs/:id/relato', async (req, s, { id: tvId }) => { aplicarRelato(tvId, await corpo(req), s.aparelho); return { ok: true }; });
rota('GET', '/api/tvs/:id/registro', (req, s, { id: tvId }) => ({ registro: db.tvs[tvId]?.registro || null }));
rota('GET', '/api/tvs/:id/captura', (req, s, { id: tvId }, res) => {
  const f = path.join(DADOS, 'capturas', path.basename(tvId) + '.png');
  if (!fs.existsSync(f)) throw erro(404, 'Sem captura');
  res.writeHead(200, { 'content-type': 'image/png', 'cache-control': 'no-store' }); fs.createReadStream(f).pipe(res); return undefined;
});
rota('POST', '/api/tvs/:id/alcance', async (req, s, { id: tvId }) => {
  const t = db.tvs[tvId]; if (!t) throw erro(404, 'TV não encontrada');
  return { alcanca: !!(await alcancarTv(t, { varrer: false })) };
});

// Tarefas
rota('POST', '/api/tarefas', async (req, s) => {
  const b = await corpo(req);
  return novaTarefa({ ...b, criadaPor: s.aparelho, status: b.executarAgora ? 'executando' : 'pendente' });
});
rota('POST', '/api/tarefas/:id/assumir', (req, s, { id: tid }) => {
  const t = db.tarefas.find((x) => x.id === tid); if (!t) throw erro(404, 'Tarefa não encontrada');
  if (t.status !== 'pendente') throw erro(409, t.status === 'executando' ? 'Outro aparelho já está executando esta tarefa' : 'A tarefa não está pendente');
  t.status = 'executando'; t.assumidaPor = s.aparelho; t.inicio = agora(); banco.gravar(); avisar('tarefas', { tvId: t.tvId });
  return t;
});
rota('POST', '/api/tarefas/:id/log', async (req, s, { id: tid }) => {
  const t = db.tarefas.find((x) => x.id === tid); if (!t) throw erro(404, 'Tarefa não encontrada');
  const { linhas = [] } = await corpo(req);
  for (const l of linhas.slice(0, 200)) { t.log.push({ em: agora(), l: String(l).slice(0, 4000) }); avisar('log', { tarefa: tid, l }); }
  banco.gravar(); return { ok: true };
});
rota('POST', '/api/tarefas/:id/concluir', async (req, s, { id: tid }) => {
  const t = db.tarefas.find((x) => x.id === tid); if (!t) throw erro(404, 'Tarefa não encontrada');
  const b = await corpo(req);
  if (b.resultado) aplicarRelato(t.tvId, b.resultado, s.aparelho);
  if (b.devolver) { t.status = 'pendente'; t.assumidaPor = null; t.inicio = null; t.erro = b.erro || null; }
  else { t.status = b.erro ? 'falhou' : 'concluida'; t.erro = b.erro || null; t.fim = agora(); t.resumo = b.erro ? null : resumir(b.resultado || {}); if (b.resultado?.comandos) t.saidas = b.resultado.comandos; }
  banco.gravar(); avisar('tarefas', { tvId: t.tvId }); return t;
});
rota('POST', '/api/tarefas/:id/cancelar', (req, s, { id: tid }) => {
  const t = db.tarefas.find((x) => x.id === tid); if (!t) throw erro(404, 'Tarefa não encontrada');
  if (t.status === 'executando') throw erro(409, 'A tarefa já está sendo executada');
  t.status = 'cancelada'; t.fim = agora(); banco.gravar(); avisar('tarefas', { tvId: t.tvId }); return t;
});
rota('POST', '/api/tarefas/:id/servidor', async (req, s, { id: tid }) => {
  const t = db.tarefas.find((x) => x.id === tid); if (!t) throw erro(404, 'Tarefa não encontrada');
  if (t.execucao === 'aparelho') t.execucao = 'auto';
  const ok = await tentarNoServidor(t);
  return { ok, tarefa: t };
});

// Arquivos (APKs para instalar e imagens de papel de parede)
const ARQUIVO_RE = /\.(apk|jpe?g|png|webp|mp4)$/i;
function guardarArquivo(nome, base64) {
  if (!ARQUIVO_RE.test(nome || '')) throw erro(400, 'Só arquivos .apk, .jpg, .png, .webp ou .mp4');
  const n = id() + '-' + path.basename(nome).replace(/[^\w.-]/g, '_');
  fs.writeFileSync(path.join(DADOS, 'arquivos', n), Buffer.from(base64 || '', 'base64'));
  return n;
}
rota('POST', '/api/arquivos', async (req) => {
  const { nome, base64 } = await corpo(req, 200e6);
  return { arquivo: guardarArquivo(nome, base64) };
});
rota('GET', '/api/arquivos', () => ({ arquivos: listarArquivos() }));
rota('GET', '/api/arquivos/:nome', (req, s, { nome }, res) => {
  const f = path.join(DADOS, 'arquivos', path.basename(nome));
  if (!fs.existsSync(f)) throw erro(404, 'Arquivo não encontrado');
  const tipo = { '.apk': 'application/vnd.android.package-archive', '.png': 'image/png', '.webp': 'image/webp', '.mp4': 'video/mp4' }[path.extname(f).toLowerCase()] || 'image/jpeg';
  res.writeHead(200, { 'content-type': tipo }); fs.createReadStream(f).pipe(res); return undefined;
});

function listarArquivos() {
  const dir = path.join(DADOS, 'arquivos');
  return fs.readdirSync(dir).filter((n) => ARQUIVO_RE.test(n)).map((n) => {
    const st = fs.statSync(path.join(dir, n));
    return { arquivo: n, nome: n.replace(/^[0-9a-f]{16}-/, ''), tamanho: st.size, em: st.mtime.toISOString() };
  }).sort((a, b) => a.nome.localeCompare(b.nome));
}

// Presets: conjuntos de ajustes com nome, que viram uma tarefa em qualquer TV
function salvarPreset(b, pid) {
  const n = normalizarPreset(b);
  const nomes = new Set(listarArquivos().map((a) => a.arquivo));
  const faltam = [...n.apks, ...(n.papeis?.arquivos || [])].filter((a) => !nomes.has(a));
  if (faltam.length) throw erro(400, 'Arquivo não encontrado no servidor: ' + faltam.join(', '));
  let p = pid && db.presets.find((x) => x.id === pid);
  if (pid && !p) throw erro(404, 'Preset não encontrado');
  if (p) Object.assign(p, n, { atualizadoEm: agora() });
  else { p = { id: id(), ...n, criadoEm: agora(), atualizadoEm: agora() }; db.presets.push(p); }
  banco.gravar(); avisar('presets'); return p;
}
function aplicarPreset(tvId, pid, opcoes = {}, criadaPor = 'app') {
  const p = db.presets.find((x) => x.id === pid || x.nome.toLowerCase() === String(pid).toLowerCase());
  if (!p) throw erro(404, 'Preset não encontrado');
  const acoes = acoesDoPreset(p, opcoes, db.tvs[tvId]);
  if (!acoes.length) throw erro(400, 'O preset não tem nada para aplicar');
  return novaTarefa({ tvId, titulo: 'Preset: ' + p.nome, acoes, criadaPor });
}
rota('GET', '/api/presets', () => ({ presets: db.presets }));
rota('POST', '/api/presets', async (req) => salvarPreset(await corpo(req)));
rota('PATCH', '/api/presets/:id', async (req, s, { id: pid }) => salvarPreset(await corpo(req), pid));
rota('DELETE', '/api/presets/:id', (req, s, { id: pid }) => {
  db.presets = db.presets.filter((p) => p.id !== pid); banco.gravar(); avisar('presets'); return { ok: true };
});
rota('GET', '/api/tvs/:id/como-preset', (req, s, { id: tvId }) => {
  if (!db.tvs[tvId]) throw erro(404, 'TV não encontrada');
  return presetDaTv(db.tvs[tvId], listarArquivos().map((a) => a.arquivo));
});
rota('POST', '/api/tvs/:id/preset/:pid', async (req, s, { id: tvId, pid }) => aplicarPreset(tvId, pid, await corpo(req), s.aparelho));

// Calivix Remote: controle remoto virtual dos aparelhos (Android TV Remote v2, ou ADB como alternativa)
const controle = criarControle({
  db, banco, avisar, erro,
  reencontrar: (t) => alcancarTv(t, { varrer: false }),
  conectarAdb: async (t) => {
    const abrir = async (alvo) => {
      if (!alvo) throw erro(502, `${t.nome} não responde ao ADB agora`);
      const adb = await conectarTv({ transporte: transporteNode, jwk: db.chaveAdb, aparelho: 'servidor', tls: async () => credenciais(db.chaveAdb) }, { ...t, ...alvo },
        { aoPedirPermissao: () => avisar('controle', { id: t.id, aviso: 'Confirme na TV: "Permitir depuração USB?"' }) });
      try { await confirmarIdentidade(adb, t); } catch (e) { adb.fechar(); throw e; }
      return adb;
    };
    const alvo = await alcancarTv(t, { varrer: false });
    try { return await abrir(alvo); } catch (e) {
      // 2.0.52: no endereço guardado agora está outro aparelho: procura para onde esta TV foi
      const novo = /número de série diferente/.test(e.message) && !t.adbTls && await reencontrarTv(t);
      if (!novo || novo.ip === alvo.ip) throw e;
      return abrir(novo);
    }
  },
});
controle.rotas(rota, corpo);

// Descobertas (sugestões de TVs e TV boxes vistas por cada aparelho)
rota('POST', '/api/descobertas', async (req, s) => {
  const { itens = [], rede = '' } = await corpo(req);
  db.descobertas[s.aparelho] = { em: agora(), rede: String(rede).slice(0, 80), itens: itens.slice(0, 100) };
  banco.gravar(); avisar('descobertas'); return { ok: true };
});

// Pedidos ao Claude (área de voz)
rota('POST', '/api/pedidos', async (req, s) => {
  const { texto, tvId } = await corpo(req);
  if (!texto || !String(texto).trim()) throw erro(400, 'Pedido vazio');
  const p = { id: id(), texto: String(texto).slice(0, 4000), tvId: tvId || null, origem: s.aparelho, criadoEm: agora(), status: 'novo', resposta: null };
  db.pedidos.push(p); banco.gravar(); avisar('pedidos');
  return p;
});
rota('DELETE', '/api/pedidos/:id', (req, s, { id: pid }) => { db.pedidos = db.pedidos.filter((p) => p.id !== pid); banco.gravar(); avisar('pedidos'); return { ok: true }; });

rota('GET', '/api/eventos', (req, s, p, res) => {
  res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-store', connection: 'keep-alive', 'x-accel-buffering': 'no' });
  res.write('retry: 3000\n\n');
  ouvintes.add(res); req.on('close', () => ouvintes.delete(res));
  return undefined;
});

// Atende /tvs/api/..., /mcp e /launcher.apk; devolve false para o resto (vídeos, Ao vivo, interface do player).
// rotear() também atende /api/controle/... do player e do app Calivix Remote (mesmas rotas, sem o prefixo).
async function rotear(req, res, caminho, sessao) {
  for (const r of rotas) {
    if (r.metodo !== req.method) continue;
    const m = caminho.match(r.re);
    if (!m) continue;
    const s = r.publica ? null : sessao && aparelhoDe(sessao);
    if (!r.publica && !s) throw erro(401, 'Entre com a senha do Calivix');
    const out = await r.fn(req, s, m.groups || {}, res);
    if (out !== undefined) json(res, 200, out);
    return true;
  }
  return false;
}
async function tratar(req, res, url, sessao) {
  try {
    if (url.pathname === '/mcp') {
      res.setHeader('access-control-allow-origin', '*');
      res.setHeader('access-control-allow-headers', 'authorization, content-type, mcp-session-id, mcp-protocol-version');
      res.setHeader('access-control-allow-methods', 'GET, POST, DELETE, OPTIONS');
      if (req.method === 'OPTIONS') { res.writeHead(204); res.end(); return true; }
      await tratarMcp(req, res, { db, banco, novaTarefa, tentarNoServidor, DADOS, VERSAO, avisar, corpo, guardarArquivo, cadastrarTv, salvarPreset, aplicarPreset, listarArquivos, presetDaTv, parearTv });
      return true;
    }
    if (url.pathname === '/launcher.apk' && fs.existsSync(APK_LAUNCHER)) { res.writeHead(200, { 'content-type': TIPOS['.apk'] }); fs.createReadStream(APK_LAUNCHER).pipe(res); return true; }
    if (url.pathname === '/tvs') { res.writeHead(302, { location: '/tvs/' + url.search }); res.end(); return true; }
    if (url.pathname.startsWith('/tvs/api/')) {
      if (!(await rotear(req, res, url.pathname.slice(4), sessao))) throw erro(404, 'Rota não encontrada');
      return true;
    }
    if (url.pathname.startsWith('/tvs/')) { estatico(req, res, url.pathname.slice(4)); return true; }
    return false;
  } catch (e) {
    if (!res.headersSent) json(res, e.status || 500, { erro: e.message });
    if (!e.status) console.error(e);
    return true;
  }
}

return { tratar, rotear, controle, gravarJa: banco.gravarJa, versao: VERSAO };
}
