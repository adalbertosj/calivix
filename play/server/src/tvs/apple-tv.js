// Apple TV pela rede de casa: o protocolo "Companion", o mesmo do controle da Central de Controle do iPhone.
// Sem dependências, como o resto do servidor. Partes:
//   - procurar: pergunta mDNS um por um (o contêiner não recebe multicast) pelo serviço _companion-link._tcp;
//   - PareamentoApple: a Apple TV mostra 4 números (SRP 3072 com SHA-512, como no HomeKit) e troca chaves Ed25519;
//   - ConexaoApple: verificação das chaves, canal cifrado (ChaCha20-Poly1305) e comandos em OPACK (teclas, mídia,
//     apps, texto, ligar e desligar).
// Cada quadro: 1 byte de tipo, 3 bytes de tamanho e o conteúdo.
import crypto from 'node:crypto';
import dgram from 'node:dgram';
import net from 'node:net';
import { EventEmitter } from 'node:events';

const QUADRO = { PS_INICIO: 3, PS_SEGUE: 4, PV_INICIO: 5, PV_SEGUE: 6, OPACK: 8 };

// ---------- OPACK (o "JSON binário" da Apple) ----------
const u = (n, tam) => { const b = Buffer.alloc(tam); if (tam === 8) b.writeBigUInt64LE(BigInt(n)); else b.writeUIntLE(n, 0, tam); return b; };
export class Real { constructor(v) { this.v = v; } } // número que precisa ir como ponto flutuante mesmo sendo inteiro
export function opack(v) {
  if (v === null || v === undefined) return Buffer.from([4]);
  if (v === true) return Buffer.from([1]);
  if (v === false) return Buffer.from([2]);
  if (v instanceof Real || (typeof v === 'number' && !Number.isInteger(v))) { const b = Buffer.alloc(9); b[0] = 0x36; b.writeDoubleLE(v instanceof Real ? v.v : v, 1); return b; }
  if (typeof v === 'number' || typeof v === 'bigint') {
    if (v < 0) { const b = Buffer.alloc(9); b[0] = 0x36; b.writeDoubleLE(Number(v), 1); return b; }
    if (v < 0x28) return Buffer.from([Number(v) + 8]);
    const i = v <= 0xff ? 0 : v <= 0xffff ? 1 : v <= 0xffffffff ? 2 : 3;
    return Buffer.concat([Buffer.from([0x30 + i]), u(v, 1 << i)]);
  }
  if (typeof v === 'string') {
    const b = Buffer.from(v);
    if (b.length <= 0x20) return Buffer.concat([Buffer.from([0x40 + b.length]), b]);
    const t = b.length <= 0xff ? 1 : b.length <= 0xffff ? 2 : 3;
    return Buffer.concat([Buffer.from([0x60 + t]), u(b.length, t), b]);
  }
  if (Buffer.isBuffer(v)) {
    if (v.length <= 0x20) return Buffer.concat([Buffer.from([0x70 + v.length]), v]);
    const [c, t] = v.length <= 0xff ? [0x91, 1] : v.length <= 0xffff ? [0x92, 2] : [0x93, 4];
    return Buffer.concat([Buffer.from([c]), u(v.length, t), v]);
  }
  const itens = Array.isArray(v) ? v : Object.entries(v).filter(([, x]) => x !== undefined);
  const partes = [Buffer.from([(Array.isArray(v) ? 0xd0 : 0xe0) + Math.min(itens.length, 15)])];
  for (const x of itens) if (Array.isArray(v)) partes.push(opack(x)); else partes.push(opack(x[0]), opack(x[1]));
  if (itens.length >= 15) partes.push(Buffer.from([3]));
  return Buffer.concat(partes);
}
export function lerOpack(b) {
  let o = 0; const vistos = [];
  const pega = (n) => { if (o + n > b.length) throw new Error('OPACK incompleto'); const r = b.subarray(o, o + n); o += n; return r; };
  const igual = (x, y) => (Buffer.isBuffer(x) && Buffer.isBuffer(y) ? x.equals(y) : x === y);
  const guarda = (v) => { if (!vistos.some((x) => igual(x, v))) vistos.push(v); return v; };
  const inteiro = (n) => { const r = pega(n); return n <= 6 ? r.readUIntLE(0, n) : Number(r.readBigUInt64LE(0)); };
  function um() {
    const c = pega(1)[0];
    if (c === 1) return true; if (c === 2) return false; if (c === 4) return null;
    if (c === 5) return guarda(Buffer.from(pega(16)));
    if (c === 6) return guarda(inteiro(8));
    if (c >= 0x08 && c <= 0x2f) return c - 8;
    if (c >= 0x30 && c <= 0x33) return guarda(inteiro(1 << (c - 0x30)));
    if (c === 0x35) return guarda(pega(4).readFloatLE(0));
    if (c === 0x36) return guarda(pega(8).readDoubleLE(0));
    if (c >= 0x40 && c <= 0x60) return guarda(pega(c - 0x40).toString());
    if (c >= 0x61 && c <= 0x64) return guarda(pega(inteiro(c - 0x60)).toString());
    if (c >= 0x70 && c <= 0x90) return guarda(Buffer.from(pega(c - 0x70)));
    if (c >= 0x91 && c <= 0x94) return guarda(Buffer.from(pega(inteiro(1 << (c - 0x91)))));
    if (c >= 0xa0 && c <= 0xc0) return vistos[c - 0xa0];
    if (c >= 0xc1 && c <= 0xc4) return vistos[inteiro(1 << (c - 0xc1))];
    if ((c & 0xf0) === 0xd0) { const l = []; for (let i = 0; (c & 15) === 15 || i < (c & 15); i++) { if ((c & 15) === 15 && b[o] === 3) { o++; break; } l.push(um()); } return l; }
    if ((c & 0xf0) === 0xe0) { const m = {}; for (let i = 0; (c & 15) === 15 || i < (c & 15); i++) { if ((c & 15) === 15 && b[o] === 3) { o++; break; } const k = um(); m[k] = um(); } return m; }
    throw new Error('OPACK desconhecido: 0x' + c.toString(16));
  }
  return um();
}

