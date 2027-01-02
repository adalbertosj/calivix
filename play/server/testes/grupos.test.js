// node --test --test-force-exit testes/
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';

test('grupos do No Ar: criar, mover, ordenar, sumir vazio, desfazer', async () => {
  // um go2rtc sem nenhuma placa; as câmeras são de rede, já cadastradas
  const g = http.createServer((q, r) => { r.writeHead(200, { 'content-type': 'application/json' }); r.end(q.url.startsWith('/api/v4l2') ? '{"sources":[]}' : '{}'); });
  await new Promise((ok) => g.listen(0, '127.0.0.1', ok)); g.unref();
  process.env.GO2RTC_URL = `http://127.0.0.1:${g.address().port}`;
  const dados = fs.mkdtempSync(path.join(os.tmpdir(), 'calivix-grupos-'));
  fs.mkdirSync(path.join(dados, 'go2rtc'));
  fs.writeFileSync(path.join(dados, 'go2rtc', 'cameras-origens.json'), JSON.stringify({ conexoes: [], rede: ['a', 'b', 'c'].map((n) => ({ id: n.repeat(10), nome: 'Câmera ' + n, url: 'rtsp://192.0.2.1/' + n, codec: 'h264', som: false, w: 1280, h: 720, fps: 30 })) }));
  const { criarAoVivo } = await import('../src/aovivo.js');
  const db = {}; let gravou = 0;
  const A = criarAoVivo({ dados, db, gravar: () => { gravou++; } });
  let l = await A.lista();
  assert.equal(l.disponivel, true); assert.equal(l.fontes.length, 3); assert.deepEqual(l.grupos, []);
  const [a, b, c] = l.fontes.map((f) => f.id);
  const grupoDe = async () => { l = await A.lista(); return Object.fromEntries(l.fontes.map((f) => [f.id, l.grupos.find((x) => x.id === f.grupo)?.nome || null])); };
  assert.throws(() => A.criarGrupo({ nome: ' ', por: [a] }), /nome/);
  assert.throws(() => A.criarGrupo({ nome: 'Casa', por: [] }), /pelo menos uma/);
  const casa = A.criarGrupo({ nome: ' Casa ', por: [a, b] }).novo;
  assert.throws(() => A.criarGrupo({ nome: 'CASA', por: [c] }), /Já existe/);
  const est = A.criarGrupo({ nome: 'Estúdio', por: [c] }).novo;
  assert.deepEqual(await grupoDe(), { [a]: 'Casa', [b]: 'Casa', [c]: 'Estúdio' });
  assert.deepEqual(A.alterarGrupo(est, { ordem: [est, casa] }).grupos.map((x) => x.nome), ['Estúdio', 'Casa']);
  A.alterarGrupo(casa, { nome: 'Lar', por: [a], tirar: [b, c] }); // c é de outro grupo: fica lá
  assert.deepEqual(await grupoDe(), { [a]: 'Lar', [b]: null, [c]: 'Estúdio' });
  assert.equal((await A.alterar(b, { grupo: est })).grupo, est);
  await assert.rejects(A.alterar(b, { grupo: 'naoexiste' }), /não existe mais/);
  await A.alterar(a, { grupo: '' }); // o último saiu: o grupo some
  assert.deepEqual((await A.lista()).grupos.map((x) => x.nome), ['Estúdio']);
  A.apagarGrupo(est);
  assert.deepEqual(await grupoDe(), { [a]: null, [b]: null, [c]: null });
  assert.equal(l.fontes.length, 3); assert.ok(gravou >= 6);
});
