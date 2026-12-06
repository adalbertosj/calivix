// Calivix Remote: o controle remoto virtual dos aparelhos Android TV / Google TV, comandado pelo servidor
// (funciona de casa e de fora, pela Tailnet). Cada aparelho tem a sua ficha em db.controle.aparelhos:
//   - as TVs do Calivix aparecem sozinhas (mesmo id da TV); dá para cadastrar outros só para o controle;
//   - método "v2" (Android TV Remote, o do app Google TV: pareamento por código e resposta na hora) ou
//     "adb" (input keyevent pela depuração, para aparelhos sem o serviço de controle; mais lento).
// As conexões ficam abertas enquanto alguém usa o controle e fecham sozinhas depois de 10 min parado.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { credenciais } from './adb-tls.js';
import { Pareamento, ConexaoRemoto, novaChaveRemoto, TECLAS } from './remoto-v2.js';
import { sondarPorta } from './transporte-node.js';

const OCIOSO = 10 * 60000;

// Teclado virtual na TV (calivix-teclas, ver play/server/teclas): pelo ADB, cada "input keyevent" leva ~1 s
// numa TV box; com ele a tecla chega em poucos milissegundos. Nome com a impressão do arquivo: versão nova = envio novo.
const TECLADO = fs.readFileSync(path.join(path.dirname(fileURLToPath(import.meta.url)), 'calivix-teclas'));
const TECLADO_NA_TV = '/data/local/tmp/calivix-teclas-' + crypto.createHash('sha256').update(TECLADO).digest('hex').slice(0, 8);
// Tecla do controle -> [tipo, uso HID]: 'k' teclado (setas, Enter, números) ou 'c' consumo (mídia, voltar, início)
const HID = {
  UP: ['k', 0x52], DOWN: ['k', 0x51], LEFT: ['k', 0x50], RIGHT: ['k', 0x4F], OK: ['k', 0x28], ENTER: ['k', 0x28], DEL: ['k', 0x2A],
  NUM_0: ['k', 0x27], NUM_1: ['k', 0x1E], NUM_2: ['k', 0x1F], NUM_3: ['k', 0x20], NUM_4: ['k', 0x21], NUM_5: ['k', 0x22],
  NUM_6: ['k', 0x23], NUM_7: ['k', 0x24], NUM_8: ['k', 0x25], NUM_9: ['k', 0x26],
  BACK: ['c', 0x224], HOME: ['c', 0x223], MENU: ['c', 0x40], VOL_UP: ['c', 0xE9], VOL_DOWN: ['c', 0xEA], MUTE: ['c', 0xE2],
  POWER: ['c', 0x30], PLAY_PAUSE: ['c', 0xCD], STOP: ['c', 0xB7], NEXT: ['c', 0xB5], PREV: ['c', 0xB6],
  REWIND: ['c', 0xB4], FORWARD: ['c', 0xB3], CH_UP: ['c', 0x9C], CH_DOWN: ['c', 0x9D], SEARCH: ['c', 0x221], GUIDE: ['c', 0x8D], CAPTIONS: ['c', 0x61],
};
// Texto: caractere -> [uso HID, Shift] (teclado americano; acentos saem sem o acento)
const TEXTO = (() => {
  const m = {};
  'abcdefghijklmnopqrstuvwxyz'.split('').forEach((c, i) => { m[c] = [0x04 + i, 0]; m[c.toUpperCase()] = [0x04 + i, 2]; });
  '1234567890'.split('').forEach((c, i) => { m[c] = [0x1E + i, 0]; });
  '!@#$%^&*()'.split('').forEach((c, i) => { m[c] = [0x1E + i, 2]; });
  const par = { ' ': 0x2C, '-': 0x2D, '=': 0x2E, '[': 0x2F, ']': 0x30, '\\': 0x31, ';': 0x33, "'": 0x34, '`': 0x35, ',': 0x36, '.': 0x37, '/': 0x38 };
  const shift = { '_': 0x2D, '+': 0x2E, '{': 0x2F, '}': 0x30, '|': 0x31, ':': 0x33, '"': 0x34, '~': 0x35, '<': 0x36, '>': 0x37, '?': 0x38 };
  for (const [c, u] of Object.entries(par)) m[c] = [u, 0];
  for (const [c, u] of Object.entries(shift)) m[c] = [u, 2];
  m['\n'] = [0x28, 0]; m['\t'] = [0x2B, 0];
  return m;
})();
const NOME_V = /^[\w .\-()À-ÿ]{1,60}$/;
const PACOTE_RE = /^[a-zA-Z][\w]*(\.[a-zA-Z_][\w]*)+$/;