// ---------- TLV8 (mensagens do pareamento) ----------
const T = { METODO: 0, ID: 1, SAL: 2, CHAVE: 3, PROVA: 4, CIFRADO: 5, PASSO: 6, ERRO: 7, ESPERA: 8, ASSINATURA: 10, NOME: 17 };
export function tlv(campos) {
  const p = [];
  for (const [t, v] of campos) {
    const b = Buffer.from(v);
    for (let i = 0; i === 0 || i < b.length; i += 255) { const x = b.subarray(i, i + 255); p.push(Buffer.from([t, x.length]), x); }
  }
  return Buffer.concat(p);
}
export function lerTlv(b) {
  const m = {}; let ant = -1, cheio = false;
  for (let o = 0; o + 2 <= b.length;) {
    const t = b[o], n = b[o + 1], v = b.subarray(o + 2, o + 2 + n); o += 2 + n;
    m[t] = t === ant && cheio ? Buffer.concat([m[t], v]) : Buffer.from(v);
    ant = t; cheio = n === 255;
  }
  return m;
}

// ---------- contas ----------
const sha = (...p) => crypto.createHash('sha512').update(Buffer.concat(p)).digest();
export const hkdf = (segredo, sal, info) => Buffer.from(crypto.hkdfSync('sha512', segredo, sal, info, 32));
export function cifrar(chave, nonce, dados, aad) {
  const c = crypto.createCipheriv('chacha20-poly1305', chave, nonce, { authTagLength: 16 });
  if (aad) c.setAAD(aad, { plaintextLength: dados.length });
  return Buffer.concat([c.update(dados), c.final(), c.getAuthTag()]);
}
export function decifrar(chave, nonce, dados, aad) {
  const c = crypto.createDecipheriv('chacha20-poly1305', chave, nonce, { authTagLength: 16 });
  const corpo = dados.subarray(0, -16);
  if (aad) c.setAAD(aad, { plaintextLength: corpo.length });
  c.setAuthTag(dados.subarray(-16));
  return Buffer.concat([c.update(corpo), c.final()]);
}
export const nonceTexto = (s) => Buffer.concat([Buffer.alloc(4), Buffer.from(s)]);
export const nonceConta = (n) => { const b = Buffer.alloc(12); b.writeBigUInt64LE(BigInt(n)); return b; };
const PREFIXO = { x25519: '302a300506032b656e032100', ed25519: '302a300506032b6570032100' };
export const publica = (tipo, crua) => crypto.createPublicKey({ key: Buffer.concat([Buffer.from(PREFIXO[tipo], 'hex'), crua]), format: 'der', type: 'spki' });
export const cruaDe = (chave) => crypto.createPublicKey(chave).export({ format: 'der', type: 'spki' }).subarray(-32);
// SRP-6a, grupo de 3072 bits (o mesmo primo do grupo 15 do Diffie-Hellman) e gerador 5, usuário "Pair-Setup"
export const N = BigInt('0x' + crypto.getDiffieHellman('modp15').getPrime('hex')), G = 5n;
export const num = (b) => BigInt('0x' + (b.toString('hex') || '0'));
export const bytes = (n, t = 384) => Buffer.from(n.toString(16).padStart(t * 2, '0'), 'hex');
export function potencia(b, e, m) { let r = 1n; b %= m; while (e > 0n) { if (e & 1n) r = (r * b) % m; b = (b * b) % m; e >>= 1n; } return r; }
export const srpX = (sal, pin) => num(sha(sal, sha(Buffer.from('Pair-Setup:' + pin))));
export const srpK = () => num(sha(bytes(N), bytes(G)));
export const srpU = (A, B) => num(sha(A, B));
export function srpProvas(sal, A, B, K) {
  const hn = sha(bytes(N)), hg = sha(Buffer.from([5]));
  const M1 = sha(Buffer.from(hn.map((x, i) => x ^ hg[i])), sha(Buffer.from('Pair-Setup')), sal, A, B, K);
  return { M1, M2: sha(A, M1, K) };
}

