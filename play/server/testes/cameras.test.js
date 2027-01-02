// node --test --test-force-exit testes/   (precisa do ffmpeg)
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import crypto from 'node:crypto';
import { spawn, execFileSync } from 'node:child_process';
process.env.SERVIDOR_LOCAL = '127.0.0.1';
const { criarCameras, SCRIPT_CAMERA } = await import('../src/cameras.js');

const esperar = async (f, ms = 12000) => { const fim = Date.now() + ms; for (;;) { const v = await f(); if (v) return v; if (Date.now() > fim) throw new Error('demorou demais'); await new Promise((ok) => setTimeout(ok, 100)); } };
const pasta = () => fs.mkdtempSync(path.join(os.tmpdir(), 'calivix-cameras-'));

/** Um aplicativo qualquer que compartilha câmeras, pelo formato aberto. */
async function aplicativo({ id = 'app-1', video, anuncio } = {}) {
  const e = { pedidos: {}, tokens: new Set(), vistos: [], cameras: [{ id: 'cam1', name: 'Entrada', codec: 'h264', width: 640, height: 360, audio: true, usb: '1:2:X' }, { id: '../mal', name: 'Inválida' }] };
  const s = http.createServer(async (q, r) => {
    const j = (c, o) => { r.writeHead(c, { 'content-type': 'application/json' }); r.end(JSON.stringify(o)); };
    const chave = (q.headers.authorization || '').replace('Bearer ', '');
    e.vistos.push(q.method + ' ' + q.url);
    if (q.url === '/.well-known/shared-cameras') return j(200, anuncio || { format: 'shared-cameras', version: 1, id, app: 'Exemplo', server: 'Sala', api: '/api/c' });
    if (q.url === '/api/c/requests') { let t = ''; for await (const k of q) t += k; const p = { ...JSON.parse(t), secret: crypto.randomUUID(), status: 'pending' }; const n = 'p' + Object.keys(e.pedidos).length; e.pedidos[n] = p; return j(201, { request: n, secret: p.secret, code: '4821', expires: 600 }); }
    const m = /^\/api\/c\/requests\/(\w+)$/.exec(q.url);
    if (m) { const p = e.pedidos[m[1]]; if (!p || chave !== p.secret) return j(401, { error: 'não' }); if (p.status === 'approved') { p.token ||= crypto.randomUUID(); e.tokens.add(p.token); } return j(200, { status: p.status, token: p.token }); }
    if (!e.tokens.has(chave)) return j(401, { error: 'Acesso removido' });
    if (q.url === '/api/c/cameras') return j(200, { server: 'Sala', cameras: e.cameras });
    if (q.url.endsWith('/frame.jpg')) { r.writeHead(200, { 'content-type': 'image/jpeg' }); return r.end('JPEG'); }
    if (q.url.startsWith('/api/c/cameras/cam1/stream.mp4')) { r.writeHead(200, { 'content-type': 'video/mp4' }); for (let i = 0; i < video.length; i += 777) { r.write(video.subarray(i, i + 777)); if (i % 77700 === 0) await new Promise((ok) => setTimeout(ok, 1)); } return r.end(); }
    if (q.url === '/api/c/access' && q.method === 'DELETE') { e.tokens.delete(chave); r.writeHead(204); return r.end(); }
    j(404, { error: 'Não existe' });
  });
  await new Promise((ok) => s.listen(0, '127.0.0.1', ok));
  s.unref();
  const porta = s.address().port;
  return { e, porta, fechar: () => { s.closeAllConnections(); s.close(); } };
}
const conectada = async (c, a) => {
  const { aplicativos } = await c.procurar({ endereco: '127.0.0.1:' + a.porta });
  await c.conectar({ id: aplicativos[0].id });
  Object.values(a.e.pedidos).at(-1).status = 'approved';
  await esperar(() => c.situacao().conexoes[0].cameras === 1);
};

test('acha o aplicativo só pelo servidor, sem a porta, e segue "at" uma vez', async () => {
  const a = await aplicativo(), aux = await aplicativo({ anuncio: { format: 'shared-cameras', version: 1, id: 'app-1', app: 'Ponte', at: `http://127.0.0.1:${a.porta}` } });
  const falso = await aplicativo({ anuncio: { format: 'shared-cameras', version: 1, id: 'outro', app: 'X', at: `http://127.0.0.1:${a.porta}` } });
  const portas = [a.porta, aux.porta, falso.porta];
  const c = criarCameras({ dir: pasta(), faixa: [Math.min(...portas) - 50, Math.max(...portas) + 50] });
  const r = await c.procurar();
  assert.deepEqual(r.aplicativos, [{ id: 'app-1', app: 'Exemplo', servidor: 'Sala', estado: null }]);
  const so = criarCameras({ dir: pasta() });
  assert.equal((await so.procurar({ endereco: '127.0.0.1:' + aux.porta })).aplicativos.length, 1);
  assert.equal((await so.procurar({ endereco: '127.0.0.1:' + falso.porta })).aplicativos.length, 0);
  await assert.rejects(so.procurar({ endereco: '8.8.8.8' }), /porta/);
  for (const x of [a, aux, falso]) x.fechar();
});

