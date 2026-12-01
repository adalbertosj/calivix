// Versões mais leves do vídeo (1080p/720p/480p) em HLS, geradas na hora pelo ffmpeg.
// A lista de segmentos é fixa (SEG segundos cada), então o player pula para qualquer ponto: ao pedir um
// segmento longe do que está sendo gerado, o ffmpeg recomeça dali. Usa a placa de vídeo (VAAPI) quando há.
import fs from 'node:fs';
import path from 'node:path';
import { spawn } from 'node:child_process';

export const SEG = 4;
export const QUALIDADES = {
  '1080': { altura: 1080, video: 6000, max: 8000 },
  '720': { altura: 720, video: 3000, max: 4000 },
  '480': { altura: 480, video: 1200, max: 1600 },
  // conexões bem fracas (hotspot do celular na estrada)
  '360': { altura: 360, video: 550, max: 750, audio: 96 },
};
const GPU = process.env.VAAPI_DEVICE || '/dev/dri/renderD128';
// Modos, do mais rápido ao mais garantido. Se um falhar logo de cara, o próximo é tentado.
const MODOS = ['gpu', 'gpu-cod', 'cpu'];
let modoInicial = fs.existsSync(GPU) ? 0 : 2;

export function playlist(duracao) {
  const n = Math.max(1, Math.ceil(duracao / SEG));
  const linhas = ['#EXTM3U', '#EXT-X-VERSION:3', `#EXT-X-TARGETDURATION:${SEG + 1}`, '#EXT-X-MEDIA-SEQUENCE:0', '#EXT-X-PLAYLIST-TYPE:VOD'];
  for (let i = 0; i < n; i++) {
    const d = i === n - 1 ? Math.max(0.5, duracao - SEG * i) : SEG;
    linhas.push(`#EXTINF:${d.toFixed(3)},`, `${i}.ts`);
  }
  linhas.push('#EXT-X-ENDLIST');
  return linhas.join('\n') + '\n';
}

const trabalhos = new Map(); // `${id}/${q}` -> { proc, inicio, dir, visto, modo }

function argumentos(arquivo, video, q, inicio, dir, modo) {
  const Q = QUALIDADES[q];
  const altura = Math.min(Q.altura, video.altura || Q.altura);
  const a = ['-hide_banner', '-loglevel', 'error', '-nostdin'];
  if (modo === 'gpu') a.push('-hwaccel', 'vaapi', '-hwaccel_device', GPU, '-hwaccel_output_format', 'vaapi');
  if (modo === 'gpu-cod') a.push('-vaapi_device', GPU);
  a.push('-ss', String(inicio * SEG), '-i', arquivo, '-map', '0:v:0', '-map', '0:a:0?', '-sn', '-dn');
  const chave = ['-force_key_frames', `expr:gte(t,n_forced*${SEG})`];
  if (modo === 'gpu') a.push('-vf', `scale_vaapi=w=-2:h=${altura}:format=nv12`, '-c:v', 'h264_vaapi');
  else if (modo === 'gpu-cod') a.push('-vf', `format=nv12,hwupload,scale_vaapi=w=-2:h=${altura}`, '-c:v', 'h264_vaapi');
  else a.push('-vf', `scale=-2:${altura}`, '-c:v', 'libx264', '-preset', 'veryfast', '-pix_fmt', 'yuv420p');
  a.push(...chave, '-b:v', `${Q.video}k`, '-maxrate', `${Q.max}k`, '-bufsize', `${Q.max * 2}k`,
    '-c:a', 'aac', '-ac', '2', '-b:a', `${Q.audio || 160}k`,
    '-output_ts_offset', String(inicio * SEG), '-muxdelay', '0',
    '-f', 'hls', '-hls_time', String(SEG), '-hls_playlist_type', 'event', '-hls_flags', 'temp_file+independent_segments',
    '-start_number', String(inicio), '-hls_segment_filename', path.join(dir, '%d.ts'), path.join(dir, 'ffmpeg.m3u8'));
  return a;
}