// ---------- quadros ----------
const quadro = (tipo, corpo) => Buffer.concat([Buffer.from([tipo, corpo.length >> 16, (corpo.length >> 8) & 255, corpo.length & 255]), corpo]);
function traduzir(e, host) {
  if (['EHOSTUNREACH', 'ENETUNREACH', 'ETIMEDOUT', 'EHOSTDOWN', 'ECONNREFUSED'].includes(e.code)) return Object.assign(new Error(`A Apple TV (${host}) não está alcançável`), { foraDoAr: true });
  return e;
}
// As recusas do pareamento vêm como um campo de erro (os mesmos números nos dois caminhos)
function semErro(t) {
  if (t[T.ERRO]) {
    const c = t[T.ERRO][0];
    console.log(`[apple-tv] pareamento recusado: erro ${c}, passo ${t[T.PASSO]?.[0]}`);
    const seg = t[T.ESPERA]?.length ? t[T.ESPERA].readUIntLE(0, Math.min(6, t[T.ESPERA].length)) : 0;
    if (c === 3) throw new Error(`A Apple TV pediu para esperar${seg ? ` ${seg} segundos` : ''} antes de tentar de novo`);
    if (c === 5) throw new Error('Muitas tentativas de pareamento: reinicie a Apple TV e tente de novo');
    throw Object.assign(new Error(c === 2 ? 'Código errado ou pareamento recusado' : `A Apple TV recusou (erro ${c})`), { codigo: c });
  }
  return t;
}

class Canal extends EventEmitter {
  constructor(host, porta) { super(); this.host = host; this.porta = porta; this.esperas = []; this.on('error', () => {}); }
  abrir(ms = 6000) {
    return new Promise((ok, falha) => {
      const s = (this.s = net.connect({ host: this.host, port: this.porta }));
      const t = setTimeout(() => { s.destroy(); falha(Object.assign(new Error(`A Apple TV (${this.host}) não respondeu`), { foraDoAr: true })); }, ms);
      s.once('connect', () => { clearTimeout(t); s.setNoDelay(true); s.setKeepAlive(true, 15000); ok(); });
      s.on('error', (e) => { clearTimeout(t); falha(traduzir(e, this.host)); });
      s.on('close', () => this._fechou());
      let buf = Buffer.alloc(0);
      s.on('data', (d) => {
        buf = Buffer.concat([buf, d]);
        while (buf.length >= 4) {
          const n = buf.readUIntBE(1, 3); if (buf.length < 4 + n) return;
          const cab = buf.subarray(0, 4); let corpo = buf.subarray(4, 4 + n); buf = buf.subarray(4 + n);
          try {
            if (this.entrada && n) corpo = decifrar(this.entrada, nonceConta(this.nEntrada++), corpo, cab);
            this._chegou(cab[0], corpo.length ? lerOpack(corpo) : {});
          } catch (e) { console.log('[apple-tv] quadro ignorado:', e.message); if (this.entrada) return s.destroy(); }
        }
      });
    });
  }
  cifrarCom(saida, entrada) { this.saida = saida; this.entrada = entrada; this.nSaida = 0; this.nEntrada = 0; }
  mandar(tipo, obj) {
    if (!this.s || this.s.destroyed) throw new Error('A conexão com a Apple TV caiu');
    let corpo = opack(obj);
    if (this.saida) {
      const cab = quadro(tipo, Buffer.alloc(corpo.length + 16)).subarray(0, 4);
      corpo = cifrar(this.saida, nonceConta(this.nSaida++), corpo, cab);
    }
    this.s.write(quadro(tipo, corpo));
  }
  // Espera a próxima mensagem que sirva
  esperar(serve, ms = 8000, texto = 'A Apple TV não respondeu') {
    return new Promise((ok, falha) => {
      const e = { serve, ok: (m) => { clearTimeout(t); ok(m); }, falha: (x) => { clearTimeout(t); falha(x); } };
      const t = setTimeout(() => { this.esperas = this.esperas.filter((x) => x !== e); falha(new Error(texto)); }, ms);
      this.esperas.push(e);
    });
  }
  _chegou(tipo, m) {
    const i = this.esperas.findIndex((e) => e.serve(tipo, m));
    if (i >= 0) return this.esperas.splice(i, 1)[0].ok(m);
    this.emit('mensagem', tipo, m);
  }
  _fechou() { for (const e of this.esperas.splice(0)) e.falha(new Error('A Apple TV encerrou a conexão')); this.emit('fechou'); }
  async trocarTlv(tipo, campos, extra, resposta) {
    const r = this.esperar((t) => t === resposta, 15000);
    r.catch(() => {});
    this.mandar(tipo, { _pd: tlv(campos), ...extra });
    const m = await r;
    if (!Buffer.isBuffer(m?._pd)) throw new Error('Resposta inesperada da Apple TV');
    return semErro(lerTlv(m._pd));
  }
  fechar() { try { this.s?.destroy(); } catch {} }
}