test('pedido: espera a aprovação, mostra só as câmeras válidas, e sai quando o acesso é removido', async () => {
  const a = await aplicativo(), dir = pasta(), c = criarCameras({ dir });
  const { aplicativos } = await c.procurar({ endereco: 'http://127.0.0.1:' + a.porta });
  const s = await c.conectar({ id: aplicativos[0].id });
  assert.equal(s.conexoes[0].estado, 'pendente'); assert.equal(s.conexoes[0].codigo, '4821');
  assert.equal(JSON.stringify(s).includes(a.e.pedidos.p0.secret), false);
  assert.deepEqual(await c.fontes(), []);
  a.e.pedidos.p0.status = 'approved';
  await esperar(() => c.situacao().conexoes[0].cameras === 1);
  const [f] = await c.fontes();
  assert.equal(f.nomeOriginal, 'Entrada'); assert.equal(f.usb, '1:2:X'); assert.match(f.id, /^[a-f0-9]{10}$/);
  assert.equal(String(await c.quadro(f)), 'JPEG');
  assert.equal(fs.statSync(path.join(dir, 'cameras.json')).mode & 0o777, 0o600);
  assert.equal((await criarCameras({ dir }).fontes())[0].id, f.id, 'continua depois de reiniciar');
  a.e.tokens.clear();
  const d = criarCameras({ dir });
  assert.deepEqual(await d.fontes(), []);
  assert.equal(d.situacao().conexoes[0].estado, 'removida');
  assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dir, 'cameras.json'))), {});
  a.fechar();
});

test('pedido recusado e desconectar', async () => {
  const a = await aplicativo(), c = criarCameras({ dir: pasta() });
  const { aplicativos } = await c.procurar({ endereco: '127.0.0.1:' + a.porta });
  await c.conectar({ id: aplicativos[0].id });
  a.e.pedidos.p0.status = 'denied';
  await esperar(() => c.situacao().conexoes[0].estado === 'recusada');
  await conectada(c, a);
  c.desconectar('app-1');
  assert.deepEqual(c.situacao().conexoes, []);
  await esperar(() => a.e.vistos.includes('DELETE /api/c/access') && !a.e.tokens.size);
  a.fechar();
});

test('o vídeo passa sem mudar nenhum quadro', { timeout: 60000 }, async () => {
  const dir = pasta(), arq = path.join(dir, 'v.mp4');
  execFileSync('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'testsrc2=size=640x360:rate=30', '-f', 'lavfi', '-i', 'sine', '-t', '12', '-c:v', 'libx264', '-bf', '0', '-g', '30', '-c:a', 'libopus', '-movflags', 'empty_moov+default_base_moof+frag_keyframe', arq]);
  const a = await aplicativo({ video: fs.readFileSync(arq) }), c = criarCameras({ dir });
  await conectada(c, a);
  const [f] = await c.fontes();
  // no lugar do go2rtc: um ffmpeg que recebe o RTSP e anota a soma de cada imagem decodificada
  const porta = 20000 + Math.floor(Math.random() * 20000), url = `rtsp://127.0.0.1:${porta}/x`;
  const rec = spawn('ffmpeg', ['-v', 'error', '-rtsp_flags', 'listen', '-listen_timeout', '30', '-i', url, '-map', '0:v', '-fps_mode', 'passthrough', '-f', 'framemd5', '-'], { stdio: ['ignore', 'pipe', 'inherit'] });
  const acabou = new Promise((ok) => rec.on('close', ok));
  let saida = ''; rec.stdout.on('data', (d) => { saida += d; });
  await new Promise((ok) => setTimeout(ok, 1000));
  const rele = spawn('node', [path.join(dir, 'camera.mjs'), f.id, 'copia', '1', url], { env: { ...process.env, PASTA_CAMERAS: dir }, stdio: ['ignore', 'ignore', 'inherit'] });
  await acabou; rele.kill();
  const somas = (t) => t.split('\n').filter((l) => l && !l.startsWith('#')).map((l) => l.split(',').at(-1).trim());
  const original = somas(execFileSync('ffmpeg', ['-v', 'error', '-i', arq, '-map', '0:v', '-fps_mode', 'passthrough', '-f', 'framemd5', '-']).toString());
  const recebido = somas(saida);
  assert.equal(original.length, 360);
  // quem recebe pode entrar já com a transmissão andando e o corte no fim é na hora: o que importa é que, no meio, as
  // imagens são idênticas, na ordem e sem nenhum buraco
  const i = original.indexOf(recebido[0]);
  assert.ok(i >= 0 && i <= 60, `começou na imagem ${i}`);
  assert.ok(recebido.length >= 280, `recebidas ${recebido.length}`);
  assert.deepEqual(recebido, original.slice(i, i + recebido.length));
  console.log(`começou na ${i}, ${recebido.length} imagens idênticas e seguidas`);
  a.fechar();
});

test('o script da vaga é JavaScript válido', () => {
  const arq = path.join(pasta(), 'c.mjs'); fs.writeFileSync(arq, SCRIPT_CAMERA);
  execFileSync('node', ['--check', arq]);
});
