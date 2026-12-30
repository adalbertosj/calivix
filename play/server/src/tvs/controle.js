// Calivix Remote: o controle remoto virtual dos aparelhos Android TV / Google TV, comandado pelo servidor
// (funciona de casa e de fora, pela Tailnet). Cada aparelho tem a sua ficha em db.controle.aparelhos:
//   - as TVs do Calivix aparecem sozinhas (mesmo id da TV); dá para cadastrar outros só para o controle;
//   - método "v2" (Android TV Remote, o do app Google TV: pareamento por código e resposta na hora) ou
//     "adb" (input keyevent pela depuração, para aparelhos sem o serviço de controle; mais lento) ou
//     "ir" (infravermelho por um Broadlink na rede de casa: receptor de TV a cabo e outros aparelhos sem rede;
//     cada tecla é ensinada uma vez com o controle original e o Broadlink repete o sinal). 2.0.45: o emissor
//     também pode ser um Tuya (Geonav, Smart Life), pela rede de casa (ver tuya.js); e o controle de um aparelho
//     infravermelho tem um modelo de botões ("layout"): receptor de TV a cabo, TV LG ou outra TV;
//     "apple" (Apple TV pela rede, o protocolo do controle do iPhone: ver apple-tv.js; pareamento por 4 números).
// As conexões ficam abertas enquanto alguém usa o controle e fecham sozinhas depois de 10 min parado.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { credenciais } from './adb-tls.js';
import { Pareamento, ConexaoRemoto, novaChaveRemoto, TECLAS } from './remoto-v2.js';
import { sondarPorta } from './transporte-node.js';
import { procurar, Broadlink } from './broadlink.js';
import { NuvemTuya, EmissorTuya, localizar as localizarTuya, REGIOES as REGIOES_TUYA } from './tuya.js';
import { procurarApple, PareamentoApple, ConexaoApple, TECLAS_APPLE } from './apple-tv.js';
import { codigoPadrao, MODELOS_COM_CODIGOS } from './codigos-ir.js';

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
  // 2.0.19: cedilha pelo Alt+C do mapa de teclado padrão do Android (Generic.kcm), o mesmo de qualquer teclado USB
  m['ç'] = [0x06, 4]; m['Ç'] = [0x06, 6]; m['ß'] = [0x16, 4];
  return m;
})();
// 2.0.19: acentos pelas teclas mortas do mapa padrão do Android: Alt+E agudo, Alt+I circunflexo, Alt+N til,
// Alt+U trema, Alt+` crase. A tecla morta e depois a letra (com Shift, se maiúscula) dão a letra acentuada; a
// tecla morta e depois o espaço dão o acento sozinho. [uso HID, modificadores] (4 = Alt, 2 = Shift)
const MORTAS = { '\u0301': [0x08, 4], '\u0302': [0x0C, 4], '\u0303': [0x11, 4], '\u0308': [0x18, 4], '\u0300': [0x35, 4] };
const SOLTOS = { '´': '\u0301', '¨': '\u0308', 'ˆ': '\u0302', '˜': '\u0303' };
// Sem tecla no teclado da TV: o equivalente mais próximo (aspas e travessões do iPhone, ordinais, grau…)
const PARECIDOS = { '“': '"', '”': '"', '„': '"', '«': '"', '»': '"', '‘': "'", '’': "'", '‚': "'", '–': '-', '—': '-', '…': '...',
  '\u00a0': ' ', 'º': 'o', 'ª': 'a', '°': 'o', '€': 'EUR', '£': 'GBP', '×': 'x', '÷': '/', '•': '-' };
// Caractere -> teclas [[uso, mods], ...] no teclado de texto da TV (vazio se não houver como digitar)
function teclasDe(ch) {
  if (TEXTO[ch]) return [TEXTO[ch]];
  if (SOLTOS[ch]) return [MORTAS[SOLTOS[ch]], TEXTO[' ']];
  if (PARECIDOS[ch]) return [...PARECIDOS[ch]].map((c) => TEXTO[c]);
  const [base, ...marcas] = [...ch.normalize('NFD')];
  if (marcas.length === 1 && MORTAS[marcas[0]] && TEXTO[base]) return [MORTAS[marcas[0]], TEXTO[base]];
  // sem tecla morta para este acento (ex.: å, ł): a letra sem o acento, melhor que nada
  const simples = ch.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
  return [...simples].map((c) => TEXTO[c]).filter(Boolean);
}
const NOME_V = /^[\w .\-()À-ÿ]{1,60}$/;
// Infravermelho: além das teclas do Android, as comuns nos controles de receptor (sair, cores, canal anterior…)
const TECLA_IR = /^[A-Z][A-Z0-9_]{0,19}$/;
// Modelos de controle dos aparelhos infravermelho (os apps desenham os botões de cada um)
const LAYOUTS = ['receptor', 'tv-lg', 'tv'];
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

// Os apps que vêm primeiro nos atalhos da Apple TV; ela mesma diz quais tem instalados
const APPS_APPLE = ['com.google.ios.youtube', 'com.netflix.Netflix', 'com.amazon.aiv.AIVApp', 'com.apple.TVWatchList', 'com.disney.disneyplus', 'com.wbd.stream',
  'com.globo.hydra', 'br.com.netcombo.now.iphone', 'com.crunchyroll.iphone', 'com.cbs.canada.app', 'com.spotify.client', 'com.apple.TVMusic', 'com.apple.TVPhotos', 'com.apple.Arcade', 'com.apple.TVAppStore', 'com.apple.TVSettings'];