// O pareamento é feito por AirPlay, em pedidos HTTP, e a chave que sai dele vale no canal do controle. No tvOS 26, o
// pareamento pelo próprio canal do controle falha para muita gente (pyatv, relato 2837). Sem X-Apple-Client-Name, a
// tela do código não aparece.
class CanalAirPlay extends EventEmitter {
  constructor(host, porta, nome) { super(); this.host = host; this.porta = porta || 7000; this.nome = nome; this.fila = []; this.on('error', () => {}); }
  abrir(ms = 6000) {
    return new Promise((ok, falha) => {
      const s = (this.s = net.connect({ host: this.host, port: this.porta }));
      const t = setTimeout(() => { s.destroy(); falha(Object.assign(new Error(`A Apple TV (${this.host}) não respondeu`), { foraDoAr: true })); }, ms);
      s.once('connect', () => { clearTimeout(t); s.setNoDelay(true); s.setKeepAlive(true, 15000); ok(); });
      s.on('error', (e) => { clearTimeout(t); falha(traduzir(e, this.host)); });
      s.on('close', () => { for (const f of this.fila.splice(0)) f.falha(new Error('A Apple TV encerrou a conexão')); this.emit('fechou'); });
      let buf = Buffer.alloc(0);
      s.on('data', (d) => {
        buf = Buffer.concat([buf, d]);
        for (;;) {
          const f = buf.indexOf('\r\n\r\n'); if (f < 0) return;
          const cab = buf.subarray(0, f).toString('latin1'), n = +(/^content-length:\s*(\d+)/im.exec(cab)?.[1] || 0);
          if (buf.length < f + 4 + n) return;
          const r = { status: +cab.split(' ')[1], corpo: Buffer.from(buf.subarray(f + 4, f + 4 + n)) };
          buf = buf.subarray(f + 4 + n); this.fila.shift()?.ok(r);
        }
      });
    });
  }
  pedir(caminho, corpo = Buffer.alloc(0), metodo = 'POST', ms = 15000) {
    return new Promise((ok, falha) => {
      if (!this.s || this.s.destroyed) return falha(new Error('A conexão com a Apple TV caiu'));
      const t = setTimeout(() => { falha(new Error('A Apple TV não respondeu')); this.fechar(); }, ms);
      this.fila.push({ ok: (r) => { clearTimeout(t); ok(r); }, falha: (e) => { clearTimeout(t); falha(e); } });
      this.s.write(Buffer.concat([Buffer.from([`${metodo} ${caminho} HTTP/1.1`, `Host: ${this.host}:${this.porta}`, 'User-Agent: AirPlay/320.20', 'Connection: keep-alive', 'X-Apple-HKP: 3',
        `X-Apple-Client-Name: ${this.nome}`, 'Content-Type: application/octet-stream', `Content-Length: ${corpo.length}`, '', ''].join('\r\n')), corpo]));
    });
  }
  async trocarTlv(_tipo, campos) {
    if (campos.some(([k, v]) => k === T.PASSO && v[0] === 1)) {
      // Com "Exigir Senha" ligado, ela aceita o pedido e não mostra número nenhum
      const info = lerPlist((await this.pedir('/info', undefined, 'GET')).corpo);
      if (info?.statusFlags & 0x80) throw Object.assign(new Error('o AirPlay dela pede uma senha e, por isso, os números não aparecem. Nela, em Ajustes › AirPlay e Apple Home, desligue a senha, pareie e ligue de novo'), { status: 409 });
      const r = await this.pedir('/pair-pin-start');
      if (r.status !== 200) throw new Error(`A Apple TV não mostrou o código (resposta ${r.status})`);
    }
    const r = await this.pedir('/pair-setup', tlv(campos));
    if (r.status === 470) throw new Error('A Apple TV não deixou parear: em Ajustes › AirPlay e Apple Home, permita o acesso de quem está na mesma rede');
    if (r.status !== 200) throw new Error(`A Apple TV recusou o pareamento (resposta ${r.status})`);
    return semErro(lerTlv(r.corpo));
  }
  fechar() { try { this.s?.destroy(); } catch {} }
}

