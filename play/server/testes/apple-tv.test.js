// node --test testes/
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import * as A from '../src/tvs/apple-tv.js';
import { simular } from './apple-tv-simulada.js';

const parear = async (sim, pin = '1234') => { const p = new A.PareamentoApple('127.0.0.1', 'Calivix', sim.porta); await p.iniciar(); return p.confirmar(pin); };
test('OPACK: bytes conhecidos, ida e volta e ponteiros', () => {
  assert.equal(A.opack({ _i: '_hidC', _x: 300, ok: true }).toString('hex'), 'e3425f69455f68696443425f78312c01426f6b01');
  const o = { a: 0, b: 39, c: 40, d: 70000, e: -10, f: 1.5, g: 'é'.repeat(20), h: 'x'.repeat(300), i: Buffer.alloc(40, 7), j: Buffer.alloc(300, 1), k: [1, [2, 'z']], l: null, m: false, n: {}, p: 2 ** 40 };
  assert.deepEqual(A.lerOpack(A.opack(o)), o);
  const grande = Object.fromEntries(Array.from({ length: 30 }, (_, i) => ['k' + i, i]));
  assert.deepEqual(A.lerOpack(A.opack(grande)), grande);
  assert.deepEqual(A.lerOpack(Buffer.from('d2416101'.replace('01', 'a0'), 'hex')), ['a', 'a']);
});
test('TLV com mais de 255 bytes', () => { const v = crypto.randomBytes(384); assert.deepEqual(A.lerTlv(A.tlv([[6, [1]], [3, v]]))[3], v); });
test('SRP: o primo é o do grupo de 3072 bits e a chave k usa o gerador com preenchimento', () => {
  assert.equal(A.bytes(A.srpK(), 64).toString('hex').slice(0, 32), crypto.createHash('sha512').update(Buffer.concat([A.bytes(A.N), A.bytes(5n)])).digest('hex').slice(0, 32));
  assert.ok(A.N.toString(16).startsWith('ffffffffffffffffc90fdaa2') && A.N.toString(16).endsWith('a93ad2caffffffffffffffff'));
});
test('pareia, conecta e manda teclas', async () => {
  const sim = await simular(); const cred = await parear(sim);
  assert.equal(sim.nome, 'Calivix');
  const c = new A.ConexaoApple('127.0.0.1', sim.porta, JSON.parse(JSON.stringify(cred))); await c.conectar();
  assert.equal(c.estado.ligada, true);
  sim.recebidos.length = 0;
  const hid = () => sim.recebidos.splice(0).filter(([i]) => i === '_hidC' || i === '_mcc').map(([, x]) => (x._mcc ? 'm' + x._mcc + (x._skpS ? ':' + x._skpS : '') : x._hidC + (x._hBtS === 1 ? '↓' : '↑')));
  await c.tecla('UP'); assert.deepEqual(hid(), ['1↓', '1↑']);
  await c.tecla('BACK'); assert.deepEqual(hid(), ['5↓', '5↑']);
  await c.tecla('OK', 'apertar'); await c.tecla('OK', 'soltar'); assert.deepEqual(hid(), ['6↓', '6↑']);
  await c.tecla('NEXT'); await c.tecla('REWIND'); await c.tecla('FORWARD', 'apertar'); await c.tecla('FORWARD', 'soltar'); assert.deepEqual(hid(), ['m3', 'm7:-10', 'm8', 'm9']);
  await c.tecla('APPS'); assert.deepEqual(hid(), ['7↓', '7↑', '7↓', '7↑']);
  await c.tecla('POWER'); assert.deepEqual(hid(), ['12↓', '12↑']);
  await c.tecla('POWER'); assert.deepEqual(hid(), ['13↓', '13↑']);
  for (const t of A.TECLAS_APPLE) await c.tecla(t);
  await assert.rejects(c.tecla('NUM_1'), /não tem essa tecla/);
  assert.equal((await c.apps()).length, 21);
  await assert.rejects(c.abrir('nao.existe'), /recusou/);
  sim.evento('TVSystemStatus', { state: 1 }); await new Promise((r) => setTimeout(r, 50)); assert.equal(c.estado.ligada, false);
  c.fechar(); sim.fechar();
});
test('texto: só com o teclado aberto; acentos e emoji inteiros', async () => {
  const sim = await simular(), c = new A.ConexaoApple('127.0.0.1', sim.porta, await parear(sim)); await c.conectar();
  await assert.rejects(c.texto('oi'), /campo de texto/);
  sim.teclado = crypto.randomBytes(16); await c.texto('São João 🎬'); await new Promise((r) => setTimeout(r, 50));
  sim.recebidos.length = 0; await c.tecla('DEL'); await c.texto('São João 🎬'); await new Promise((r) => setTimeout(r, 50));
  assert.equal(A.lerPlist(sim.recebidos.find(([i]) => i === '_tiC')[1]._tiD).$objects[2].deletionCount, 1);
  const p = A.lerPlist(sim.recebidos.at(-1)[1]._tiD); assert.equal(p.$objects[3], 'São João 🎬'); assert.deepEqual(p.$objects[5]['NS.uuidbytes'], sim.teclado);
  c.fechar(); sim.fechar();
});
test('código errado, pareamento apagado e Apple TV trocada', async () => {
  const sim = await simular();
  await assert.rejects(parear(sim, '9999'), /Código errado/);
  await assert.rejects(parear(sim, '12'), /4 números/);
  const cred = await parear(sim), outra = await simular(); outra.clientes.set(cred.id, Buffer.alloc(32));
  await assert.rejects(new A.ConexaoApple('127.0.0.1', outra.porta, cred).conectar(), /não é a Apple TV/);
  sim.clientes.clear();
  await assert.rejects(new A.ConexaoApple('127.0.0.1', sim.porta, cred).conectar(), (e) => e.naoPareado === true);
  sim.fechar(); outra.fechar();
});
test('conexão que cai avisa', async () => {
  const sim = await simular(), c = new A.ConexaoApple('127.0.0.1', sim.porta, await parear(sim)); await c.conectar();
  const caiu = new Promise((r) => c.on('fechou', r)); sim.derrubar(); await caiu; assert.equal(c.pronta, false);
  await assert.rejects(c.tecla('UP')); sim.fechar();
});