function iniciar(chave, arquivo, video, q, inicio, base, nivel = modoInicial) {
  parar(chave);
  const dir = path.join(base, chave.replace('/', '-') + '-' + Date.now());
  fs.mkdirSync(dir, { recursive: true });
  const modo = MODOS[nivel];
  const proc = spawn('ffmpeg', argumentos(arquivo, video, q, inicio, dir, modo), { stdio: ['ignore', 'ignore', 'pipe'] });
  const t = { proc, inicio, dir, visto: Date.now(), modo, nivel, erro: '', comecou: Date.now(), fim: false };
  proc.stderr.on('data', (d) => { t.erro = (t.erro + d).slice(-500); });
  proc.on('close', (c) => {
    t.fim = true;
    // falhou logo no começo sem gerar nada: tenta o modo seguinte (ex.: a placa não decodifica esse formato)
    if (c !== 0 && trabalhos.get(chave) === t && Date.now() - t.comecou < 8000 && !fs.existsSync(path.join(dir, `${inicio}.ts`)) && nivel < MODOS.length - 1) {
      console.log(`ffmpeg (${modo}) falhou: ${t.erro.trim().split('\n').pop()} — tentando ${MODOS[nivel + 1]}`);
      // sem placa de vídeo utilizável: os próximos vídeos já começam pelo processador
      if (nivel === 1 && modoInicial < 2 && /device|vaapi|hwupload/i.test(t.erro)) modoInicial = 2;
      iniciar(chave, arquivo, video, q, inicio, base, nivel + 1);
    }
  });
  trabalhos.set(chave, t);
  return t;
}

function parar(chave) {
  const t = trabalhos.get(chave);
  if (!t) return;
  trabalhos.delete(chave);
  try { t.proc.kill('SIGKILL'); } catch {}
  setTimeout(() => fs.rm(t.dir, { recursive: true, force: true }, () => {}), 2000);
}

const esperar = (ms) => new Promise((r) => setTimeout(r, ms));

// Devolve o caminho do segmento n pronto (espera o ffmpeg chegar nele) ou lança erro.
export async function segmento(video, arquivo, q, n, base) {
  if (!QUALIDADES[q]) throw Object.assign(new Error('Qualidade desconhecida'), { status: 404 });
  const chave = `${video.id}/${q}`;
  let t = trabalhos.get(chave);
  const pronto = (tt) => path.join(tt.dir, `${n}.ts`);
  if (t && fs.existsSync(pronto(t))) { t.visto = Date.now(); return pronto(t); }
  // o trabalho atual chega nesse segmento logo? (está à frente ou um pouco atrás do que já gerou)
  const feitos = t ? ultimo(t) : -1;
  if (!t || n < t.inicio || n > Math.max(feitos, t.inicio) + 6 || (t.fim && !fs.existsSync(pronto(t)))) t = iniciar(chave, arquivo, video, q, n, base);
  t.visto = Date.now();
  t.pedido = n;
  if (t.pausado) { try { t.proc.kill('SIGCONT'); } catch {} t.pausado = false; }
  for (let i = 0; i < 300; i++) {
    const atual = trabalhos.get(chave);
    if (atual && fs.existsSync(pronto(atual))) return pronto(atual);
    if (atual?.fim && atual.nivel >= MODOS.length - 1) throw new Error('A conversão falhou: ' + atual.erro.trim().split('\n').pop());
    await esperar(100);
  }
  throw new Error('O servidor demorou para preparar o vídeo');
}

function ultimo(t) {
  try {
    let m = -1;
    for (const f of fs.readdirSync(t.dir)) { const k = parseInt(f, 10); if (f.endsWith('.ts') && k > m) m = k; }
    return m;
  } catch { return -1; }
}

// Para trabalhos esquecidos (ninguém pediu segmento há 90 s) e apaga sobras de execuções anteriores.
export function faxina(base) {
  fs.mkdirSync(base, { recursive: true });
  for (const f of fs.readdirSync(base)) fs.rmSync(path.join(base, f), { recursive: true, force: true });
  setInterval(() => {
    for (const [k, t] of trabalhos) {
      if (Date.now() - t.visto > 90000) { parar(k); continue; }
      const feitos = ultimo(t), pedido = t.pedido ?? t.inicio;
      // até 5 min à frente do que o player pediu; depois pausa o ffmpeg (volta quando o player avançar)
      if (!t.fim && !t.pausado && feitos - pedido > 75) { try { t.proc.kill('SIGSTOP'); t.pausado = true; } catch {} }
      else if (t.pausado && feitos - pedido <= 40) { try { t.proc.kill('SIGCONT'); t.pausado = false; } catch {} }
      // apaga o que ficou bem para trás
      try { for (const f of fs.readdirSync(t.dir)) { const n = parseInt(f, 10); if (f.endsWith('.ts') && n < pedido - 30) fs.rmSync(path.join(t.dir, f), { force: true }); } } catch {}
    }
  }, 3000).unref();
}

export function situacao() {
  return [...trabalhos.entries()].map(([k, t]) => ({ trabalho: k, modo: t.modo, inicio: t.inicio, feitos: ultimo(t) }));
}
