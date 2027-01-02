// Câmeras do OmniView no No Ar. Uma câmera USB só pode ser aberta por um programa de cada vez; em vez de disputá-la,
// o Calivix assiste à transmissão que o OmniView já tem dela (vale também para as câmeras de rede e as webcams de
// outros computadores cadastradas lá). O acesso é o mesmo do OmniView Elo: o administrador escolhe as câmeras e
// passa um código; a sessão só vê essas câmeras ao vivo e pode ser desligada por lá a qualquer hora.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const falha = (mensagem, status) => Object.assign(new Error(mensagem), { status });

// Roda no contêiner do go2rtc, na vaga da câmera: recebe o vídeo do OmniView como ele é (MP4 contínuo por uma
// conexão TCP, que reenvia o que se perde) e entrega ao go2rtc sem comprimir de novo.
// Uso: node omniview.mjs <câmera> <copia | altura:kbps:crf> <som 1|0> <saída rtsp>
export const SCRIPT_OMNIVIEW = `// Gerado pelo Calivix: câmera do OmniView para a vaga do go2rtc, sem comprimir de novo.
import fs from 'node:fs';
import { spawn } from 'node:child_process';
const [cam, modo, som, saida] = process.argv.slice(2);
const sair = (m, c = 1) => { if (m) console.error('OmniView: ' + m); try { ff?.kill('SIGTERM'); } catch {} process.exit(c); };
let ff = null, ultimo = Date.now(), dados = { w: 0, h: 0, fps: 0 }, quadros = 0, desde = 0;
let acesso;
try { acesso = JSON.parse(fs.readFileSync('/config/omniview.json', 'utf8')); } catch { sair('acesso não configurado'); }
const end = new URL(acesso.url.replace(/^http/, 'ws') + '/api/go2rtc/ws');
end.searchParams.set('src', cam);
const ws = new WebSocket(end, { headers: { authorization: 'Bearer ' + acesso.token } });
ws.binaryType = 'arraybuffer';
ws.onopen = () => ws.send(JSON.stringify({ type: 'mse', value: 'hvc1.1.6.L153.B0,avc1.640029' + (som === '1' ? ',opus,mp4a.40.2,flac' : '') }));
ws.onerror = (e) => sair('sem conexão (' + (e.message || 'recusada') + ')');
ws.onclose = () => sair('a transmissão terminou');
function ligar(formatos) {
  const a = ['-hide_banner', '-loglevel', 'error', '-fflags', 'nobuffer', '-flags', 'low_delay', '-probesize', '500000', '-analyzeduration', '300000', '-f', 'mp4', '-i', 'pipe:0', '-map', '0:v:0'];
  if (som === '1') a.push('-map', '0:a:0?');
  if (modo === 'copia') a.push('-c:v', 'copy');
  else {
    const [alt, kb, crf] = modo.split(':');
    a.push('-vf', "scale=-2:'min(" + alt + ",ih)':flags=bicubic", '-fps_mode', 'passthrough', '-c:v', 'libx264', '-preset', 'superfast', '-tune', 'zerolatency', '-profile:v', 'high', '-pix_fmt', 'yuv420p', '-g', '15', '-bf', '0', '-crf', crf, '-maxrate', kb + 'k', '-bufsize', kb + 'k');
  }
  if (som === '1') a.push(...(/opus/.test(formatos) ? ['-c:a', 'copy'] : ['-c:a', 'libopus', '-b:a', '96k', '-ar', '48000', '-ac', '2', '-application', 'lowdelay']));
  a.push('-rtsp_transport', 'tcp', '-f', 'rtsp', saida);
  ff = spawn('ffmpeg', a, { stdio: ['pipe', 'ignore', 'inherit'] });
  ff.stdin.on('error', () => {});
  ff.on('exit', (c) => { ff = null; sair('', c || 1); });
}
// resolução (cabeçalho do MP4) e quadros por segundo de verdade: o Calivix mostra na lista
function medir(b) {
  let i = b.indexOf('tkhd');
  if (i > 3 && !dados.w) {
    for (; i > 3; i = b.indexOf('tkhd', i + 4)) {
      const fim = i - 4 + b.readUInt32BE(i - 4);
      if (fim > b.length) break;
      const w = b.readUInt32BE(fim - 8) >>> 16, h = b.readUInt32BE(fim - 4) >>> 16;
      if (w && h) { dados.w = w; dados.h = h; break; }
    }
  }
  const t = b.subarray(0, 200).indexOf('tfhd');
  if (t > 0 && b.readUInt32BE(t + 8) === 1) {
    quadros++;
    desde ||= Date.now();
    const s = (Date.now() - desde) / 1000;
    if (s >= 10) {
      const fps = Math.round(quadros / s);
      if (fps !== dados.fps) { dados.fps = fps; try { fs.mkdirSync('/config/omniview', { recursive: true }); fs.writeFileSync('/config/omniview/' + cam + '.json', JSON.stringify(dados)); } catch {} }
      quadros = 0; desde = Date.now();
    }
  }
}
ws.onmessage = (e) => {
  ultimo = Date.now();
  if (typeof e.data === 'string') {
    let j = {}; try { j = JSON.parse(e.data); } catch {}
    if (j.type === 'mse') ligar(j.value || '');
    else if (j.type === 'error') sair(j.value);
    return;
  }
  const b = Buffer.from(e.data);
  medir(b);
  if (ff) ff.stdin.write(b);
};
// 20 s sem nada: fecha (quem assiste reconecta)
setInterval(() => { if (Date.now() - ultimo > 20000) sair('a câmera parou de mandar imagem'); }, 2000);
for (const s of ['SIGTERM', 'SIGINT']) process.on(s, () => sair('', 0));
`;