// Atalhos de apps (o painel mostra só os instalados, quando o Calivix conhece o inventário do aparelho).
export const ATALHOS = [
  { pacote: 'com.google.android.youtube.tv', nome: 'YouTube' },
  { pacote: 'com.netflix.ninja', nome: 'Netflix' },
  { pacote: 'com.amazon.amazonvideo.livingroom', nome: 'Prime Video' },
  { pacote: 'com.globo.globotv', nome: 'Globoplay' },
  { pacote: 'com.disney.disneyplus', nome: 'Disney+' },
  { pacote: 'com.wbd.stream', nome: 'Max' },
  { pacote: 'com.apple.atve.androidtv.appletv', nome: 'Apple TV' },
  { pacote: 'com.calivix.play', nome: 'Calivix' },
];

export function criarControle({ db, banco, avisar, erro, conectarAdb }) {
  db.controle ||= {};
  db.controle.aparelhos ||= {};
  if (!db.controle.chave) { db.controle.chave = novaChaveRemoto(); banco.gravarJa(); }
  const cred = () => credenciais(db.controle.chave, 'Calivix Remote');
  const fichas = db.controle.aparelhos;
  const conexoes = new Map();   // id -> { v2?: ConexaoRemoto, adb?, usado, estado, abrindo? }
  const pareamentos = new Map(); // id -> { p: Pareamento, em }

  // Ficha completa: a da TV do Calivix (endereços, nome) somada à do controle.
  function ficha(id) {
    const tv = db.tvs[id];
    const f = fichas[id];
    if (!tv && !f) return null;
    return {
      id, nome: f?.nome || tv?.nome || 'Aparelho', local: tv?.local || f?.local || '',
      hosts: [...new Set([tv?.tailnetIp, tv?.ip, f?.tailnetIp, f?.ip].filter(Boolean))],
      tvId: tv ? id : null, tipo: tv?.tipo || 'tv',
      metodo: f?.metodo || metodoPadrao(tv), pareadoEm: f?.pareadoEm || null, hostV2: f?.hostV2 || null,
      modelo: tv?.sondagem ? [tv.sondagem.fabricante, tv.sondagem.modelo].filter(Boolean).join(' ') : (f?.modelo || ''),
      apps: appsDe(tv), visto: tv?.visto || null, oculto: !!f?.oculto,
    };
  }
  // Sem escolha guardada: ADB quando o Calivix sabe que o aparelho não tem o serviço de controle do Google
  // (TV box genérica) ou que ele está desativado; senão o v2.
  function metodoPadrao(tv) {
    const pac = tv?.inventario?.pacotes || tv?.inventario?.instalados;
    const lista = Array.isArray(pac) ? pac.map((p) => (typeof p === 'string' ? p : p.pacote)) : null;
    const SERV = 'com.google.android.tv.remote.service';
    if (lista && (!lista.includes(SERV) || (tv.inventario.desativados || []).includes(SERV))) return 'adb';
    return 'v2';
  }
  function appsDe(tv) {
    const inst = tv?.inventario?.instalados || tv?.inventario?.pacotes;
    const lista = Array.isArray(inst) ? new Set(inst.map((p) => (typeof p === 'string' ? p : p.pacote))) : null;
    const desat = new Set(tv?.perfil?.desativados || []);
    return ATALHOS.filter((a) => (!lista || lista.has(a.pacote)) && !desat.has(a.pacote));
  }
  function publico(id) {
    const f = ficha(id);
    if (!f) return null;
    const c = conexoes.get(id);
    return { ...f, hostV2: undefined, conectado: !!(c?.v2?.pronta || c?.adb), estado: c?.estado || null, pareando: pareamentos.has(id),
      oculto: !!fichas[id]?.oculto, texto: !!(f.tvId || f.metodo === 'adb'), mouse: !!(f.tvId || f.metodo === 'adb') };
  }
  const lista = () => [...new Set([...Object.keys(db.tvs), ...Object.keys(fichas)])].map(publico).filter(Boolean)
    .sort((a, b) => a.nome.localeCompare(b.nome, 'pt'));
  const exigir = (id) => { const f = ficha(id); if (!f) throw erro(404, 'Aparelho não encontrado'); return f; };
  const mudou = (id) => avisar('controle', { id });

  // ---------- conexões ----------
  async function hostV2(f) {
    if (f.hostV2 && f.hosts.includes(f.hostV2) && await sondarPorta(f.hostV2, 6466, 1500)) return f.hostV2;
    for (const h of f.hosts) if (await sondarPorta(h, 6466, 1500)) return h;
    return null;
  }
  async function abrirV2(id, f) {
    const host = await hostV2(f);
    if (!host) throw erro(502, `${f.nome}: o serviço de controle (porta 6466) não responde. A TV está ligada na tomada e com o "controle pelo celular" ativo?`);
    const c = new ConexaoRemoto(host, cred(), { modelo: 'Calivix Remote', fabricante: 'Calivix' });
    try { await c.conectar(); } catch (e) {
      if (e.naoPareado) { if (fichas[id]) { fichas[id].pareadoEm = null; banco.gravar(); } mudou(id); throw erro(409, `${f.nome} não reconhece o Calivix: pareie de novo`); }
      throw erro(502, `${f.nome}: ${e.message}`);
    }
    if (fichas[id] && fichas[id].hostV2 !== host) { fichas[id].hostV2 = host; banco.gravar(); }
    c.on('estado', (e) => { const x = conexoes.get(id); if (x) { x.estado = { ...(x.estado || {}), ...e }; mudou(id); } });
    c.on('fechou', () => { const x = conexoes.get(id); if (x?.v2 === c) { conexoes.delete(id); mudou(id); } });
    return c;
  }
  async function abrirAdb(id, f) {
    if (!f.tvId) throw erro(400, `${f.nome} não é uma TV do Calivix: sem ADB, use o método v2`);
    const adb = await conectarAdb(db.tvs[f.tvId]);
    return adb;
  }
  async function conexao(id) {
    const f = exigir(id);
    let c = conexoes.get(id);
    if (c && (c.v2?.pronta || c.adb)) { c.usado = Date.now(); return c; }
    if (c?.abrindo) return c.abrindo;
    if (f.metodo === 'v2' && !f.pareadoEm) throw erro(409, `${f.nome} ainda não foi pareado com o controle`);
    c = { usado: Date.now(), estado: null };
    c.abrindo = (async () => {
      try {
        if (f.metodo === 'adb') { c.adb = await abrirAdb(id, f); tecladoDe(c, c.adb); } else c.v2 = await abrirV2(id, f);
        if (c.v2) c.estado = { ...c.v2.estado };
        conexoes.set(id, c); return c;
      } catch (e) { conexoes.delete(id); throw e; } finally { c.abrindo = null; mudou(id); }
    })();
    conexoes.set(id, c);
    return c.abrindo;
  }
  function fecharConexao(id) {
    const c = conexoes.get(id); if (!c) return;
    conexoes.delete(id);
    try { c.teclado?.fechar(); } catch {}
    try { c.v2?.fechar(); } catch {}
    try { c.adb?.fechar(); } catch {}
    try { c.adbTexto?.fechar(); } catch {}
  }

  // Abre (uma vez por conexão) o teclado virtual na TV. Sem ele (TV sem /dev/uhid), fica o "input keyevent".
  function tecladoDe(c, adb) {
    if (c.teclado && !c.teclado.caiu) return Promise.resolve(c.teclado);
    if (c.semTeclado) return Promise.resolve(null);
    return (c.tecladoAbrindo ||= abrirTeclado(c, adb).finally(() => { c.tecladoAbrindo = null; }));
  }
  async function abrirTeclado(c, adb) {
    try {
      const existe = (await adb.shell(`[ -x ${TECLADO_NA_TV} ] && echo sim`, 10000)).includes('sim');
      if (!existe) {
        await adb.shell('rm -f /data/local/tmp/calivix-teclas-*', 10000);
        await adb.enviarArquivo(TECLADO, TECLADO_NA_TV, 0o755);
      }
      const f = await adb.abrir('exec:' + TECLADO_NA_TV);
      const dec = new TextDecoder(); let saida = '';
      const espera = (async () => { while (!saida.includes('pronto')) saida += dec.decode(await f.fila.ler(1)); })();
      await Promise.race([espera, new Promise((_, rej) => setTimeout(() => rej(new Error(saida.trim() || 'sem resposta')), 6000))]);
      const enc = new TextEncoder();
      const t = { caiu: false, enviar: (linhas) => f.escrever(enc.encode(linhas)), fechar: () => f.fechar() };
      (async () => { try { for (;;) await f.fila.ler(1); } catch {} t.caiu = true; })();
      c.teclado = t;
      return t;
    } catch (e) {
      console.log('[controle] teclado virtual indisponível, fica o input keyevent:', e.message);
      c.semTeclado = true;
      return null;
    }
  }
  // Conexão ADB para o texto: a do controle (método ADB) ou uma à parte, para TVs que usam o v2.
  async function adbDe(id, c) {
    if (c.adb) return c.adb;
    if (c.adbTexto) return c.adbTexto;
    const f = exigir(id);
    if (!f.tvId) throw erro(400, `${f.nome} não é uma TV do Calivix: sem ADB, não dá para digitar`);
    c.adbTexto = await conectarAdb(db.tvs[f.tvId]);
    return c.adbTexto;
  }
  setInterval(() => { for (const [id, c] of conexoes) if (!c.abrindo && Date.now() - c.usado > OCIOSO) { fecharConexao(id); mudou(id); } }, 60000);
  setInterval(() => { for (const [id, p] of pareamentos) if (Date.now() - p.em > 5 * 60000) { p.p.fechar(); pareamentos.delete(id); mudou(id); } }, 30000);

  // Foto da tela (PNG) e se está ligada, de uma TV do Calivix, pelo ADB (a conexão do controle, se já estiver aberta), para
  // descobrir em qual placa de captura ela está ligada. Os aparelhos escondidos ficam de fora.
  const candidatos = () => Object.keys(db.tvs).filter((id) => !fichas[id]?.oculto);
  async function tela(id, ms = 10000) {
    const t = db.tvs[id];
    if (!t) return null;
    const c = conexoes.get(id);
    let adb = c?.adb || c?.adbTexto, proprio = false;
    if (!adb) { adb = await conectarAdb(t); proprio = true; }
    try {
      // desligada (em espera) não manda imagem pelo HDMI: nem tira a foto
      const energia = await adb.shell('dumpsys power | grep -m1 -o "mWakefulness=[A-Za-z]*"', ms);
      const acordada = !/Asleep|Dozing/i.test(energia);
      if (!acordada) return { png: null, acordada, tipo: t.tipo || 'tv' };
      const png = Buffer.from(await adb.exec('screencap -p', ms));
      // vídeo tocando (sessão de mídia no estado 3): quando a foto sai preta, é o vídeo que não aparece nela
      const tocando = /[1-9]/.test(await adb.shell('dumpsys media_session | grep -c "state=PlaybackState {state=3"', ms).catch(() => '0'));
      return { png, acordada, tocando, tipo: t.tipo || 'tv' };
    } finally { if (proprio) try { adb.fechar(); } catch {} }
  }

  // ---------- ações ----------
  // Mantém o comando em ordem por aparelho (uma tecla não passa a outra).
  const filas = new Map();
  const naFila = (id, fn) => { const ant = filas.get(id) || Promise.resolve(); const p = ant.catch(() => {}).then(fn); filas.set(id, p); return p; };

  // Executa com a conexão aberta; se ela tinha caído sem aviso, abre de novo e tenta mais uma vez.
  async function usar(id, fn) {
    return naFila(id, async () => {
      const c = await conexao(id);
      try { await fn(c); } catch (e) {
        if (e.status) throw e;
        fecharConexao(id);
        await fn(await conexao(id));
      }
      return { ok: true };
    });
  }
  function tecla(id, nome, acao = 'curto') {
    if (!TECLAS[nome] && !/^\d+$/.test(String(nome))) throw erro(400, 'Tecla desconhecida: ' + nome);
    if (!['curto', 'apertar', 'soltar'].includes(acao)) acao = 'curto';
    return usar(id, async (c) => {
      if (c.v2) return c.v2.tecla(nome, acao);
      const hid = HID[nome];
      const t = hid && await tecladoDe(c, c.adb);
      if (t) {
        const [tipo, uso] = hid;
        const linha = acao === 'apertar' ? `${tipo.toUpperCase()} ${uso}` : acao === 'soltar' ? (tipo === 'k' ? 'U' : 'u') : `${tipo} ${uso}`;
        try { return await t.enviar(linha + '\n'); } catch { t.caiu = true; }
      }
      if (acao === 'soltar') return;
      const k = TECLAS[nome] ?? Number(nome);
      await c.adb.shell(`input keyevent ${acao === 'apertar' ? '--longpress ' : ''}${k}`, 10000);
    });
  }
  // Seta de mouse na TV (superfície de toque do controle): pelo teclado virtual, que cria um mouse na TV.
  // b: { dx, dy } move; { x, y } (0 a 1, fração da tela) leva a seta até o ponto; roda: rola;
  // botao: 'clique' | 'direito' | 'apertar' | 'soltar'; zerar: acerta a posição (volta ao canto); fim: tira a seta.
  const tamanhos = new Map(); // id → [largura, altura] da tela da TV
  async function tamanho(id, adb) {
    if (tamanhos.has(id)) return tamanhos.get(id);
    let t = [1920, 1080];
    try {
      const s = await adb.shell('wm size', 8000);
      const m = /Override size:\s*(\d+)x(\d+)/.exec(s) || /Physical size:\s*(\d+)x(\d+)/.exec(s);
      if (m) t = [Number(m[1]), Number(m[2])];
    } catch {}
    tamanhos.set(id, t);
    return t;
  }
  function mouse(id, b = {}) {
    const n = (v, max) => Math.max(-max, Math.min(max, Math.round(Number(v) || 0)));
    const dx = n(b.dx, 4000), dy = n(b.dy, 4000), roda = n(b.roda, 20);
    const fr = (v) => (v === undefined || v === null || !Number.isFinite(Number(v)) ? null : Math.max(0, Math.min(1, Number(v))));
    const x = fr(b.x), y = fr(b.y);
    const linhas = [];
    if (b.zerar) linhas.push('h');
    if (x !== null && y !== null) linhas.push({ x, y });
    else if (dx || dy) linhas.push(`m ${dx} ${dy}`);
    if (roda) linhas.push(`w ${roda}`);
    if (b.botao === 'clique') linhas.push('b 1', 'b 0');
    else if (b.botao === 'direito') linhas.push('b 2', 'b 0');
    else if (b.botao === 'apertar') linhas.push('b 1');
    else if (b.botao === 'soltar') linhas.push('b 0');
    if (b.fim) linhas.push('M');
    if (!linhas.length) return { ok: true };
    return usar(id, async (c) => {
      const adb = await adbDe(id, c);
      const t = await tecladoDe(c, adb);
      if (!t) throw erro(409, 'Esta TV não aceita o mouse do controle (sem /dev/uhid)');
      const [L, A] = typeof linhas[0] === 'object' ? await tamanho(id, adb) : [0, 0];
      const texto = linhas.map((l) => (typeof l === 'object' ? `z ${L} ${A}\na ${Math.round(l.x * (L - 1))} ${Math.round(l.y * (A - 1))}` : l));
      await t.enviar(texto.join('\n') + '\n');
    });
  }

  // Digita um texto no campo que estiver com o foco na TV (pelo teclado virtual; sem ele, "input text").
  function texto(id, s) {
    s = String(s ?? '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').slice(0, 500);
    if (!s) throw erro(400, 'Texto vazio');
    return usar(id, async (c) => {
      const adb = await adbDe(id, c);
      const t = await tecladoDe(c, adb);
      if (t) return t.enviar([...s].map((ch) => TEXTO[ch]).filter(Boolean).map(([u, m]) => `t ${u} ${m}\n`).join(''));
      const limpo = s.replace(/[^\w .,@-]/g, '').replace(/ /g, '%s');
      if (limpo) await adb.shell(`input text '${limpo}'`, 15000);
    });
  }
  function abrir(id, app) {
    app = String(app || '');
    if (!PACOTE_RE.test(app) && !/^[a-z][\w+.-]*:\/\/[^\s'"]+$/i.test(app)) throw erro(400, 'App inválido');
    return usar(id, async (c) => {
      if (c.v2) return c.v2.abrir(app);
      if (PACOTE_RE.test(app)) {
        // O monkey sai com sucesso mesmo quando não acha a tela do app: por isso a saída é conferida.
        const r = String(await c.adb.shell(`monkey -p ${app} -c android.intent.category.LEANBACK_LAUNCHER 1 2>&1 | grep -q 'No activities' && monkey -p ${app} -c android.intent.category.LAUNCHER 1 2>&1 | grep -q 'No activities' && echo NAO_ABRE`, 15000) || '');
        if (r.includes('NAO_ABRE')) { const nome = ATALHOS.find((a) => a.pacote === app)?.nome || app; throw erro(422, `${nome} não abre neste aparelho (o app instalado não tem tela de início; atualize ou instale pela loja)`); }
      }
      else await c.adb.shell(`am start -a android.intent.action.VIEW -d '${app}'`, 15000);
    });
  }

  async function iniciarPareamento(id) {
    const f = exigir(id);
    pareamentos.get(id)?.p.fechar();
    const host = await hostV2(f);
    if (!host) throw erro(502, `${f.nome}: o serviço de controle não responde (portas 6466/6467). Ligue o "controle pelo celular" na TV.`);
    const p = new Pareamento(host, cred(), db.controle.chave, 'Calivix Remote');
    try { await p.iniciar(); } catch (e) { p.fechar(); throw erro(502, `${f.nome}: ${e.message}`); }
    pareamentos.set(id, { p, em: Date.now(), host });
    mudou(id);
    return { ok: true, mensagem: `Digite o código que apareceu na tela de ${f.nome}` };
  }
  async function confirmarPareamento(id, codigo) {
    const f = exigir(id);
    const pa = pareamentos.get(id);
    if (!pa) throw erro(409, 'O pareamento expirou: comece de novo');
    try { await pa.p.confirmar(codigo); } catch (e) {
      if (/Código errado/.test(e.message) && !pa.p.encerrado) throw erro(400, e.message); // dá para tentar de novo
      pa.p.fechar(); pareamentos.delete(id); mudou(id); throw erro(400, e.message);
    }
    pareamentos.delete(id);
    fichas[id] = { ...(fichas[id] || {}), metodo: 'v2', pareadoEm: new Date().toISOString(), hostV2: pa.host };
    if (!db.tvs[id]) fichas[id].nome ||= f.nome;
    banco.gravar(); fecharConexao(id); mudou(id);
    return publico(id);
  }

  function cadastrar(b) {
    const nome = String(b.nome || '').trim();
    if (!NOME_V.test(nome)) throw erro(400, 'Dê um nome ao aparelho');
    const ip = String(b.ip || '').trim();
    if (!/^[\w.:-]{3,100}$/.test(ip)) throw erro(400, 'Endereço inválido');
    const id = crypto.randomBytes(8).toString('hex');
    fichas[id] = { nome, ip, tailnetIp: String(b.tailnetIp || '').trim() || undefined, local: String(b.local || '').slice(0, 60), metodo: 'v2', pareadoEm: null, criadoEm: new Date().toISOString() };
    banco.gravar(); mudou(id);
    return publico(id);
  }
  function alterar(id, b) {
    exigir(id);
    const f = (fichas[id] ||= {});
    if (b.metodo !== undefined) { if (!['v2', 'adb'].includes(b.metodo)) throw erro(400, 'Método inválido'); if (b.metodo === 'adb' && !db.tvs[id]) throw erro(400, 'Só as TVs do Calivix têm ADB'); f.metodo = b.metodo; fecharConexao(id); }
    if (b.oculto !== undefined) f.oculto = !!b.oculto || undefined; // "Esquecer": some da lista do controle (dá para mostrar de novo)
    if (!db.tvs[id]) {
      if (b.nome !== undefined) { if (!NOME_V.test(String(b.nome).trim())) throw erro(400, 'Nome inválido'); f.nome = String(b.nome).trim(); }
      if (b.ip !== undefined) { f.ip = String(b.ip).trim(); f.hostV2 = null; }
    }
    banco.gravar(); mudou(id); return publico(id);
  }
  function remover(id) {
    exigir(id); fecharConexao(id);
    delete fichas[id]; // uma TV do Calivix continua na lista (sem pareamento); um aparelho só do controle some
    banco.gravar(); mudou(id); return { ok: true };
  }

  const situacao = () => ({ aparelhos: lista(), teclas: Object.keys(TECLAS), atalhos: ATALHOS });

  // Rotas: registra em /api/controle/... no roteador do servidor.
  function rotas(rota, corpo) {
    rota('GET', '/api/controle', () => situacao());
    rota('POST', '/api/controle', async (req) => cadastrar(await corpo(req)));
    rota('GET', '/api/controle/:id', (req, s, { id }) => publico(exigir(id).id));
    rota('PATCH', '/api/controle/:id', async (req, s, { id }) => alterar(id, await corpo(req)));
    rota('DELETE', '/api/controle/:id', (req, s, { id }) => remover(id));
    rota('POST', '/api/controle/:id/conectar', async (req, s, { id }) => { await conexao(id); return publico(id); });
    rota('POST', '/api/controle/:id/parear', async (req, s, { id }) => iniciarPareamento(id));
    rota('POST', '/api/controle/:id/codigo', async (req, s, { id }) => confirmarPareamento(id, (await corpo(req)).codigo));
    rota('POST', '/api/controle/:id/tecla', async (req, s, { id }) => { const b = await corpo(req); return tecla(id, String(b.tecla || ''), b.acao); });
    rota('POST', '/api/controle/:id/app', async (req, s, { id }) => abrir(id, (await corpo(req)).app));
    rota('POST', '/api/controle/:id/texto', async (req, s, { id }) => texto(id, (await corpo(req)).texto));
    rota('POST', '/api/controle/:id/mouse', async (req, s, { id }) => mouse(id, await corpo(req)));
  }

  return { rotas, lista, tecla, abrir, texto, mouse, publico, situacao, candidatos, tela };
}
