// Câmeras que não estão ligadas no USB deste servidor: as que outros aplicativos compartilham (neste servidor ou em
// outro) e as câmeras de rede (RTSP/ONVIF). Uma câmera USB só pode ser aberta por um programa de cada vez; em vez de
// disputá-la, o Calivix assiste à transmissão de quem já a abriu. O formato é aberto: docs/cameras-compartilhadas.md.
import fs from 'node:fs';
import net from 'node:net';
import dns from 'node:dns/promises';
import path from 'node:path';
import crypto from 'node:crypto';
import { rtspPeloOnvif, medirRtsp } from './rede-onvif.js';

const falha = (mensagem, status) => Object.assign(new Error(mensagem), { status });
const ANUNCIO = '/.well-known/shared-cameras';
const ID = /^[\w-]{1,64}$/;
const texto = (v, n = 60) => String(v ?? '').replace(/[\x00-\x1f]/g, ' ').trim().slice(0, n);
const sha = (s) => crypto.createHash('sha1').update(s).digest('hex').slice(0, 10);
// O servidor do Calivix fica numa rede própria do Docker; o transmissor, na do computador.
const LOCAL = process.env.SERVIDOR_LOCAL || 'host.docker.internal';

// Roda no contêiner do go2rtc, na vaga da câmera: recebe o vídeo como ele é (MP4 contínuo por uma conexão TCP, que
// reenvia o que se perde, ou RTSP por TCP) e entrega ao go2rtc sem comprimir de novo.
// Uso: node camera.mjs <id> <copia | altura:kbps:crf> <som 1|0> <saída rtsp>
export const SCRIPT_CAMERA = `// Gerado pelo Calivix: câmera de outro aplicativo ou da rede para a vaga do go2rtc, sem comprimir de novo.
import fs from 'node:fs';
import { spawn } from 'node:child_process';
const [id, modo, som, saida] = process.argv.slice(2);
const PASTA = process.env.PASTA_CAMERAS || '/config';
let ff = null, acabou = false, ultimo = Date.now();
const sair = (m, c = 1) => { if (acabou) return; acabou = true; if (m) console.error('Câmera: ' + m); try { ff?.kill('SIGTERM'); } catch {} process.exit(c); };
for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => sair('', 0));
let origem;
try { origem = JSON.parse(fs.readFileSync(PASTA + '/cameras.json', 'utf8'))[id]; } catch {}
if (!origem) sair('não está mais cadastrada');
function ligar(entrada, opus) {
  const a = ['-hide_banner', '-loglevel', 'error', '-fflags', 'nobuffer', '-flags', 'low_delay', ...entrada, '-map', '0:v:0'];
  if (som === '1') a.push('-map', '0:a:0?');
  if (modo === 'copia') a.push('-c:v', 'copy');
  else {
    const [alt, kb, crf] = modo.split(':');
    a.push('-vf', "scale=-2:'min(" + alt + ",ih)':flags=bicubic", '-fps_mode', 'passthrough', '-c:v', 'libx264', '-preset', 'superfast', '-tune', 'zerolatency', '-profile:v', 'high', '-pix_fmt', 'yuv420p', '-g', '15', '-bf', '0', '-crf', crf, '-maxrate', kb + 'k', '-bufsize', kb + 'k');
  }
  if (som === '1') a.push(...(opus ? ['-c:a', 'copy'] : ['-c:a', 'libopus', '-b:a', '96k', '-ar', '48000', '-ac', '2', '-application', 'lowdelay']));
  a.push('-rtsp_transport', 'tcp', '-f', 'rtsp', saida);
  ff = spawn('ffmpeg', a, { stdio: ['pipe', 'ignore', 'pipe'] });
  ff.stdin.on('error', () => {});
  // o endereço da câmera pode ter a senha: não vai para os registros
  ff.stderr.on('data', (d) => process.stderr.write(String(d).replace(/\\/\\/[^@\\s/]*@/g, '//')));
  ff.on('error', () => sair('o ffmpeg não abriu'));
  ff.on('close', (c) => { ff = null; sair('', c || 1); });
}
// Caixas do MP4: tamanho da imagem (moov) e quadros por segundo de verdade (moof). O Calivix mostra na lista.
const dados = { w: 0, h: 0, fps: 0 };
let trilha = 1, quadros = 0, desde = 0;
const filhas = function* (b, i = 8, fim = b.length) { while (i + 8 <= fim) { const n = b.readUInt32BE(i); if (n < 8 || i + n > fim) return; yield [b.toString('latin1', i + 4, i + 8), b.subarray(i, i + n)]; i += n; } };
function lerMoov(b) {
  for (const [t, trak] of filhas(b)) if (t === 'trak') for (const [u, k] of filhas(trak)) if (u === 'tkhd') {
    const w = k.readUInt32BE(k.length - 8) >>> 16, h = k.readUInt32BE(k.length - 4) >>> 16;
    if (w && h) { dados.w = w; dados.h = h; trilha = k.readUInt32BE(k[8] === 1 ? 28 : 20); }
  }
}
function lerMoof(b) {
  for (const [t, traf] of filhas(b)) if (t === 'traf') {
    let minha = false;
    for (const [u, k] of filhas(traf)) { if (u === 'tfhd') minha = k.readUInt32BE(12) === trilha; if (u === 'trun' && minha) quadros += k.readUInt32BE(12); }
  }
  desde ||= Date.now();
  const s = (Date.now() - desde) / 1000;
  if (s < 10) return;
  const fps = Math.round(quadros / s);
  if (Math.abs(fps - dados.fps) > 1) { dados.fps = fps; try { fs.mkdirSync(PASTA + '/medidas', { recursive: true }); fs.writeFileSync(PASTA + '/medidas/' + id + '.json', JSON.stringify(dados)); } catch {} }
  quadros = 0; desde = Date.now();
}
if (origem.rtsp) ligar(['-probesize', '1000000', '-analyzeduration', '1000000', '-rtsp_transport', 'tcp', '-timeout', '10000000', '-i', origem.rtsp], false);
else {
  setInterval(() => { if (Date.now() - ultimo > 20000) sair('parou de mandar imagem'); }, 2000); // quem assiste reconecta
  let r;
  try { r = await fetch(origem.url + '/stream.mp4' + (som === '1' ? '?audio=1' : ''), { headers: { authorization: 'Bearer ' + origem.token }, redirect: 'error' }); }
  catch { sair('o aplicativo que a compartilha não respondeu'); }
  if (!r.ok || !/^video\\/mp4/.test(r.headers.get('content-type') || '')) sair('o aplicativo que a compartilha respondeu ' + r.status);
  let guardado = Buffer.alloc(0), caixa = null, falta = 0, espera = [];
  try {
    for await (const pedaco of r.body) {
      ultimo = Date.now();
      const b = Buffer.from(pedaco);
      if (ff) { if (!ff.stdin.write(b)) await new Promise((ok) => { ff.stdin.once('drain', ok); }); } else espera.push(b);
      // só o moov e os moof são guardados; o resto (a imagem) passa direto
      let i = 0;
      while (i < b.length) {
        if (!caixa) {
          const k = Math.min(8 - guardado.length, b.length - i);
          guardado = Buffer.concat([guardado, b.subarray(i, i + k)]); i += k;
          if (guardado.length < 8) break;
          const n = guardado.readUInt32BE(0);
          caixa = guardado.toString('latin1', 4, 8); falta = n - 8;
          if (n < 8 || (/^moo[vf]$/.test(caixa) && n > 4e6)) sair('mandou um vídeo que não deu para ler');
        } else {
          const k = Math.min(falta, b.length - i);
          if (/^moo[vf]$/.test(caixa)) guardado = Buffer.concat([guardado, b.subarray(i, i + k)]);
          falta -= k; i += k;
        }
        if (caixa && !falta) {
          if (caixa === 'moof') lerMoof(guardado);
          if (caixa === 'moov') {
            lerMoov(guardado);
            ligar(['-probesize', '500000', '-analyzeduration', '300000', '-f', 'mp4', '-i', 'pipe:0'], guardado.includes('Opus'));
            for (const e of espera) ff.stdin.write(e);
            espera = [];
          }
          caixa = null; guardado = Buffer.alloc(0);
        }
      }
    }
  } catch {}
  sair('a transmissão terminou');
}
`;