export function criarOmniView({ dir }) {
  const arqAcesso = path.join(dir, 'omniview.json');
  const arqCameras = path.join(dir, 'omniview-cameras.json');
  const lerJson = (a) => { try { return JSON.parse(fs.readFileSync(a, 'utf8')); } catch { return null; } };
  let acesso = lerJson(arqAcesso);
  let cameras = lerJson(arqCameras) || [];
  let em = 0, erro = '', buscando = null;
  const arqScript = path.join(dir, 'omniview.mjs');
  fs.writeFileSync(arqScript, SCRIPT_OMNIVIEW);

  async function pedir(caminho, op = {}) {
    let r;
    try {
      r = await fetch((op.url || acesso.url) + caminho, {
        method: op.method || 'GET', body: op.corpo ? JSON.stringify(op.corpo) : undefined,
        headers: { ...(op.corpo ? { 'content-type': 'application/json' } : {}), ...(op.url ? {} : { authorization: 'Bearer ' + acesso.token }) },
        signal: AbortSignal.timeout(op.espera || 6000), redirect: 'error',
      });
    } catch { throw falha('O OmniView não respondeu nesse endereço.', 502); }
    if (!r.ok) {
      const j = await r.json().catch(() => ({}));
      throw falha(j.error || `O OmniView respondeu ${r.status}`, r.status === 401 ? 409 : r.status === 404 ? 404 : 502);
    }
    return r;
  }

  async function atualizar() {
    const usado = acesso;
    try {
      const l = await (await pedir('/api/cameras')).json();
      if (acesso !== usado) return;
      cameras = l.filter((c) => c.enabled && !c.privacy).map((c) => ({ cam: String(c.id), nome: String(c.name || 'Câmera'), som: !!c.audio, codec: c.codec || null, mini: /^\w+$/.test(c.streams?.sub || '') ? c.streams.sub : String(c.id) }));
      erro = '';
      fs.writeFileSync(arqCameras, JSON.stringify(cameras));
    } catch (e) {
      if (acesso !== usado) return;
      // sem resposta (servidor reiniciando): valem as câmeras da última vez; acesso removido lá: nenhuma
      erro = e.status === 409 ? 'O acesso do Calivix foi removido no OmniView. Conecte de novo com um código novo.' : e.message;
      if (e.status === 409) cameras = [];
    }
    em = Date.now();
  }

  // Câmeras liberadas para o Calivix. A lista se renova por trás a cada 15 s; só a primeira espera a resposta.
  async function fontes() {
    if (!acesso) return [];
    if (Date.now() - em > 15000) buscando ||= atualizar().finally(() => { buscando = null; });
    if (!em && buscando) await buscando;
    return cameras.filter((c) => /^\w+$/.test(c.cam)).map((c) => {
      const m = lerJson(path.join(dir, 'omniview', c.cam + '.json'));
      return {
        id: crypto.createHash('sha1').update('omniview:' + c.cam).digest('hex').slice(0, 10),
        omni: c.cam, disp: null, nomeOriginal: c.nome, fabricante: 'OmniView', codec: c.codec, mini: c.mini,
        som: c.som ? { cartao: -1 } : null, formatos: [], // 1088: a altura interna do H.265 em Full HD (a imagem é 1080)
        medida: m?.w && m?.h ? { ...m, h: m.h === 1088 ? 1080 : m.h } : null,
      };
    });
  }

  const situacao = () => (acesso ? { conectado: true, servidor: acesso.servidor, url: acesso.url, cameras: cameras.length, erro } : { conectado: false });

  async function conectar(b) {
    let url = String(b.url || '').trim().replace(/\/+$/, '');
    if (url && !/^https?:\/\//i.test(url)) url = 'http://' + url;
    let u;
    try { u = new URL(url); } catch { throw falha('Escreva o endereço do OmniView, por exemplo http://192.168.0.10:8788', 400); }
    if (!u.port && u.protocol === 'http:') u.port = '8788';
    const j = await (await pedir('/api/elo/entrar', { url: u.origin, method: 'POST', corpo: { codigo: String(b.codigo || ''), aparelho: 'Calivix (servidor)' }, espera: 10000 })).json();
    if (!j.token) throw falha('O OmniView não aceitou o código.', 409);
    acesso = { url: u.origin, token: j.token, servidor: j.servidor || 'OmniView' };
    fs.writeFileSync(arqAcesso, JSON.stringify(acesso), { mode: 0o600 });
    cameras = []; em = 0; erro = '';
    await fontes();
    return situacao();
  }

  function desconectar() {
    acesso = null; cameras = []; em = 0; erro = '';
    for (const a of [arqAcesso, arqCameras]) fs.rmSync(a, { force: true });
    return situacao();
  }

  // miniatura: um quadro pequeno, direto do OmniView (sem ligar a transmissão no Calivix)
  const quadro = async (cam) => Buffer.from(await (await pedir(`/api/go2rtc/frame.jpeg?src=${encodeURIComponent(cam)}`, { espera: 12000 })).arrayBuffer());

  return { fontes, situacao, conectar, desconectar, quadro };
}
