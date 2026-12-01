// Pastas, varredura das bibliotecas, ffprobe, miniaturas e legendas.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';

export const EXT_VIDEO = new Set(['.mp4', '.m4v', '.mkv', '.mov', '.webm', '.avi', '.ts', '.m2ts', '.mts', '.wmv', '.flv', '.mpg', '.mpeg']);
export const EXT_LEGENDA = new Set(['.srt', '.vtt', '.ass', '.ssa']);
const LEGENDA_TEXTO = new Set(['subrip', 'ass', 'ssa', 'mov_text', 'webvtt', 'text']);
const PULAR = /^(\.|@eaDir$|#recycle$|\$RECYCLE\.BIN$|System Volume Information$|lost\+found$)/;

// Raízes que o app do Umbrel monta no contêiner. Formato: "Nome=/caminho;Nome2=/caminho2".
export function raizes() {
  const txt = process.env.RAIZES || 'Arquivos do Umbrel=/midia/arquivos;Discos externos=/midia/discos;Rede=/midia/rede';
  return txt.split(';').map((p) => p.split('=')).filter(([n, c]) => n && c).map(([nome, caminho]) => ({ nome: nome.trim(), caminho: path.resolve(caminho.trim()) }));
}

// Só deixa sair caminhos dentro de uma raiz (nada de ../ para fora).
export function dentroDasRaizes(c) {
  const abs = path.resolve(c);
  return raizes().some((r) => abs === r.caminho || abs.startsWith(r.caminho + path.sep));
}

export async function listarPastas(caminho) {
  if (!caminho) {
    return { caminho: '', pastas: raizes().filter((r) => fs.existsSync(r.caminho)).map((r) => ({ nome: r.nome, caminho: r.caminho })) };
  }
  if (!dentroDasRaizes(caminho)) throw Object.assign(new Error('Pasta fora das permitidas'), { status: 400 });
  const itens = await fs.promises.readdir(caminho, { withFileTypes: true });
  const pastas = []; let videos = 0;
  for (const it of itens) {
    if (PULAR.test(it.name)) continue;
    if (it.isDirectory()) pastas.push({ nome: it.name, caminho: path.join(caminho, it.name) });
    else if (EXT_VIDEO.has(path.extname(it.name).toLowerCase())) videos++;
  }
  pastas.sort((a, b) => a.nome.localeCompare(b.nome, 'pt-BR', { numeric: true }));
  const r = raizes().find((x) => caminho === x.caminho || caminho.startsWith(x.caminho + path.sep));
  const acima = caminho === r.caminho ? '' : path.dirname(caminho);
  return { caminho, rotulo: r.nome + caminho.slice(r.caminho.length), acima, pastas, videos };
}

export const idVideo = (bibId, rel) => crypto.createHash('sha1').update(bibId + '/' + rel).digest('hex').slice(0, 16);

export function tituloDoArquivo(nome) {
  return path.basename(nome, path.extname(nome)).replace(/[._]+/g, ' ').replace(/\s+/g, ' ').trim();
}

function rodar(cmd, args, { tempo = 120000 } = {}) {
  return new Promise((ok, falha) => {
    const p = spawn(cmd, args, { stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '', err = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { err += d; });
    const t = setTimeout(() => p.kill('SIGKILL'), tempo);
    p.on('error', (e) => { clearTimeout(t); falha(e); });
    p.on('close', (c) => { clearTimeout(t); c === 0 ? ok(out) : falha(new Error(`${cmd} saiu com ${c}: ${err.slice(-300)}`)); });
  });
}

export async function sondar(arquivo) {
  const out = await rodar('ffprobe', ['-v', 'error', '-print_format', 'json', '-show_format', '-show_streams', arquivo], { tempo: 60000 });
  const j = JSON.parse(out);
  const v = j.streams.find((s) => s.codec_type === 'video' && !s.disposition?.attached_pic);
  const a = j.streams.find((s) => s.codec_type === 'audio');
  const subs = j.streams.filter((s) => s.codec_type === 'subtitle');
  let k = -1;
  const embutidas = subs.map((s) => { k++; return { tipo: 'embutida', indice: k, codec: s.codec_name, idioma: s.tags?.language || '', nome: s.tags?.title || '' }; })
    .filter((s) => LEGENDA_TEXTO.has(s.codec));
  return {
    duracao: Number(j.format?.duration) || 0,
    largura: v?.width || 0, altura: v?.height || 0,
    vcodec: v?.codec_name || '', acodec: a?.codec_name || '',
    fps: v?.avg_frame_rate ? eval_fps(v.avg_frame_rate) : 0,
    embutidas,
  };
}
const eval_fps = (r) => { const [n, d] = r.split('/').map(Number); return d ? Math.round((n / d) * 100) / 100 : 0; };

export async function miniatura(arquivo, destino, duracao) {
  const ss = Math.max(1, Math.min(duracao * 0.15 || 5, 300));
  fs.mkdirSync(path.dirname(destino), { recursive: true });
  await rodar('ffmpeg', ['-hide_banner', '-loglevel', 'error', '-y', '-ss', String(ss), '-i', arquivo, '-frames:v', '1',
    '-vf', 'scale=480:-2', '-q:v', '5', destino], { tempo: 60000 });
}

// Legendas ao lado do vídeo: "Filme.srt", "Filme.pt.srt", "Filme.pt-BR.forced.srt"...
export function legendasAoLado(arquivo, irmaos) {
  const base = path.basename(arquivo, path.extname(arquivo));
  const out = [];
  for (const n of irmaos) {
    const ext = path.extname(n).toLowerCase();
    if (!EXT_LEGENDA.has(ext)) continue;
    const sem = n.slice(0, -ext.length);
    if (sem !== base && !sem.startsWith(base + '.')) continue;
    const extra = sem.slice(base.length + 1);
    out.push({ tipo: 'arquivo', arquivo: n, idioma: extra.split('.')[0] || '', nome: extra || ext.slice(1).toUpperCase() });
  }
  return out;
}

export async function legendaVtt(origem, destino, indice) {
  fs.mkdirSync(path.dirname(destino), { recursive: true });
  const args = ['-hide_banner', '-loglevel', 'error', '-y', '-sub_charenc', 'UTF-8', '-i', origem];
  if (indice !== undefined) args.splice(args.indexOf('-sub_charenc'), 2); // embutida: o contêiner já diz a codificação
  if (indice !== undefined) args.push('-map', `0:s:${indice}`);
  args.push('-f', 'webvtt', destino + '.tmp');
  try { await rodar('ffmpeg', args); }
  catch (e) {
    if (indice !== undefined) throw e;
    // .srt antigo em Latin-1 (comum no Brasil): tenta de novo nessa codificação
    args.splice(args.indexOf('UTF-8'), 1, 'CP1252');
    await rodar('ffmpeg', args);
  }
  fs.renameSync(destino + '.tmp', destino);
}

// Varre uma biblioteca: acha vídeos novos ou mudados, marca os que sumiram (mantém categorias e progresso,
// para o caso de a pasta ou o disco voltarem ou mudarem de lugar).
export async function varrer(bib, db, { dirDados, gravar, log = console.log }) {
  if (!fs.existsSync(bib.caminho)) throw Object.assign(new Error(`A pasta ${bib.caminho} não está disponível (disco desligado?)`), { status: 409 });
  const vistos = new Set();
  const pendentes = [];
  async function andar(dir) {
    let itens;
    try { itens = await fs.promises.readdir(dir, { withFileTypes: true }); } catch { return; }
    const nomes = itens.map((i) => i.name);
    for (const it of itens) {
      if (PULAR.test(it.name)) continue;
      const abs = path.join(dir, it.name);
      if (it.isDirectory()) { await andar(abs); continue; }
      if (!EXT_VIDEO.has(path.extname(it.name).toLowerCase())) continue;
      const rel = path.relative(bib.caminho, abs);
      const id = idVideo(bib.id, rel);
      vistos.add(id);
      let st; try { st = await fs.promises.stat(abs); } catch { continue; }
      const v = db.videos[id];
      const laterais = legendasAoLado(abs, nomes);
      if (v && v.tamanho === st.size && v.mtime === st.mtimeMs && v.duracao) {
        v.ausente = false;
        v.legendas = [...laterais, ...(v.legendas || []).filter((l) => l.tipo === 'embutida')];
        continue;
      }
      pendentes.push({ id, abs, rel, st, laterais });
    }
  }
  await andar(bib.caminho);
  let novos = 0;
  for (const p of pendentes) {
    try {
      const s = await sondar(p.abs);
      const antigo = db.videos[p.id];
      db.videos[p.id] = {
        id: p.id, bib: bib.id, rel: p.rel,
        titulo: antigo?.titulo || tituloDoArquivo(p.rel),
        pasta: path.dirname(p.rel) === '.' ? '' : path.dirname(p.rel),
        tamanho: p.st.size, mtime: p.st.mtimeMs,
        duracao: s.duracao, largura: s.largura, altura: s.altura, vcodec: s.vcodec, acodec: s.acodec, fps: s.fps,
        legendas: [...p.laterais, ...s.embutidas],
        categorias: antigo?.categorias || [],
        adicionado: antigo?.adicionado || new Date().toISOString(),
        ausente: false,
      };
      if (!antigo) novos++;
      try { await miniatura(p.abs, path.join(dirDados, 'miniaturas', p.id + '.jpg'), s.duracao); } catch (e) { log('miniatura falhou: ' + p.rel + ' ' + e.message); }
      gravar();
    } catch (e) { log('não consegui ler ' + p.rel + ': ' + e.message); }
  }
  for (const v of Object.values(db.videos)) if (v.bib === bib.id && !vistos.has(v.id)) v.ausente = true;
  bib.varrida = new Date().toISOString();
  gravar();
  return { total: vistos.size, novos, lidos: pendentes.length };
}