// Rede de casa, Tailnet e o próprio servidor (sem 169.254, que em nuvens guarda dados do servidor)
const particular = (ip) => /^(10\.|127\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.)/.test(ip.replace(/^::ffff:/i, '')) || /^(::1$|f[cd])/i.test(ip);
async function ehParticular(host) {
  if (host === LOCAL) return true;
  try { const l = await dns.lookup(host.replace(/^\[|\]$/g, ''), { all: true }); return l.length > 0 && l.every((e) => particular(e.address)); }
  catch { throw falha('Não achei esse servidor. Confira o endereço.', 502); }
}
async function emParalelo(itens, n, fn) {
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(n, itens.length) }, async () => { while (i < itens.length) await fn(itens[i++]); }));
}
const aberta = (host, porta) => new Promise((ok) => {
  const s = net.connect({ host, port: porta });
  const fim = (v) => { s.destroy(); ok(v); };
  s.setTimeout(800, () => fim(false)).on('connect', () => fim(true)).on('error', () => fim(false));
});

export function criarCameras({ dir, aoMudar = () => {}, portasProprias = [], faixa = [1024, 9999] }) {
  const arqDados = path.join(dir, 'cameras-origens.json'); // acessos e câmeras de rede (com senha: só o servidor lê)
  const arqCameras = path.join(dir, 'cameras.json'); // o que o script da vaga precisa
  const lerJson = (a) => { try { return JSON.parse(fs.readFileSync(a, 'utf8')); } catch { return null; } };
  const gravarJson = (a, v) => { fs.writeFileSync(a + '.novo', JSON.stringify(v), { mode: 0o600 }); fs.renameSync(a + '.novo', a); };
  const D = { eu: crypto.randomUUID(), conexoes: [], rede: [], ...(lerJson(arqDados) || {}) };
  fs.writeFileSync(path.join(dir, 'camera.mjs'), SCRIPT_CAMERA);
  // ligação antiga, só com o OmniView (2.0.62 e 2.0.63)
  for (const a of ['omniview.json', 'omniview-cameras.json', 'omniview.mjs']) fs.rmSync(path.join(dir, a), { force: true });

  const idFonte = (c, cam) => sha(`camera:${c.id}:${cam}`);
  const noRele = (u) => u.replace(`//${LOCAL}`, '//127.0.0.1');
  let ultimoMapa = '';
  function gravar() {
    gravarJson(arqDados, D);
    const mapa = {};
    for (const c of D.conexoes) if (c.token) for (const k of c.cameras || []) mapa[idFonte(c, k.id)] = { url: `${noRele(c.base)}${c.api}/cameras/${k.id}`, token: c.token };
    for (const r of D.rede) mapa[r.id] = { rtsp: r.url };
    const t = JSON.stringify(mapa);
    if (t !== ultimoMapa) { ultimoMapa = t; gravarJson(arqCameras, mapa); }
  }
  gravar();

  async function pedir(c, caminho, op = {}) {
    let r;
    try {
      r = await fetch(c.base + c.api + caminho, {
        method: op.method || 'GET', body: op.corpo ? JSON.stringify(op.corpo) : undefined, redirect: 'error', signal: AbortSignal.timeout(op.espera || 6000),
        headers: { ...(op.corpo ? { 'content-type': 'application/json' } : {}), ...(op.chave ? { authorization: 'Bearer ' + op.chave } : {}) },
      });
    } catch { throw falha(`${c.app} não respondeu.`, 502); }
    if (!r.ok) {
      const j = await r.json().catch(() => ({}));
      throw Object.assign(falha(texto(j.error, 200) || `${c.app} respondeu ${r.status}.`, [404, 429].includes(r.status) ? r.status : 502), { origem: r.status });
    }
    return r;
  }

  // ---------- procurar aplicativos que compartilham câmeras ----------
  async function anuncio(base, seguir = true) {
    let j;
    try {
      const r = await fetch(base + ANUNCIO, { redirect: 'error', signal: AbortSignal.timeout(2500) });
      if (!r.ok || !/json/.test(r.headers.get('content-type') || '')) { r.body?.cancel().catch(() => {}); return null; }
      const partes = []; let n = 0;
      for await (const p of r.body) { n += p.length; if (n > 8192) return null; partes.push(p); }
      j = JSON.parse(Buffer.concat(partes).toString());
    } catch { return null; }
    if (j?.format !== 'shared-cameras' || j.version !== 1 || !ID.test(j.id || '')) return null;
    if (j.at) {
      if (!seguir) return null;
      try {
        const u = new URL(j.at);
        if (!/^https?:$/.test(u.protocol) || !(await ehParticular(u.hostname))) return null;
        const a = await anuncio(u.origin, false);
        return a?.id === j.id ? a : null;
      } catch { return null; }
    }
    if (!/^\/[\w./-]{0,100}$/.test(j.api || '') || j.api.includes('..')) return null;
    return { id: j.id, app: texto(j.app) || 'Aplicativo', servidor: texto(j.server), base, api: j.api.replace(/\/+$/, '') };
  }

  const achados = new Map(); // id -> último anúncio visto
  const buscas = new Map(); // endereço -> { em, p }
  async function procurarEm(endereco) {
    let t = String(endereco || '').trim(), achou = [];
    if (t && !/^https?:\/\//i.test(t)) t = 'http://' + t;
    let u = null;
    try { u = t ? new URL(t) : null; } catch { throw falha('Escreva o endereço do servidor, por exemplo 192.168.0.10', 400); }
    const comPorta = u && (/^https?:\/\/[^/?#]*:\d+(?:[/?#]|$)/i.test(t) || u.protocol === 'https:');
    const host = !u || /^(localhost|127\.0\.0\.1|\[::1\])$/.test(u.hostname) ? LOCAL : u.hostname;
    if (comPorta) {
      const porta = u.port || (u.protocol === 'https:' ? '443' : '80');
      const a = await anuncio(`${u.protocol}//${host}:${porta}`);
      if (a) achou = [a];
    } else {
      if (!(await ehParticular(host))) throw falha('Fora da sua rede, escreva também a porta do aplicativo, por exemplo https://endereco:8788', 400);
      const portas = [80, 443];
      for (let p = faixa[0]; p <= faixa[1]; p++) if (!(host === LOCAL && portasProprias.includes(p))) portas.push(p);
      const abertas = [];
      await emParalelo(portas, 500, async (p) => { if (await aberta(host, p)) abertas.push(p); });
      await emParalelo(abertas.sort((a, b) => a - b), 24, async (p) => { const a = await anuncio(`http://${host}:${p}`); if (a && !achou.some((v) => v.id === a.id)) achou.push(a); });
    }
    for (const a of achou) achados.set(a.id, a);
    return achou;
  }
  /** Sem endereço: os aplicativos deste servidor (a resposta vale por 1 minuto). */
  async function procurar({ endereco } = {}) {
    const k = String(endereco || '').trim();
    let b = buscas.get(k);
    if (!b || Date.now() - b.em > 60000) {
      for (const [q, v] of buscas) if (Date.now() - v.em > 60000) buscas.delete(q);
      b = { em: Date.now(), p: procurarEm(k) };
      buscas.set(k, b);
      b.p.then((l) => { if (k && !l.length) buscas.delete(k); }, () => buscas.delete(k));
    }
    return { aplicativos: (await b.p).map((a) => ({ id: a.id, app: a.app, servidor: a.servidor, estado: D.conexoes.find((c) => c.id === a.id)?.estado || null })) };
  }

  // ---------- acesso ----------
  async function conectar({ id } = {}) {
    const a = achados.get(String(id || ''));
    const c = a || D.conexoes.find((v) => v.id === id);
    if (!c) throw falha('Procure o aplicativo de novo.', 404);
    const atual = D.conexoes.find((v) => v.id === c.id);
    if (atual?.estado === 'ligada') return situacao();
    const j = await (await pedir(c, '/requests', { method: 'POST', corpo: { client: 'Calivix', device: process.env.NOME_SERVIDOR || 'servidor', id: D.eu } })).json();
    if (!ID.test(j.request || '') || !chaveBoa(j.secret) || !/^\d{4}$/.test(j.code || '')) throw falha(`${c.app} respondeu de um jeito que o Calivix não entende.`, 502);
    const nova = { id: c.id, app: c.app, servidor: c.servidor, base: c.base, api: c.api, estado: 'pendente', cameras: [], erro: '', pedido: { id: j.request, chave: j.secret, codigo: j.code, ate: Date.now() + Math.min(3600, Math.max(30, Number(j.expires) || 600)) * 1000 } };
    D.conexoes = [...D.conexoes.filter((v) => v.id !== c.id), nova];
    gravar(); vigiar();
    return situacao();
  }
  const chaveBoa = (t) => typeof t === 'string' && /^[\x21-\x7e]{16,1024}$/.test(t);

  async function conferirPedido(c) {
    const p = c.pedido;
    const acabou = (estado, erro) => { c.estado = estado; c.erro = erro; delete c.pedido; gravar(); aoMudar(); };
    if (Date.now() > p.ate) return acabou('vencida', 'O pedido venceu sem resposta.');
    let j;
    try { j = await (await pedir(c, `/requests/${p.id}`, { chave: p.chave })).json(); }
    catch (e) { if ([401, 404].includes(e.origem) && c.pedido === p) acabou('vencida', 'O pedido não vale mais. Peça de novo.'); return; }
    if (c.pedido !== p || !D.conexoes.includes(c)) return; // refeito ou cancelado enquanto respondia
    if (j.status === 'denied') return acabou('recusada', `${c.app} recusou o pedido.`);
    if (j.status === 'expired') return acabou('vencida', 'O pedido venceu sem resposta.');
    if (j.status !== 'approved' || !chaveBoa(j.token)) return;
    c.token = j.token;
    acabou('ligada', '');
    await atualizar(c);
    aoMudar();
  }
  let vigia = null, conferindo = false;
  function vigiar() {
    if (vigia || !D.conexoes.some((c) => c.pedido)) return;
    vigia = setInterval(async () => {
      if (conferindo) return;
      conferindo = true;
      try { await Promise.all(D.conexoes.filter((c) => c.pedido).map((c) => conferirPedido(c).catch(() => {}))); } finally { conferindo = false; }
      if (!D.conexoes.some((c) => c.pedido)) { clearInterval(vigia); vigia = null; }
    }, 3000);
    vigia.unref();
  }
  vigiar();

  const lidas = new Map(); // id da conexão -> { em, p }
  async function atualizar(c) {
    const token = c.token;
    const antes = JSON.stringify([c.estado, c.cameras, c.erro, c.servidor]);
    try {
      const j = await (await pedir(c, '/cameras', { chave: token })).json();
      if (c.token !== token) return;
      if (!Array.isArray(j.cameras)) throw falha(`${c.app} respondeu de um jeito que o Calivix não entende.`, 502);
      const num = (v, m) => (Number(v) > 0 && Number(v) <= m ? Math.round(Number(v)) : 0);
      c.servidor = texto(j.server) || c.servidor;
      c.cameras = j.cameras.filter((k) => ID.test(k?.id || '')).slice(0, 64).map((k) => ({
        id: k.id, nome: texto(k.name) || 'Câmera', codec: k.codec === 'h265' ? 'h265' : 'h264', som: !!k.audio, w: num(k.width, 16384), h: num(k.height, 16384), fps: num(k.fps, 480),
        ...(typeof k.usb === 'string' && k.usb.length < 200 ? { usb: k.usb } : {}),
      }));
      c.erro = '';
    } catch (e) {
      if (c.token !== token) return;
      // sem resposta (servidor reiniciando): valem as câmeras da última vez; acesso removido lá: nenhuma
      c.erro = e.message;
      if (e.origem === 401) { c.estado = 'removida'; c.erro = `O acesso foi removido em ${c.app}. Peça de novo.`; c.cameras = []; delete c.token; }
    }
    if (D.conexoes.includes(c) && JSON.stringify([c.estado, c.cameras, c.erro, c.servidor]) !== antes) gravar();
  }

  /** Câmeras para a lista do No Ar. Renova por trás a cada 15 s; só a primeira leitura espera a resposta. */
  async function fontes() {
    await Promise.all(D.conexoes.filter((c) => c.token).map(async (c) => {
      let l = lidas.get(c.id);
      const primeira = !l;
      if (!l || (!l.p && Date.now() - l.em > 15000)) {
        l = { em: Date.now(), p: null };
        l.p = atualizar(c).finally(() => { l.p = null; l.em = Date.now(); });
        lidas.set(c.id, l);
      }
      if (primeira || !c.cameras.length) await l.p;
    }));
    const res = [];
    for (const c of D.conexoes) if (c.token) for (const k of c.cameras) {
      const id = idFonte(c, k.id), m = lerJson(path.join(dir, 'medidas', id + '.json'));
      // há câmera que anuncia um tamanho falso (128x96) numa imagem de 720 linhas: melhor não mostrar
      const certo = m?.w >= 160, w = k.w || (certo && m.w), h = k.h || (certo && m.h);
      res.push({
        id, cam: { conexao: c.id, id: k.id }, disp: null, nomeOriginal: k.nome, fabricante: c.app, origem: c.app, codec: k.codec, usb: k.usb || null,
        som: k.som ? { cartao: -1 } : null, formatos: [], // 1088: a altura interna do H.265 em Full HD (a imagem é 1080)
        medida: w && h ? { w, h: h === 1088 ? 1080 : h, fps: k.fps || m?.fps || 30 } : null,
      });
    }
    for (const r of D.rede) res.push({
      id: r.id, cam: { rede: true }, disp: null, nomeOriginal: r.nome, fabricante: '', origem: 'Câmera de rede', codec: r.codec, converter: !!r.converter,
      som: r.som ? { cartao: -1 } : null, formatos: [], medida: r.w && r.h ? { w: r.w, h: r.h === 1088 ? 1080 : r.h, fps: r.fps || 30 } : null,
    });
    return res;
  }

  function desconectar(id) {
    const c = D.conexoes.find((v) => v.id === id);
    if (!c) throw falha('Essa conexão não existe mais.', 404);
    if (c.token) pedir(c, '/access', { method: 'DELETE', chave: c.token }).catch(() => {});
    D.conexoes = D.conexoes.filter((v) => v !== c);
    lidas.delete(id); gravar();
    return situacao();
  }

  // ---------- câmeras de rede ----------
  async function adicionarRede(b) {
    let t = String(b.endereco || '').trim();
    const usuario = String(b.usuario || ''), senha = String(b.senha || '');
    if (!t) throw falha('Escreva o endereço da câmera.', 400);
    let u;
    try {
      if (/^rtsps?:\/\//i.test(t)) u = new URL(t);
      else {
        const h = new URL(/^https?:\/\//i.test(t) ? t : 'http://' + t);
        u = new URL(await rtspPeloOnvif(h.hostname, Number(h.port) || 0, usuario, senha));
      }
    } catch (e) { throw e.status ? e : falha('Escreva o endereço da câmera, por exemplo 192.168.0.20 ou rtsp://…', 400); }
    if (usuario) { u.username = encodeURIComponent(usuario); u.password = encodeURIComponent(senha); }
    if (D.rede.some((r) => r.url === u.href)) throw falha('Essa câmera já está no No Ar.', 409);
    if (D.rede.length >= 16) throw falha('Limite de 16 câmeras de rede.', 409);
    const m = await medirRtsp(u.href);
    const r = { id: sha('rede:' + crypto.randomUUID()), nome: texto(b.nome) || 'Câmera ' + u.hostname, url: u.href, ...m };
    D.rede.push(r);
    gravar();
    return { ...situacao(), nova: r.id };
  }
  function removerRede(id) {
    if (!D.rede.some((r) => r.id === id)) throw falha('Essa câmera não está mais no No Ar.', 404);
    D.rede = D.rede.filter((r) => r.id !== id);
    gravar();
    return situacao();
  }

  const situacao = () => ({
    conexoes: D.conexoes.map((c) => ({ id: c.id, app: c.app, servidor: c.servidor || '', estado: c.estado, cameras: (c.cameras || []).length, erro: c.erro || '', codigo: c.pedido?.codigo || null })),
    rede: D.rede.map((r) => ({ id: r.id, nome: r.nome, endereco: new URL(r.url).hostname })),
  });

  // miniatura: um quadro direto de quem compartilha (sem ligar a transmissão no Calivix)
  async function quadro(f) {
    const c = D.conexoes.find((v) => v.id === f.cam.conexao);
    if (!c?.token) throw falha('A câmera não está mais compartilhada.', 404);
    return Buffer.from(await (await pedir(c, `/cameras/${f.cam.id}/frame.jpg`, { chave: c.token, espera: 12000 })).arrayBuffer());
  }

  return { fontes, situacao, procurar, conectar, desconectar, adicionarRede, removerRede, quadro };
}