// ---------- pareamento: iniciar() faz a Apple TV mostrar 4 números; confirmar(pin) devolve a credencial ----------
export class PareamentoApple {
  constructor(host, nome = 'Calivix', porta = Number(process.env.PORTA_AIRPLAY) || 7000) { this.nome = nome; this.c = new CanalAirPlay(host, porta, nome); this.c.on('fechou', () => { this.encerrado = true; }); }
  async iniciar() {
    await this.c.abrir();
    const r = await this.c.trocarTlv(QUADRO.PS_INICIO, [[T.METODO, [0]], [T.PASSO, [1]]], { _pwTy: 1 }, QUADRO.PS_SEGUE);
    if (!r[T.SAL] || !r[T.CHAVE]) throw new Error('A Apple TV não iniciou o pareamento');
    this.sal = r[T.SAL]; this.B = r[T.CHAVE];
  }
  async confirmar(pin) {
    pin = String(pin || '').replace(/\D/g, '');
    if (pin.length !== 4) throw new Error('Digite os 4 números que aparecem na tela da Apple TV');
    try {
      const a = num(crypto.randomBytes(32)), A = bytes(potencia(G, a, N)), B = bytes(num(this.B));
      if (num(B) % N === 0n) throw new Error('Resposta inválida da Apple TV');
      const x = srpX(this.sal, pin), S = potencia((((num(B) - srpK() * potencia(G, x, N)) % N) + N) % N, a + srpU(A, B) * x, N);
      const K = sha(bytes(S)), { M1, M2 } = srpProvas(this.sal, A, B, K);
      const r = await this.c.trocarTlv(QUADRO.PS_SEGUE, [[T.PASSO, [3]], [T.CHAVE, A], [T.PROVA, M1]], { _pwTy: 1 }, QUADRO.PS_SEGUE);
      if (!r[T.PROVA]?.equals(M2)) throw new Error('A Apple TV não confirmou o código');
      const { privateKey } = crypto.generateKeyPairSync('ed25519');
      const id = Buffer.from(crypto.randomUUID()), ltpk = cruaDe(privateKey);
      const chave = hkdf(K, 'Pair-Setup-Encrypt-Salt', 'Pair-Setup-Encrypt-Info');
      const info = Buffer.concat([hkdf(K, 'Pair-Setup-Controller-Sign-Salt', 'Pair-Setup-Controller-Sign-Info'), id, ltpk]);
      const dentro = tlv([[T.ID, id], [T.CHAVE, ltpk], [T.ASSINATURA, crypto.sign(null, info, privateKey)], [T.NOME, opack({ name: this.nome })]]);
      const f = await this.c.trocarTlv(QUADRO.PS_SEGUE, [[T.PASSO, [5]], [T.CIFRADO, cifrar(chave, nonceTexto('PS-Msg05'), dentro)]], { _pwTy: 1 }, QUADRO.PS_SEGUE);
      const d = lerTlv(decifrar(chave, nonceTexto('PS-Msg06'), f[T.CIFRADO]));
      const doAparelho = Buffer.concat([hkdf(K, 'Pair-Setup-Accessory-Sign-Salt', 'Pair-Setup-Accessory-Sign-Info'), d[T.ID], d[T.CHAVE]]);
      if (!crypto.verify(null, doAparelho, publica('ed25519', d[T.CHAVE]), d[T.ASSINATURA])) throw new Error('A assinatura da Apple TV não confere');
      return { id: id.toString(), chave: privateKey.export({ format: 'jwk' }), tvId: d[T.ID].toString('hex'), tvChave: d[T.CHAVE].toString('hex') };
    } catch (e) { throw e.codigo === 2 ? new Error('Código errado: comece o pareamento de novo') : e; } finally { this.fechar(); }
  }
  fechar() { this.c.fechar(); }
}

// ---------- comandos ----------
const HID = { UP: 1, DOWN: 2, LEFT: 3, RIGHT: 4, BACK: 5, MENU: 5, OK: 6, ENTER: 6, HOME: 7, VOL_UP: 8, VOL_DOWN: 9, PLAY_PAUSE: 14, CH_UP: 15, CH_DOWN: 16, GUIDE: 17 };
const MIDIA = { PLAY: 1, PAUSE: 2, NEXT: 3, PREV: 4 };
// segurar a tecla = avançar ou voltar rápido enquanto apertada; um toque = pular 10 segundos
const BUSCA = { FORWARD: [8, 9, 10], REWIND: [10, 11, -10] };
export const TECLAS_APPLE = [...Object.keys(HID), ...Object.keys(MIDIA), ...Object.keys(BUSCA), 'DEL', 'POWER', 'POWER_ON', 'POWER_OFF', 'APPS', 'CONTROL_CENTER', 'SCREENSAVER'];
const espera = (ms) => new Promise((r) => setTimeout(r, ms));

