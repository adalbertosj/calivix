// O caminho inteiro pelas rotas: procurar, cadastrar, parear, usar, super controle, reinício da Apple TV.
import test from 'node:test';
import assert from 'node:assert/strict';
import dgram from 'node:dgram';
import { simular } from './apple-tv-simulada.js';
import { criarControle } from '../src/tvs/controle.js';

// resposta mDNS mínima de uma Apple TV
function mdns(sim) {
  const s = dgram.createSocket('udp4');
  const nome = (l) => Buffer.concat([...l.map((x) => Buffer.concat([Buffer.from([Buffer.byteLength(x)]), Buffer.from(x)])), Buffer.from([0])]);
  const reg = (n, tipo, d) => { const c = Buffer.alloc(10); c.writeUInt16BE(tipo); c.writeUInt16BE(1, 2); c.writeUInt16BE(d.length, 8); return Buffer.concat([n, c, d]); };
  s.on('message', (m, r) => {
    const n = nome(['Sala São João', '_companion-link', '_tcp', 'local']), srv = Buffer.alloc(6); srv.writeUInt16BE(sim.porta, 4);
    const txt = Buffer.concat(['rpMd=' + sim.modelo, 'rpMRtID=SERIE1'].map((x) => Buffer.concat([Buffer.from([x.length]), Buffer.from(x)])));
    s.send(Buffer.concat([Buffer.from([0, 1, 0x84, 0, 0, 0, 0, 2, 0, 0, 0, 0]), reg(n, 33, Buffer.concat([srv, nome(['x', 'local'])])), reg(n, 16, txt)]), r.port, r.address);
  });
  return new Promise((ok) => s.bind(0, '127.0.0.1', () => { process.env.PORTA_MDNS = s.address().port; ok(s); }));
}
test('rotas do controle com uma Apple TV', async () => {
  let sim = await simular();
  const alvo = { get porta() { return sim.porta; }, modelo: 'AppleTV6,2' }, m = await mdns(alvo);
  const db = { tvs: {} }, banco = { gravar() {}, gravarJa() {} }, rotas = {};
  const c = criarControle({ db, banco, avisar() {}, erro: (status, x) => Object.assign(new Error(x), { status }), conectarAdb() { throw new Error('não'); } });
  c.rotas((me, p, f) => { rotas[me + ' ' + p] = f; }, async (r) => r);
  const ir = (r, corpo = {}, par = {}) => rotas[r](corpo, null, par);
  assert.deepEqual((await ir('POST /api/controle/apple/procurar', { ip: '127.0.0.1' })).aparelhos.map((x) => [x.nome, x.modelo, x.usadoPor]), [['Sala São João', 'Apple TV 4K (1ª geração)', null]]);
  const a = await ir('POST /api/controle', { metodo: 'apple', nome: 'Apple TV', ip: '127.0.0.1' }), id = { id: a.id };
  assert.equal(a.layout, 'apple-tv'); assert.ok(a.teclas.includes('APPS')); assert.equal(a.pareadoEm, null);
  await assert.rejects(ir('POST /api/controle', { metodo: 'apple', nome: 'Outra', ip: '127.0.0.1' }), /já está/);
  await assert.rejects(ir('POST /api/controle/:id/tecla', { tecla: 'UP' }, id), /pareado/);
  process.env.PORTA_AIRPLAY = sim.porta; sim.senha = true;
  await assert.rejects(ir('POST /api/controle/:id/parear', {}, id), (e) => e.status === 409 && /desligue a senha/.test(e.message));
  sim.senha = false;
  await ir('POST /api/controle/:id/parear', {}, id); assert.equal(sim.cliente, 'Calivix');
  await assert.rejects(ir('POST /api/controle/:id/codigo', { codigo: '12' }, id), /4 números/);
  await assert.rejects(ir('POST /api/controle/:id/codigo', { codigo: '0000' }, id), /Código errado/);
  await ir('POST /api/controle/:id/parear', {}, id);
  const p = await ir('POST /api/controle/:id/codigo', { codigo: '1234' }, id);
  assert.ok(p.pareadoEm); assert.ok(!JSON.stringify([p, c.situacao()]).includes('chaveApple') && !/"d":/.test(JSON.stringify(c.situacao())), 'a chave não sai do servidor');
  await ir('POST /api/controle/:id/tecla', { tecla: 'OK' }, id);
  await new Promise((r) => setTimeout(r, 60));
  assert.deepEqual([c.publico(a.id).apps.length, c.publico(a.id).apps[0].nome], [21, 'Netflix']);
  await ir('POST /api/controle/:id/app', { app: 'com.netflix.Netflix' }, id);
  await assert.rejects(ir('POST /api/controle/:id/app', { app: 'nao.existe' }, id), (e) => e.status === 422);
  await assert.rejects(ir('POST /api/controle/:id/tecla', { tecla: 'NUM_1' }, id), /não tem essa tecla/);
  await assert.rejects(ir('POST /api/controle/:id/texto', { texto: 'oi' }, id), /campo de texto/);
  // reiniciou: porta nova, mesma chave
  const velha = sim, nova = await simular({ gemea: velha }); sim = nova; velha.fechar(); await new Promise((r) => setTimeout(r, 60));
  await ir('POST /api/controle/:id/tecla', { tecla: 'HOME' }, id);
  assert.equal(nova.recebidos.filter(([i]) => i === '_hidC').length, 2);
  // esqueceu o Calivix: pede para parear de novo, sem insistir
  nova.clientes.clear(); nova.derrubar(); await new Promise((r) => setTimeout(r, 60));
  await assert.rejects(ir('POST /api/controle/:id/tecla', { tecla: 'HOME' }, id), (e) => e.status === 409);
  assert.equal(c.publico(a.id).pareadoEm, null);
  nova.fechar(); m.close(); // o motor tem relógios que não param: rode com --test-force-exit
});