export function criarControle({ db, banco, avisar, erro, conectarAdb, reencontrar }) {
  db.controle ||= {};
  db.controle.aparelhos ||= {};
  if (!db.controle.chave) { db.controle.chave = novaChaveRemoto(); banco.gravarJa(); }
  const cred = () => credenciais(db.controle.chave, 'Calivix Remote');
  const fichas = db.controle.aparelhos;
  const conexoes = new Map();   // id -> { v2?: ConexaoRemoto, adb?, usado, estado, abrindo? }
  const emissores = new Map();  // id -> Broadlink (aparelhos por infravermelho)
  const aprendendo = new Map(); // id -> { tecla, cancelar }
  const pareamentos = new Map(); // id -> { p: Pareamento, em }

  // Ficha completa: a da TV do Calivix (endereços, nome) somada à do controle.
  function ficha(id) {
    const tv = db.tvs[id];
    const f = fichas[id];
    if (!tv && !f) return null;
    const ir = !tv && f?.metodo === 'ir', apple = !tv && f?.metodo === 'apple';
    return {
      id, nome: f?.nome || tv?.nome || 'Aparelho', local: tv?.local || f?.local || '',
      hosts: [...new Set([tv?.tailnetIp, tv?.ip, f?.tailnetIp, f?.ip].filter(Boolean))],
      tvId: tv ? id : null, tipo: ir ? 'ir' : apple ? 'apple' : (tv?.tipo || 'tv'), apple,
      teclas: apple ? TECLAS_APPLE : undefined, // só as que o aparelho entende (sem a lista: as do Android)
      ir: ir ? { mac: f.mac || null, tipo: f.tipoBroadlink || null, emissor: f.emissor || 'broadlink', tuyaId: f.tuyaId || null } : null,
      emissor: ir ? f.emissor || 'broadlink' : undefined, layout: ir ? f.layout || 'receptor' : apple ? 'apple-tv' : undefined,
      // 2.0.47: nome ou ícone próprio de cada tecla ({ TECLA: { texto?, icone? } }) e se o modelo tem códigos prontos
      rotulos: ir ? f.rotulos || {} : undefined, visual: f?.visual || null, codigosProntos: ir ? MODELOS_COM_CODIGOS[f.layout]?.nome || null : undefined,
      metodo: f?.metodo || metodoPadrao(tv), pareadoEm: f?.pareadoEm || null, hostV2: f?.hostV2 || null,
      modelo: tv?.sondagem ? [tv.sondagem.fabricante, tv.sondagem.modelo].filter(Boolean).join(' ') : (f?.modelo || ''),
      apps: ir ? [] : apple ? f.apps || [] : appsDe(tv), visto: tv?.visto || f?.visto || null, oculto: !!f?.oculto,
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
    if (f.ir) {
      const e = emissores.get(id);
      return { ...f, hostV2: undefined, conectado: !!e?.autenticado, estado: null, pareando: false, texto: false, mouse: false,
        aprendidas: Object.keys(fichas[id].codigos || {}), aprendendo: aprendendo.get(id)?.tecla || null };
    }
    return { ...f, hostV2: undefined, conectado: !!(c?.v2?.pronta || c?.apple?.pronta || c?.adb), estado: c?.estado || null, pareando: pareamentos.has(id),
      oculto: !!fichas[id]?.oculto, texto: !!(f.tvId || f.metodo === 'adb' || f.apple), mouse: !!(f.tvId || f.metodo === 'adb') };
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
    let host = await hostV2(f);
    // 2.0.52: não respondeu em nenhum endereço conhecido: procura a TV pelo número de série (o roteador pode ter trocado o dela)
    if (!host && f.tvId && await reencontrar?.(db.tvs[f.tvId])) host = await hostV2(exigir(id));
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
  // Apple TV: a porta do controle muda quando ela reinicia, e o endereço, quando o roteador quer. Tenta o último
  // lugar conhecido e, se não for ela, procura de novo pelo número de série.
  async function lugarApple(id) {
    const f = fichas[id];
    const x = (await procurarApple({ ips: [f.ip], ms: 700 })).find((a) => a.serie === f.serie)
      || (await procurarApple({ redes: redes(), ips: [f.ip] })).find((a) => a.serie === f.serie);
    if (!x) throw erro(502, `${f.nome}: a Apple TV não responde. Ela está na tomada e na rede de casa?`);
    if (x.ip !== f.ip || x.porta !== f.porta) { f.ip = x.ip; f.porta = x.porta; banco.gravar(); }
    return x;
  }
  async function abrirApple(id) {
    const f = fichas[id];
    const tentar = async (ip, porta) => { const c = new ConexaoApple(ip, porta, f.chaveApple, 'Calivix'); await c.conectar(); return c; };
    let c = null;
    try { c = f.porta ? await tentar(f.ip, f.porta) : null; } catch (e) { if (e.naoPareado) return semPareamento(id); }
    if (!c) {
      const x = await lugarApple(id);
      try { c = await tentar(x.ip, x.porta); } catch (e) { if (e.naoPareado) return semPareamento(id); throw erro(502, `${f.nome}: ${e.message}`); }
    }
    c.on('estado', (e) => { const x = conexoes.get(id); if (x) { x.estado = { ...(x.estado || {}), ...e }; mudou(id); } });
    c.on('fechou', () => { const x = conexoes.get(id); if (x?.apple === c) { conexoes.delete(id); mudou(id); } });
    c.apps().then((l) => {
      const ordem = (a) => { const i = APPS_APPLE.indexOf(a.pacote); return i < 0 ? 99 : i; }, apps = [...l].sort((a, b) => ordem(a) - ordem(b)); // os outros, em ordem alfabética
      if (fichas[id] && JSON.stringify(apps) !== JSON.stringify(fichas[id].apps || [])) { fichas[id].apps = apps; banco.gravar(); mudou(id); }
    }, () => {});
    return c;
  }
  function semPareamento(id) {
    const f = fichas[id]; f.pareadoEm = null; delete f.chaveApple; banco.gravar(); mudou(id);
    throw erro(409, `${f.nome} não reconhece o Calivix: pareie de novo`);
  }
  async function abrirAdb(id, f) {
    if (!f.tvId) throw erro(400, `${f.nome} não é uma TV do Calivix: sem ADB, use o método v2`);
    const adb = await conectarAdb(db.tvs[f.tvId]);
    return adb;
  }
  const responde = (adb) => adb.shell('echo vivo', 2500).then((s) => String(s).includes('vivo'), () => false);
  async function conexao(id) {
    const f = exigir(id);
    if (f.ir) { await emissor(id).autenticar().catch((e) => { throw erro(502, `${f.nome}: ${e.message}`); }); mudou(id); return {}; }
    let c = conexoes.get(id);
    // 2.0.52: a box que reinicia (ou sai da tomada) não avisa que a conexão acabou, e as teclas iam para o vazio por
    // vários minutos. Depois de 4 s sem uso, confere se ela ainda responde; se não, abre outra.
    if (c?.adb && Date.now() - c.usado > 4000 && !(await responde(c.adb))) {
      if (conexoes.get(id) === c) fecharConexao(id);
      c = conexoes.get(id);
    }
    if (c && (c.v2?.pronta || c.apple?.pronta || c.adb)) { c.usado = Date.now(); return c; }
    if (c?.abrindo) return c.abrindo;
    if ((f.metodo === 'v2' || f.apple) && !f.pareadoEm) throw erro(409, `${f.nome} ainda não foi pareado com o controle`);
    c = { usado: Date.now(), estado: null };
    c.abrindo = (async () => {
      try {
        if (f.metodo === 'adb') { c.adb = await abrirAdb(id, f); tecladoDe(c, c.adb); } else if (f.apple) c.apple = await abrirApple(id); else c.v2 = await abrirV2(id, f);
        if (c.v2 || c.apple) c.estado = { ...(c.v2 || c.apple).estado };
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
    try { c.apple?.fechar(); } catch {}
    try { c.adb?.fechar(); } catch {}
    try { c.adbTexto?.fechar(); } catch {}
  }

  // Abre (uma vez por conexão) o teclado virtual na TV. Sem ele (TV sem /dev/uhid), fica o "input keyevent".
  function tecladoDe(c, adb) {
    if (c.teclado && !c.teclado.caiu) return Promise.resolve(c.teclado);
    // sem o teclado (ex.: a box acabou de religar): tenta de novo depois de 30 s
    if (c.semTeclado && Date.now() - c.semTeclado < 30000) return Promise.resolve(null);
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
      c.semTeclado = Date.now();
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
    const f = exigir(id);
    if (f.ir) throw erro(400, `${f.nome} recebe só as teclas ensinadas pelo infravermelho`);
    return naFila(id, async () => {
      const c = await conexao(id);
      try { await fn(c); } catch (e) {
        if (e.status) throw e;
        if (e.recusado) throw erro(422, `${f.nome}: ${e.message}`); // entendeu e disse não: a conexão está boa
        fecharConexao(id);
        await fn(await conexao(id));
      }
      return { ok: true };
    });
  }
  function tecla(id, nome, acao = 'curto') {
    if (ficha(id)?.ir) return teclaIr(id, nome, acao);
    if (ficha(id)?.apple) {
      if (!TECLAS_APPLE.includes(nome)) throw erro(400, 'A Apple TV não tem essa tecla');
      return usar(id, (c) => c.apple.tecla(nome, ['apertar', 'soltar'].includes(acao) ? acao : 'curto'));
    }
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
    // 2.0.27: sobre a imagem da TV, o toque na tela dela (sem seta do Android): baixo/mover/cima = dedo; rolar = arrasto
    const TOQUE = { baixo: 1, mover: 1, cima: 0 };
    if (b.tocar && x !== null && y !== null) {
      if (b.tocar === 'rolar') { if (roda) linhas.push({ x, y, rolar: roda }); }
      else if (b.tocar in TOQUE) linhas.push({ x, y, toque: TOQUE[b.tocar] });
    } else {
      if (b.zerar) linhas.push('h');
      if (x !== null && y !== null) linhas.push({ x, y });
      else if (dx || dy) linhas.push(`m ${dx} ${dy}`);
      if (roda) linhas.push(`w ${roda}`);
      if (b.botao === 'clique') linhas.push('b 1', 'b 0');
      else if (b.botao === 'direito') linhas.push('b 2', 'b 0');
      else if (b.botao === 'apertar') linhas.push('b 1');
      else if (b.botao === 'soltar') linhas.push('b 0');
    }
    if (b.fim) linhas.push('M');
    if (!linhas.length) return { ok: true };
    return usar(id, async (c) => {
      const adb = await adbDe(id, c);
      const t = await tecladoDe(c, adb);
      const [L, A] = typeof linhas[0] === 'object' ? await tamanho(id, adb) : [0, 0];
      if (!t && b.tocar) return toquePorInput(c, adb, linhas, L, A);
      if (!t) throw erro(409, 'Esta TV não aceita o mouse do controle (sem /dev/uhid)');
      const px = (l) => `${Math.round(l.x * (L - 1))} ${Math.round(l.y * (A - 1))}`;
      // rolar: a roda para cima (positiva) puxa o conteúdo para baixo, como o dedo descendo na tela
      const texto = linhas.map((l) => (typeof l !== 'object' ? l : `z ${L} ${A}\n` + (l.rolar ? `r ${px(l)} ${Math.round(Math.max(-3, Math.min(3, l.rolar)) * A / 9)}`
        : l.toque !== undefined ? `p ${px(l)} ${l.toque}` : `a ${px(l)}`)));
      await t.enviar(texto.join('\n') + '\n');
    });
  }

  // Box sem /dev/uhid: o toque vai pelo "input" do Android (mais lento, mas funciona em qualquer box). O dedo
  // encostado fica guardado; ao soltar sai um toque (parado) ou um arrasto (do ponto onde encostou até onde soltou).
  async function toquePorInput(c, adb, linhas, L, A) {
    for (const l of linhas) {
      if (typeof l !== 'object') continue;
      const x = Math.round(l.x * (L - 1)), y = Math.round(l.y * (A - 1));
      if (l.rolar) {
        const d = Math.round(Math.max(-3, Math.min(3, l.rolar)) * A / 9);
        await adb.shell(`input swipe ${x} ${y} ${x} ${Math.max(0, Math.min(A - 1, y + d))} 400`, 10000);
      } else if (l.toque) {
        if (!c.dedo) c.dedo = { x, y, em: Date.now() };
        c.dedo.ax = x; c.dedo.ay = y;
      } else if (c.dedo) {
        const d = c.dedo; c.dedo = null;
        const longe = Math.hypot(x - d.x, y - d.y) > Math.max(12, L / 100);
        const ms = Math.max(100, Math.min(3000, Date.now() - d.em));
        await adb.shell(longe ? `input swipe ${d.x} ${d.y} ${x} ${y} ${ms}` : ms > 600 ? `input swipe ${x} ${y} ${x} ${y} ${ms}` : `input tap ${x} ${y}`, 10000);
      }
    }
  }

  // Digita um texto no campo que estiver com o foco na TV (pelo teclado virtual; sem ele, "input text").
  function texto(id, s) {
    s = String(s ?? '').normalize('NFC').slice(0, 500);
    if (!s) throw erro(400, 'Texto vazio');
    return usar(id, async (c) => {
      if (c.apple) return c.apple.texto(s);
      const adb = await adbDe(id, c);
      const t = await tecladoDe(c, adb);
      if (t) return t.enviar([...s].flatMap(teclasDe).map(([u, m]) => `t ${u} ${m}\n`).join(''));
      // sem o teclado virtual: "input text" só aceita o básico (sem acentos)
      const limpo = s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^\w .,@-]/g, '').replace(/ /g, '%s');
      if (limpo) await adb.shell(`input text '${limpo}'`, 15000);
    });
  }
  function abrir(id, app) {
    app = String(app || '');
    if (!PACOTE_RE.test(app) && !/^[a-z][\w+.-]*:\/\/[^\s'"]+$/i.test(app)) throw erro(400, 'App inválido');
    return usar(id, async (c) => {
      if (c.v2) return c.v2.abrir(app);
      if (c.apple) return c.apple.abrir(app);
      if (PACOTE_RE.test(app)) {
        // O monkey sai com sucesso mesmo quando não acha a tela do app: por isso a saída é conferida.
        const r = String(await c.adb.shell(`monkey -p ${app} -c android.intent.category.LEANBACK_LAUNCHER 1 2>&1 | grep -q 'No activities' && monkey -p ${app} -c android.intent.category.LAUNCHER 1 2>&1 | grep -q 'No activities' && echo NAO_ABRE`, 15000) || '');
        if (r.includes('NAO_ABRE')) { const nome = ATALHOS.find((a) => a.pacote === app)?.nome || app; throw erro(422, `${nome} não abre neste aparelho (o app instalado não tem tela de início; atualize ou instale pela loja)`); }
      }
      else await c.adb.shell(`am start -a android.intent.action.VIEW -d '${app}'`, 15000);
    });
  }

  // ---------- infravermelho (Broadlink) ----------
  // Redes de casa conhecidas (as das TVs e dos Broadlink já cadastrados), para procurar um por um.
  function redes() {
    const l = [...Object.values(db.tvs).map((t) => t.ip), ...Object.values(fichas).map((f) => f.ip)];
    return [...new Set(l.filter((ip) => /^(192\.168|10|172\.(1[6-9]|2\d|3[01]))\./.test(ip || '')).map((ip) => ip.split('.').slice(0, 3).join('.')))];
  }
  async function procurarIr(b = {}) {
    const ips = /^[\d.]{7,15}$/.test(String(b.ip || '')) ? [String(b.ip)] : [];
    const l = await procurar({ redes: redes(), ips });
    const usados = new Map(Object.entries(fichas).filter(([, f]) => f.metodo === 'ir').map(([id, f]) => [f.emissor === 'tuya' ? 'tuya:' + f.tuyaId : f.mac, f.nome]));
    const tuya = await listaTuya(usados);
    return { broadlinks: l.map((x) => ({ ...x, usadoPor: usados.get(x.mac) || null })), tuya };
  }
  // ---------- emissores Tuya (conta da nuvem Tuya, só para achar o emissor e pegar a chave local) ----------
  const contaTuya = () => db.controle.tuya?.clientId && db.controle.tuya?.clientSecret ? db.controle.tuya : null;
  let nuvem = null;
  function nuvemTuya() {
    const c = contaTuya();
    if (!c) throw erro(409, 'Coloque antes a conta Tuya (Access ID e Access Secret do projeto) em Aparelhos › Emissor Tuya');
    if (!nuvem || nuvem.clientId !== c.clientId || nuvem.clientSecret !== c.clientSecret || nuvem.regiao !== c.regiao) nuvem = new NuvemTuya(c);
    return nuvem;
  }
  async function listaTuya(usados = new Map()) {
    const c = contaTuya();
    if (!c) return { configurada: false, aparelhos: [] };
    try {
      const l = await nuvemTuya().aparelhos();
      // primeiro os emissores infravermelho; os outros aparelhos da conta vêm depois (caso a categoria seja outra)
      const ord = l.sort((a, b) => (b.ir - a.ir) || a.nome.localeCompare(b.nome, 'pt'));
      return { configurada: true, regiao: c.regiao, aparelhos: ord.map((x) => ({ ...x, usadoPor: usados.get('tuya:' + x.id) || null })) };
    } catch (e) { return { configurada: true, regiao: c.regiao, aparelhos: [], erro: e.message }; }
  }
  function situacaoTuya() {
    const c = contaTuya();
    return { configurada: !!c, regiao: c?.regiao || 'us', clientId: c ? c.clientId.slice(0, 4) + '…' : '', regioes: Object.fromEntries(Object.entries(REGIOES_TUYA).map(([k, v]) => [k, v.nome])) };
  }
  // O Access Secret nunca volta para os apps; vazio = apaga a conta
  async function guardarTuya(b) {
    const clientId = String(b.clientId || '').trim(), clientSecret = String(b.clientSecret || '').trim(), regiao = String(b.regiao || 'us');
    if (!clientId && !clientSecret) { delete db.controle.tuya; nuvem = null; banco.gravar(); return situacaoTuya(); }
    if (!REGIOES_TUYA[regiao]) throw erro(400, 'Centro de dados da Tuya inválido');
    if (!/^[a-z0-9]{10,64}$/i.test(clientId) || !/^[a-z0-9]{16,64}$/i.test(clientSecret)) throw erro(400, 'Access ID ou Access Secret em formato inválido (copie os dois da página do projeto em iot.tuya.com)');
    const n = new NuvemTuya({ regiao, clientId, clientSecret });
    try { await n.garanteToken(); } catch (e) { throw erro(400, e.message); }
    db.controle.tuya = { regiao, clientId, clientSecret, em: new Date().toISOString() };
    nuvem = n; banco.gravar();
    return situacaoTuya();
  }
  async function cadastrarTuya(b, nome) {
    const tuyaId = String(b.tuyaId || '').trim();
    if (!/^[\w-]{6,40}$/.test(tuyaId)) throw erro(400, 'Emissor Tuya inválido');
    let d;
    try { d = await nuvemTuya().detalhe(tuyaId); } catch (e) { throw erro(502, `Conta Tuya: ${e.message}`); }
    if (!d.chave) throw erro(502, 'A Tuya não informou a chave local deste emissor');
    const ipDado = /^[\d.]{7,15}$/.test(String(b.ip || '')) ? String(b.ip) : null;
    const ip = await localizarTuya({ id: tuyaId, chave: d.chave, redes: redes(), ips: ipDado ? [ipDado] : [] });
    if (!ip) throw erro(502, `${d.nome || 'O emissor'} não respondeu na rede de casa. Ele está ligado e no mesmo Wi-Fi do servidor? Se souber o IP dele (no roteador), informe.`);
    const id = crypto.randomBytes(8).toString('hex');
    fichas[id] = { nome, metodo: 'ir', emissor: 'tuya', tuyaId, chaveLocal: d.chave, jeitoTuya: d.jeito || undefined, ip, layout: layoutDe(b.layout),
      local: String(b.local || '').slice(0, 60), codigos: {}, pareadoEm: new Date().toISOString(), criadoEm: new Date().toISOString() };
    banco.gravar(); mudou(id);
    return publico(id);
  }
  const layoutDe = (l) => (LAYOUTS.includes(l) ? l : 'receptor');
  function emissor(id) {
    let e = emissores.get(id);
    const f = fichas[id];
    if (!e || e.ip !== f.ip) {
      e?.fechar();
      e = f.emissor === 'tuya' ? new EmissorTuya({ ip: f.ip, id: f.tuyaId, chave: f.chaveLocal, jeito: f.jeitoTuya })
        : new Broadlink({ ip: f.ip, mac: f.mac, tipo: f.tipoBroadlink });
      emissores.set(id, e);
    }
    return e;
  }
  // Não respondeu: o Broadlink pode ter ganhado outro IP do roteador. Procura pelo MAC e guarda o endereço novo.
  async function reencontrar(id) {
    const f = fichas[id];
    if (f.emissor === 'tuya') {
      const ip = await localizarTuya({ id: f.tuyaId, chave: f.chaveLocal, redes: redes(), ips: [f.ip] });
      if (!ip) return false;
      if (ip !== f.ip) { console.log(`[controle] ${f.nome}: emissor Tuya mudou de ${f.ip} para ${ip}`); f.ip = ip; banco.gravar(); }
      emissores.get(id)?.fechar(); emissores.delete(id);
      return true;
    }
    const achado = (await procurar({ redes: redes(), ips: [f.ip] })).find((x) => x.mac === f.mac);
    if (!achado) return false;
    if (achado.ip !== f.ip) { console.log(`[controle] ${f.nome}: Broadlink mudou de ${f.ip} para ${achado.ip}`); f.ip = achado.ip; banco.gravar(); }
    emissores.get(id)?.fechar(); emissores.delete(id);
    return true;
  }
  async function comEmissor(id, fn) {
    const f = exigir(id);
    try { return await fn(emissor(id)); } catch (e) {
      if (!e.semResposta) throw erro(502, `${f.nome}: ${e.message}`);
      if (!await reencontrar(id).catch(() => false)) throw erro(502, `${f.nome}: o emissor infravermelho não responde. Ele está ligado na tomada e no Wi-Fi de casa?`);
      try { return await fn(emissor(id)); } catch (e2) { throw erro(502, `${f.nome}: ${e2.message}`); }
    }
  }
  function teclaIr(id, nome, acao) {
    if (acao === 'soltar') return { ok: true }; // o sinal é um só: segurar = o app repete a tecla
    const sinal = fichas[id].codigos?.[nome];
    if (!sinal) throw erro(404, `A tecla ${nome} ainda não foi ensinada: toque em "Ensinar teclas" e aperte essa tecla no controle original`);
    return naFila(id, async () => {
      await comEmissor(id, (e) => e.enviar(sinal));
      guardarJeito(id);
      fichas[id].visto = new Date().toISOString();
      return { ok: true };
    });
  }
  // Ensinar uma tecla: o Broadlink acende a luz e espera a tecla do controle original (até 25 s).
  async function aprenderIr(id, nome) {
    const f = exigir(id);
    if (!f.ir) throw erro(400, 'Só os aparelhos por infravermelho aprendem teclas');
    if (!TECLA_IR.test(nome || '')) throw erro(400, 'Tecla inválida');
    aprendendo.get(id)?.cancelar();
    let cancelado = false;
    const vez = { tecla: nome, cancelar: () => { cancelado = true; } };
    aprendendo.set(id, vez); mudou(id);
    try {
      const sinal = await comEmissor(id, (e) => e.aprender(25000, () => cancelado));
      if (cancelado) throw erro(409, 'Cancelado');
      if (!sinal) throw erro(408, 'Nenhuma tecla chegou ao emissor infravermelho. Aponte o controle original para ele, bem perto, e tente de novo.');
      (fichas[id].codigos ||= {})[nome] = sinal;
      guardarJeito(id);
      fichas[id].visto = new Date().toISOString();
      banco.gravar();
      return publico(id);
    } finally { if (aprendendo.get(id) === vez) aprendendo.delete(id); mudou(id); }
  }
  // Tuya: o jeito do emissor (pontos novos ou antigos) fica guardado depois da primeira conversa
  function guardarJeito(id) {
    const f = fichas[id], e = emissores.get(id);
    if (f?.emissor === 'tuya' && e?.jeito && f.jeitoTuya !== e.jeito) { f.jeitoTuya = e.jeito; banco.gravar(); }
  }
  function esquecerTecla(id, nome) {
    const f = exigir(id);
    if (!f.ir) throw erro(400, 'Só os aparelhos por infravermelho têm teclas ensinadas');
    aprendendo.get(id)?.cancelar();
    if (nome) delete fichas[id].codigos?.[nome];
    banco.gravar(); mudou(id);
    return publico(id);
  }
  // 2.0.47: códigos prontos do modelo do controle (TV LG), sem ensinar. Sem "teclas": todas as do modelo.
  // Sem "substituir": só as teclas ainda sem código (as ensinadas ficam como estão).
  function usarCodigosProntos(id, b = {}) {
    const f = exigir(id);
    if (!f.ir) throw erro(400, 'Só os aparelhos por infravermelho têm códigos');
    const m = MODELOS_COM_CODIGOS[f.layout];
    if (!m) throw erro(400, 'Este modelo de controle não tem códigos prontos: ensine as teclas com o controle original');
    const teclas = Array.isArray(b.teclas) ? b.teclas.map(String) : Object.keys(m.tabela);
    const c = (fichas[id].codigos ||= {});
    let n = 0;
    for (const t of teclas) {
      if (!b.substituir && c[t]) continue;
      const sinal = codigoPadrao(f.layout, f.ir.emissor, t);
      if (sinal) { c[t] = sinal; n++; }
    }
    banco.gravar(); mudou(id);
    return { ...publico(id), colocados: n };
  }
  // 2.0.47: nome ou ícone próprio de uma tecla; os dois vazios = volta ao padrão
  function rotularTecla(id, tecla, b = {}) {
    const f = exigir(id);
    if (!f.ir) throw erro(400, 'Só os controles por infravermelho têm botões editáveis');
    if (!TECLA_IR.test(tecla || '')) throw erro(400, 'Tecla inválida');
    const texto = String(b.texto || '').trim().slice(0, 24), icone = String(b.icone || '').trim();
    if (icone && !/^[a-zA-Z]{2,20}$/.test(icone)) throw erro(400, 'Ícone inválido');
    const r = (fichas[id].rotulos ||= {});
    if (!texto && !icone) delete r[tecla]; else r[tecla] = { ...(texto ? { texto } : {}), ...(icone ? { icone } : {}) };
    if (!Object.keys(r).length) delete fichas[id].rotulos;
    banco.gravar(); mudou(id);
    return publico(id);
  }
  function cadastrarIr(b) {
    const nome = String(b.nome || '').trim();
    if (!NOME_V.test(nome)) throw erro(400, 'Dê um nome ao aparelho');
    if (b.emissor === 'tuya') return cadastrarTuya(b, nome);
    const ip = String(b.ip || '').trim(), mac = String(b.mac || '').trim().toLowerCase();
    if (!/^[\d.]{7,15}$/.test(ip)) throw erro(400, 'Endereço do emissor infravermelho inválido');
    if (!/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/.test(mac)) throw erro(400, 'MAC do emissor infravermelho inválido');
    const id = crypto.randomBytes(8).toString('hex');
    // "pareadoEm" já preenchido: para os apps, o aparelho está pronto para usar (não há pareamento)
    fichas[id] = { nome, metodo: 'ir', ip, mac, tipoBroadlink: Number(b.tipo) || 0x2737, layout: layoutDe(b.layout), local: String(b.local || '').slice(0, 60),
      codigos: {}, pareadoEm: new Date().toISOString(), criadoEm: new Date().toISOString() };
    banco.gravar(); mudou(id);
    return publico(id);
  }

  // ---------- Apple TV ----------
  async function procurarAppleTv(b = {}) {
    const ips = /^[\d.]{7,15}$/.test(String(b.ip || '')) ? [String(b.ip)] : [];
    const usados = new Map(Object.values(fichas).filter((f) => f.metodo === 'apple').map((f) => [f.serie, f.nome]));
    return { aparelhos: (await procurarApple({ redes: redes(), ips })).map((x) => ({ ...x, usadoPor: usados.get(x.serie) || null })) };
  }
  async function cadastrarApple(b) {
    const nome = String(b.nome || '').trim(), ip = String(b.ip || '').trim();
    if (!NOME_V.test(nome)) throw erro(400, 'Dê um nome ao aparelho');
    if (!/^[\d.]{7,15}$/.test(ip)) throw erro(400, 'Endereço inválido');
    const x = (await procurarApple({ ips: [ip], ms: 1200 }))[0];
    if (!x) throw erro(502, 'Nenhuma Apple TV respondeu nesse endereço. Ela está ligada e na rede de casa?');
    if (Object.values(fichas).some((f) => f.metodo === 'apple' && f.serie === x.serie)) throw erro(409, 'Essa Apple TV já está no controle');
    const id = crypto.randomBytes(8).toString('hex');
    fichas[id] = { nome, metodo: 'apple', ip: x.ip, porta: x.porta, serie: x.serie, modelo: x.modelo, local: String(b.local || '').slice(0, 60), pareadoEm: null, criadoEm: new Date().toISOString() };
    banco.gravar(); mudou(id);
    return publico(id);
  }

  async function iniciarPareamento(id) {
    const f = exigir(id);
    if (f.apple) {
      pareamentos.get(id)?.p.fechar();
      const x = await lugarApple(id), p = new PareamentoApple(x.ip, 'Calivix');
      try { await p.iniciar(); } catch (e) { p.fechar(); throw erro(e.status || 502, `${f.nome}: ${e.message}`); }
      pareamentos.set(id, { p, em: Date.now(), apple: true }); mudou(id);
      // a Apple TV desiste sozinha em uns 35 segundos: o código some da tela dela
      p.c.once('fechou', () => { if (pareamentos.get(id)?.p === p) { pareamentos.delete(id); mudou(id); } });
      return { ok: true, mensagem: `Digite os 4 números que apareceram na tela de ${f.nome}`, digitos: 4 };
    }
    if (f.ir) throw erro(400, 'Aparelhos por infravermelho não precisam de pareamento');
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
    if (pa.apple) {
      if (String(codigo || '').replace(/\D/g, '').length !== 4) throw erro(400, 'Digite os 4 números que aparecem na tela da Apple TV');
      pareamentos.delete(id); // cada código vale uma tentativa: errou, começa de novo
      try { fichas[id].chaveApple = await pa.p.confirmar(codigo); } catch (e) { mudou(id); throw erro(400, e.message); }
      fichas[id].pareadoEm = new Date().toISOString();
      banco.gravar(); fecharConexao(id); mudou(id);
      return publico(id);
    }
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
    if (b.metodo === 'ir') return cadastrarIr(b);
    if (b.metodo === 'apple') return cadastrarApple(b);
    const nome = String(b.nome || '').trim();
    if (!NOME_V.test(nome)) throw erro(400, 'Dê um nome ao aparelho');
    const ip = String(b.ip || '').trim();
    if (!/^[\w.:-]{3,100}$/.test(ip)) throw erro(400, 'Endereço inválido');
    const id = crypto.randomBytes(8).toString('hex');
    fichas[id] = { nome, ip, tailnetIp: String(b.tailnetIp || '').trim() || undefined, local: String(b.local || '').slice(0, 60), metodo: 'v2', pareadoEm: null, criadoEm: new Date().toISOString() };
    banco.gravar(); mudou(id);
    return publico(id);
  }
  // 2.0.47: o ícone do aparelho na escolha do controle, como os de "Meus botões": cor, símbolo e figura (com o ajuste)
  function visualDe(v) {
    if (!v || typeof v !== 'object') return undefined;
    const r = {};
    if (/^#[0-9a-f]{6}$/i.test(String(v.cor || '')) || v.cor === 'destaque') r.cor = String(v.cor);
    const sim = String(v.simbolo || '').trim().slice(0, 8);
    if (sim && !/[<>]/.test(sim)) r.simbolo = sim;
    if (/^[0-9a-f]{16}$/.test(String(v.figura || ''))) {
      r.figura = String(v.figura);
      if (v.encaixe === 'inteira') r.encaixe = 'inteira';
      if (/^[0-9a-f]{16}$/.test(String(v.figuraOrig || ''))) {
        const aj = v.ajuste || {}, n = (x, a, z) => (Number.isFinite(+x) ? Math.max(a, Math.min(z, +x)) : 0);
        r.figuraOrig = String(v.figuraOrig); r.ajuste = { z: n(aj.z, 0.01, 10) || 1, x: n(aj.x, -10, 10), y: n(aj.y, -10, 10) };
      }
    }
    return Object.keys(r).length ? r : undefined;
  }
  function alterar(id, b) {
    exigir(id);
    const f = (fichas[id] ||= {});
    if (b.visual !== undefined) f.visual = visualDe(b.visual);
    if (b.metodo !== undefined) { if (exigir(id).apple) throw erro(400, 'A Apple TV tem um método só'); if (!['v2', 'adb'].includes(b.metodo)) throw erro(400, 'Método inválido'); if (b.metodo === 'adb' && !db.tvs[id]) throw erro(400, 'Só as TVs do Calivix têm ADB'); f.metodo = b.metodo; fecharConexao(id); }
    if (b.layout !== undefined) { if (f.metodo !== 'ir' || !LAYOUTS.includes(b.layout)) throw erro(400, 'Modelo de controle inválido'); f.layout = b.layout; }
    if (b.oculto !== undefined) f.oculto = !!b.oculto || undefined; // "Esquecer": some da lista do controle (dá para mostrar de novo)
    if (b.nome !== undefined) { // apelido no controle; numa TV do Calivix, nome vazio volta ao nome da TV
      const nome = String(b.nome).trim();
      if (!nome && db.tvs[id]) delete f.nome;
      else if (!NOME_V.test(nome)) throw erro(400, 'Nome inválido: use até 60 letras, números, espaços, ponto, hífen ou parênteses');
      else f.nome = nome;
    }
    if (!db.tvs[id]) {
      if (b.ip !== undefined) { f.ip = String(b.ip).trim(); f.hostV2 = null; emissores.get(id)?.fechar(); emissores.delete(id); }
    }
    banco.gravar(); mudou(id); return publico(id);
  }
  function remover(id) {
    exigir(id); fecharConexao(id);
    aprendendo.get(id)?.cancelar(); emissores.get(id)?.fechar(); emissores.delete(id);
    delete fichas[id]; // uma TV do Calivix continua na lista (sem pareamento); um aparelho só do controle some
    banco.gravar(); mudou(id); return { ok: true };
  }

  const situacao = () => ({ aparelhos: lista(), teclas: Object.keys(TECLAS), atalhos: ATALHOS });

  // Rotas: registra em /api/controle/... no roteador do servidor.
  function rotas(rota, corpo) {
    rota('GET', '/api/controle', () => situacao());
    rota('POST', '/api/controle/ir/procurar', async (req) => procurarIr(await corpo(req)));
    rota('POST', '/api/controle/apple/procurar', async (req) => procurarAppleTv(await corpo(req)));
    rota('GET', '/api/controle/tuya', () => situacaoTuya());
    rota('PUT', '/api/controle/tuya', async (req) => guardarTuya(await corpo(req)));
    rota('POST', '/api/controle', async (req) => {
      const b = await corpo(req), a = await cadastrar(b);
      const v = visualDe(b.visual); // 2.0.47: o ícone escolhido já ao adicionar
      if (v && a?.id && fichas[a.id]) { fichas[a.id].visual = v; banco.gravar(); mudou(a.id); return publico(a.id); }
      return a;
    });
    rota('GET', '/api/controle/:id', (req, s, { id }) => publico(exigir(id).id));
    // Só leitura: os sinais infravermelho ensinados (Broadlink em hexadecimal, Tuya/Geonav em base64), para outro
    // app da casa (o Feixe) importar o aparelho sem ensinar as teclas de novo. Exige sessão, como as demais.
    rota('GET', '/api/controle/:id/codigos', (req, s, { id }) => {
      exigir(id);
      const f = fichas[id];
      if (f?.metodo !== 'ir') throw erro(404, 'Aparelho sem infravermelho');
      return { codigos: { ...(f.codigos || {}) } };
    });
    rota('PATCH', '/api/controle/:id', async (req, s, { id }) => alterar(id, await corpo(req)));
    rota('DELETE', '/api/controle/:id', (req, s, { id }) => remover(id));
    rota('POST', '/api/controle/:id/conectar', async (req, s, { id }) => { await conexao(id); return publico(id); });
    rota('POST', '/api/controle/:id/parear', async (req, s, { id }) => iniciarPareamento(id));
    rota('POST', '/api/controle/:id/codigo', async (req, s, { id }) => confirmarPareamento(id, (await corpo(req)).codigo));
    rota('POST', '/api/controle/:id/tecla', async (req, s, { id }) => { const b = await corpo(req); return tecla(id, String(b.tecla || ''), b.acao); });
    rota('POST', '/api/controle/:id/app', async (req, s, { id }) => abrir(id, (await corpo(req)).app));
    rota('POST', '/api/controle/:id/texto', async (req, s, { id }) => texto(id, (await corpo(req)).texto));
    rota('POST', '/api/controle/:id/mouse', async (req, s, { id }) => mouse(id, await corpo(req)));
    rota('POST', '/api/controle/:id/aprender', async (req, s, { id }) => aprenderIr(id, String((await corpo(req)).tecla || '')));
    rota('DELETE', '/api/controle/:id/aprender', (req, s, { id }) => esquecerTecla(id, null)); // cancela o aprender
    rota('DELETE', '/api/controle/:id/teclas/:tecla', (req, s, { id, tecla }) => esquecerTecla(id, tecla));
    rota('POST', '/api/controle/:id/codigos-prontos', async (req, s, { id }) => usarCodigosProntos(id, await corpo(req)));
    rota('PUT', '/api/controle/:id/rotulos/:tecla', async (req, s, { id, tecla }) => rotularTecla(id, tecla, await corpo(req)));
  }

  return { rotas, lista, tecla, abrir, texto, mouse, publico, situacao, candidatos, tela };
}