export class ConexaoApple extends EventEmitter {
  constructor(host, porta, cred, nome = 'Calivix') {
    super(); this.cred = cred; this.nome = nome; this.c = new Canal(host, porta); this.x = crypto.randomInt(0xffff); this.estado = {}; this.pronta = false;
    this.c.on('fechou', () => { this.pronta = false; this.emit('fechou'); });
    this.c.on('mensagem', (t, m) => this._evento(m));
  }
  async conectar() {
    await this.c.abrir();
    try {
      await this._verificar();
      const pubId = 'FF:' + crypto.createHash('sha256').update(this.cred.id).digest('hex').slice(0, 10).match(/../g).join(':').toUpperCase();
      await this.pedir('_systemInfo', { _bf: 0, _cf: 512, _clFl: 128, _i: crypto.createHash('sha256').update(this.cred.id).digest('hex').slice(0, 12),
        _idsID: Buffer.from(this.cred.id), _pubID: pubId, _sf: 256, _sv: '170.18', model: 'iPhone14,3', name: this.nome });
      await this.pedir('_touchStart', { _height: new Real(1000), _tFl: 0, _width: new Real(1000) });
      await this.pedir('_sessionStart', { _srvT: 'com.apple.tvremoteservices', _sid: crypto.randomInt(0xffffffff) });
      // desde o tvOS 26.4, sem isto ele ignora em silêncio a lista de apps e a pergunta se está ligado
      await this.pedir('TVRCSessionStart', { ProtocolVersionKey: '1.2' }, 3000).catch(() => {});
      this.pronta = true;
      this.avisar('_interest', { _regEvents: ['TVSystemStatus'] });
      await this.lerEnergia().catch(() => {});
    } catch (e) { this.fechar(); throw e; }
  }
  async _verificar() {
    const { privateKey } = crypto.generateKeyPairSync('x25519'), minha = cruaDe(privateKey);
    const r = await this.c.trocarTlv(QUADRO.PV_INICIO, [[T.PASSO, [1]], [T.CHAVE, minha]], { _auTy: 4 }, QUADRO.PV_SEGUE);
    const dela = r[T.CHAVE], segredo = crypto.diffieHellman({ privateKey, publicKey: publica('x25519', dela) });
    const chave = hkdf(segredo, 'Pair-Verify-Encrypt-Salt', 'Pair-Verify-Encrypt-Info');
    const d = lerTlv(decifrar(chave, nonceTexto('PV-Msg02'), r[T.CIFRADO]));
    if (d[T.ID].toString('hex') !== this.cred.tvId || !crypto.verify(null, Buffer.concat([dela, d[T.ID], minha]), publica('ed25519', Buffer.from(this.cred.tvChave, 'hex')), d[T.ASSINATURA])) {
      throw new Error('Quem respondeu neste endereço não é a Apple TV pareada');
    }
    const id = Buffer.from(this.cred.id);
    const ass = crypto.sign(null, Buffer.concat([minha, id, dela]), crypto.createPrivateKey({ key: this.cred.chave, format: 'jwk' }));
    try { await this.c.trocarTlv(QUADRO.PV_SEGUE, [[T.PASSO, [3]], [T.CIFRADO, cifrar(chave, nonceTexto('PV-Msg03'), tlv([[T.ID, id], [T.ASSINATURA, ass]]))]], {}, QUADRO.PV_SEGUE); }
    catch (e) { throw e.codigo ? Object.assign(new Error('A Apple TV não reconhece o Calivix: pareie de novo'), { naoPareado: true }) : e; }
    this.c.cifrarCom(hkdf(segredo, '', 'ClientEncrypt-main'), hkdf(segredo, '', 'ServerEncrypt-main'));
  }
  async pedir(nome, conteudo = {}, ms = 6000) {
    const x = (this.x = (this.x + 1) & 0xffffffff);
    const r = this.c.esperar((t, m) => m?._x === x && m._t === 3, ms); r.catch(() => {});
    this.c.mandar(QUADRO.OPACK, { _i: nome, _t: 2, _c: conteudo, _x: x });
    const m = await r;
    if (m._em) throw Object.assign(new Error(`A Apple TV recusou o comando (${m._em})`), { recusado: true });
    return m._c || {};
  }
  avisar(nome, conteudo) { this.x = (this.x + 1) & 0xffffffff; this.c.mandar(QUADRO.OPACK, { _i: nome, _t: 1, _c: conteudo, _x: this.x }); }
  _evento(m) { if (m?._i === 'TVSystemStatus') this._energia(m._c?.state); }
  _energia(s) { if (!Number.isInteger(s) || s < 1) return; const ligada = s !== 1; if (this.estado.ligada !== ligada) { this.estado.ligada = ligada; this.emit('estado', { ligada }); } }
  async lerEnergia() { const r = await this.pedir('FetchAttentionState', {}, 3000); this._energia(r.state); return this.estado.ligada; }
  _hid(n, baixo) { return this.pedir('_hidC', { _hBtS: baixo ? 1 : 2, _hidC: n }); }
  async _toque(n) { await this._hid(n, true); await espera(30); await this._hid(n, false); }
  async tecla(nome, acao = 'curto') {
    if (HID[nome]) return acao === 'curto' ? this._toque(HID[nome]) : this._hid(HID[nome], acao === 'apertar');
    if (BUSCA[nome]) {
      const [inicio, fim, salto] = BUSCA[nome];
      return this.pedir('_mcc', acao === 'curto' ? { _mcc: 7, _skpS: new Real(salto) } : { _mcc: acao === 'apertar' ? inicio : fim });
    }
    if (acao === 'soltar') return;
    // Apagar: uma letra no campo de texto; sem o teclado na tela, é Voltar (como no controle infravermelho)
    if (nome === 'DEL') { const t = await this._teclado(); return t ? this._digitar(t, { deletionCount: 1 }) : this._toque(5); }
    if (MIDIA[nome]) return this.pedir('_mcc', { _mcc: MIDIA[nome] });
    if (nome === 'POWER') { await this.lerEnergia().catch(() => {}); nome = this.estado.ligada === false ? 'POWER_ON' : 'POWER_OFF'; }
    if (nome === 'POWER_ON') return this._toque(13);
    if (nome === 'POWER_OFF') return this._toque(12);
    if (nome === 'SCREENSAVER') return this._toque(11);
    if (nome === 'APPS') { await this._toque(7); await espera(120); return this._toque(7); } // Início duas vezes: os apps abertos
    if (nome === 'CONTROL_CENTER') { await this._hid(7, true); await espera(1100); return this._hid(7, false); } // segurar Início
    throw Object.assign(new Error('A Apple TV não tem essa tecla'), { status: 400 });
  }
  async apps() { const r = await this.pedir('FetchLaunchableApplicationsEvent', {}); return Object.entries(r).map(([pacote, nome]) => ({ pacote, nome: String(nome) })).sort((a, b) => a.nome.localeCompare(b.nome, 'pt')); }
  abrir(app) { return this.pedir('_launchApp', /:\/\//.test(app) ? { _urlS: app } : { _bundleID: app }); }
  // Texto no campo com o foco (o teclado precisa estar aberto na tela da Apple TV)
  async _teclado() {
    await this.pedir('_tiStop', {}).catch(() => {});
    const r = await this.pedir('_tiStart', {});
    return Buffer.isBuffer(r._tiD) && r._tiD.length > 40 ? uuidDaSessao(lerPlist(r._tiD)) : null;
  }
  _digitar(sessao, saida) { this.avisar('_tiC', { _tiV: 1, _tiD: operacaoTexto(sessao, saida) }); }
  async texto(s) {
    const t = await this._teclado();
    if (!t) throw Object.assign(new Error('Abra antes um campo de texto na Apple TV (o teclado precisa estar na tela)'), { status: 409 });
    this._digitar(t, { insertionText: s });
  }
  fechar() { this.pronta = false; this.c.fechar(); }
}

// ---------- plist binário (só o que o teclado usa) ----------
export class Uid { constructor(n) { this.n = n; } }
export function lerPlist(b) {
  if (b.subarray(0, 6).toString() !== 'bplist') throw new Error('plist inválido');
  const f = b.length - 32, tamO = b[f + 6], tamR = b[f + 7], qtd = Number(b.readBigUInt64BE(f + 8)), raiz = Number(b.readBigUInt64BE(f + 16)), tab = Number(b.readBigUInt64BE(f + 24));
  const pos = Array.from({ length: qtd }, (_, i) => b.readUIntBE(tab + i * tamO, tamO)), prontos = [];
  const um = (i) => {
    if (i in prontos) return prontos[i];
    let o = pos[i]; const t = b[o] >> 4; let n = b[o++] & 15;
    if (n === 15 && t >= 4 && t !== 8) { const k = 1 << (b[o++] & 15); n = b.readUIntBE(o, k); o += k; }
    const refs = (q, de = o) => Array.from({ length: q }, (_, j) => b.readUIntBE(de + j * tamR, tamR));
    if (t === 0) return (prontos[i] = n === 9 ? true : n === 8 ? false : null);
    if (t === 1) return (prontos[i] = (1 << n) <= 6 ? b.readUIntBE(o, 1 << n) : Number(b.readBigInt64BE(o + (1 << n) - 8)));
    if (t === 2) return (prontos[i] = n === 2 ? b.readFloatBE(o) : b.readDoubleBE(o));
    if (t === 4) return (prontos[i] = Buffer.from(b.subarray(o, o + n)));
    if (t === 5) return (prontos[i] = b.subarray(o, o + n).toString('latin1'));
    if (t === 6) return (prontos[i] = Buffer.from(b.subarray(o, o + 2 * n)).swap16().toString('utf16le'));
    if (t === 8) return (prontos[i] = new Uid(b.readUIntBE(o, n + 1)));
    if (t === 10) { const l = (prontos[i] = []); for (const r of refs(n)) l.push(um(r)); return l; }
    if (t === 13) { const m = (prontos[i] = {}); const k = refs(n), v = refs(n, o + n * tamR); k.forEach((x, j) => { m[um(x)] = um(v[j]); }); return m; }
    return null;
  };
  return um(raiz);
}
export function escreverPlist(raiz) {
  const objs = [];
  const cab = (t, n) => (n < 15 ? Buffer.from([(t << 4) | n]) : Buffer.concat([Buffer.from([(t << 4) | 15, 0x12]), (() => { const x = Buffer.alloc(4); x.writeUInt32BE(n); return x; })()]));
  const ref = (i) => { const x = Buffer.alloc(2); x.writeUInt16BE(i); return x; };
  const por = (v) => {
    const i = objs.push(null) - 1;
    if (v instanceof Uid) objs[i] = Buffer.from([0x80, v.n]);
    else if (typeof v === 'number') { const x = Buffer.alloc(5); x[0] = 0x12; x.writeUInt32BE(v, 1); objs[i] = x; }
    else if (Buffer.isBuffer(v)) objs[i] = Buffer.concat([cab(4, v.length), v]);
    else if (typeof v === 'string') objs[i] = /^[\x00-\x7f]*$/.test(v) ? Buffer.concat([cab(5, v.length), Buffer.from(v, 'latin1')]) : Buffer.concat([cab(6, v.length), Buffer.from(v, 'utf16le').swap16()]);
    else if (Array.isArray(v)) { const r = v.map(por); objs[i] = Buffer.concat([cab(10, r.length), ...r.map(ref)]); }
    else { const k = Object.keys(v).map(por), x = Object.values(v).map(por); objs[i] = Buffer.concat([cab(13, k.length), ...k.map(ref), ...x.map(ref)]); }
    return i;
  };
  por(raiz);
  let o = 8; const tab = Buffer.concat(objs.map((b) => { const x = Buffer.alloc(4); x.writeUInt32BE(o); o += b.length; return x; }));
  const fim = Buffer.alloc(32); fim[6] = 4; fim[7] = 2; fim.writeBigUInt64BE(BigInt(objs.length), 8); fim.writeBigUInt64BE(BigInt(o), 24);
  return Buffer.concat([Buffer.from('bplist00'), ...objs, tab, fim]);
}
function uuidDaSessao(p) {
  const l = p?.$objects, s = l?.[p.$top?.sessionUUID?.n], x = Buffer.isBuffer(s) ? s : s?.['NS.uuidbytes'];
  const v = x instanceof Uid ? l[x.n] : x;
  return Buffer.isBuffer(v) && v.length === 16 ? v : null;
}
function operacaoTexto(sessao, { insertionText, deletionCount }) {
  const id = (n) => new Uid(n), classe = (n) => ({ $classname: n, $classes: [n, 'NSObject'] });
  return escreverPlist({ $version: 100000, $archiver: 'RTIKeyedArchiver', $top: { textOperations: id(1) }, $objects: ['$null',
    { keyboardOutput: id(2), $class: id(7), targetSessionUUID: id(5) }, { ...(deletionCount ? { deletionCount } : { insertionText: id(3) }), $class: id(4) }, insertionText || '',
    classe('TIKeyboardOutput'), { 'NS.uuidbytes': sessao, $class: id(6) }, classe('NSUUID'), classe('RTITextOperations')] });
}

// ---------- descoberta ----------
const SERVICO = '_companion-link._tcp.local';
function lerNome(b, o) {
  const p = []; let fim = null;
  for (let voltas = 0; voltas < 64; voltas++) {
    const n = b[o]; if (n === undefined) break;
    if (n === 0) { o++; break; }
    if ((n & 0xc0) === 0xc0) { fim ??= o + 2; o = ((n & 0x3f) << 8) | b[o + 1]; continue; }
    p.push(b.subarray(o + 1, o + 1 + n).toString()); o += 1 + n;
  }
  return [p, fim ?? o];
}
export function lerMdns(b) {
  let o = 12; const r = [];
  for (let i = 0; i < b.readUInt16BE(4); i++) o = lerNome(b, o)[1] + 4;
  const total = b.readUInt16BE(6) + b.readUInt16BE(8) + b.readUInt16BE(10);
  for (let i = 0; i < total && o < b.length; i++) {
    const [nome, d] = lerNome(b, o); const tipo = b.readUInt16BE(d), n = b.readUInt16BE(d + 8), de = d + 10; o = de + n;
    if (tipo === 33) r.push({ nome, tipo: 'SRV', porta: b.readUInt16BE(de + 4) });
    if (tipo === 16) { const t = {}; for (let q = de; q < o;) { const k = b[q], s = b.subarray(q + 1, q + 1 + k).toString(), j = s.indexOf('='); if (j > 0) t[s.slice(0, j)] = s.slice(j + 1); q += 1 + k; } r.push({ nome, tipo: 'TXT', txt: t }); }
  }
  return r;
}
// Nome comercial de cada modelo
const MODELOS = { 'AppleTV5,3': 'Apple TV HD', 'AppleTV6,2': 'Apple TV 4K (1ª geração)', 'AppleTV11,1': 'Apple TV 4K (2ª geração)', 'AppleTV14,1': 'Apple TV 4K (3ª geração)' };
export async function procurarApple({ redes = [], ips = [], ms = 2500, porta = Number(process.env.PORTA_MDNS) || 5353 } = {}) {
  const s = dgram.createSocket('udp4');
  await new Promise((ok, falha) => { s.once('error', falha); s.bind(0, ok); });
  s.on('error', () => {});
  const p = Buffer.concat([Buffer.from([0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]), ...SERVICO.split('.').map((x) => Buffer.concat([Buffer.from([x.length]), Buffer.from(x)])), Buffer.from([0, 0, 12, 0, 1])]);
  const achados = new Map();
  s.on('message', (m, de) => {
    try {
      const l = lerMdns(m).filter((r) => r.nome.includes('_companion-link'));
      const t = l.find((r) => r.tipo === 'TXT')?.txt, srv = l.find((r) => r.tipo === 'SRV');
      if (!srv || !/^AppleTV/.test(t?.rpMd || '')) return; // Macs, iPads e HomePods também anunciam o serviço
      achados.set(de.address, { ip: de.address, porta: srv.porta, nome: srv.nome[0], modelo: MODELOS[t.rpMd] || t.rpMd, serie: t.rpMRtID || t.rpHN || srv.nome[0] });
    } catch {}
  });
  const destinos = new Set(ips);
  for (const r of redes) for (let i = 1; i < 255; i++) destinos.add(`${r}.${i}`);
  for (let v = 0; v < 2; v++) { for (const d of destinos) s.send(p, porta, d, () => {}); await espera(v ? ms : 500); }
  s.close();
  return [...achados.values()];
}
