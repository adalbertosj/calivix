// Calivix Remote: o controle remoto virtual dos aparelhos Android TV / Google TV, comandado pelo servidor
// (funciona de casa e de fora, pela Tailnet). Cada aparelho tem a sua ficha em db.controle.aparelhos:
//   - as TVs do Calivix aparecem sozinhas (mesmo id da TV); dá para cadastrar outros só para o controle;
//   - método "v2" (Android TV Remote, o do app Google TV: pareamento por código e resposta na hora) ou
//     "adb" (input keyevent pela depuração, para aparelhos sem o serviço de controle; mais lento).
// As conexões ficam abertas enquanto alguém usa o controle e fecham sozinhas depois de 10 min parado.
import crypto from 'node:crypto';
import { credenciais } from './adb-tls.js';
import { Pareamento, ConexaoRemoto, novaChaveRemoto, TECLAS } from './remoto-v2.js';
import { sondarPorta } from './transporte-node.js';

const OCIOSO = 10 * 60000;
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
  { pacote: 'com.calivix.play', nome: 'Calivix Play' },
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
      apps: appsDe(tv), visto: tv?.visto || null,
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
    return { ...f, hostV2: undefined, conectado: !!(c?.v2?.pronta || c?.adb), estado: c?.estado || null, pareando: pareamentos.has(id) };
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
        if (f.metodo === 'adb') c.adb = await abrirAdb(id, f); else c.v2 = await abrirV2(id, f);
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
    try { c.v2?.fechar(); } catch {}
    try { c.adb?.fechar(); } catch {}
  }
  setInterval(() => { for (const [id, c] of conexoes) if (!c.abrindo && Date.now() - c.usado > OCIOSO) { fecharConexao(id); mudou(id); } }, 60000);
  setInterval(() => { for (const [id, p] of pareamentos) if (Date.now() - p.em > 5 * 60000) { p.p.fechar(); pareamentos.delete(id); mudou(id); } }, 30000);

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
      if (acao === 'soltar') return;
      const k = TECLAS[nome] ?? Number(nome);
      await c.adb.shell(`input keyevent ${acao === 'apertar' ? '--longpress ' : ''}${k}`, 10000);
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
  }

  return { rotas, lista, tecla, abrir, publico, situacao };
}
