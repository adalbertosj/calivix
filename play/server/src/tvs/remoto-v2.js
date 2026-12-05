// Android TV Remote v2: o protocolo do app Google TV (o serviço com.google.android.tv.remote.service da TV).
// Não precisa de depuração ADB e responde na hora. Duas portas, ambas TLS com o certificado do cliente:
//   6467 — pareamento: a TV mostra um código de 6 caracteres hexadecimais; o segredo é o SHA-256 do módulo e
//          do expoente RSA dos dois certificados mais os 4 últimos caracteres do código (os 2 primeiros servem
//          de conferência: são o primeiro byte do segredo);
//   6466 — comandos: teclas, abrir apps por link, avisos da TV (ligada, volume, app em uso) e ping a cada ~5 s.
// As mensagens são protobuf (polo.proto e remotemessage.proto), cada uma precedida do tamanho em varint;
// aqui o protobuf é feito à mão (só os campos usados), para o servidor continuar sem dependências.
import crypto from 'node:crypto';
import tls from 'node:tls';
import { EventEmitter } from 'node:events';

export const PORTA_COMANDOS = 6466;
export const PORTA_PAREAMENTO = 6467;
// PING | KEY | IME | POWER | VOLUME | APP_LINK
const RECURSOS = 1 | 2 | 4 | 32 | 64 | 512;

// Teclas: os números são os KEYCODE_* do Android (o enum RemoteKeyCode usa os mesmos valores).
export const TECLAS = {
  UP: 19, DOWN: 20, LEFT: 21, RIGHT: 22, OK: 23, BACK: 4, HOME: 3, MENU: 82, SETTINGS: 176,
  VOL_UP: 24, VOL_DOWN: 25, MUTE: 164, POWER: 26, PLAY_PAUSE: 85, STOP: 86, NEXT: 87, PREV: 88, REWIND: 89, FORWARD: 90,
  CH_UP: 166, CH_DOWN: 167, GUIDE: 172, INFO: 165, INPUT: 178, SEARCH: 84, ASSIST: 219, CAPTIONS: 175, DEL: 67, ENTER: 66,
  NUM_0: 7, NUM_1: 8, NUM_2: 9, NUM_3: 10, NUM_4: 11, NUM_5: 12, NUM_6: 13, NUM_7: 14, NUM_8: 15, NUM_9: 16,
};
const DIRECAO = { apertar: 1, soltar: 2, curto: 3 };

// ---------- protobuf mínimo ----------
function varint(n) {
  const out = []; let v = BigInt(n);
  if (v < 0n) v &= (1n << 64n) - 1n;
  do { let b = Number(v & 0x7fn); v >>= 7n; if (v) b |= 0x80; out.push(b); } while (v);
  return Buffer.from(out);
}
// campos: [[numero, valor], ...]; valor: número/booleano (varint), texto/Buffer (bytes) ou outra lista (mensagem)
export function codificar(campos) {
  const partes = [];
  for (const [num, v] of campos) {
    if (v === undefined || v === null) continue;
    if (typeof v === 'number' || typeof v === 'boolean') { partes.push(varint(num << 3), varint(Number(v))); continue; }
    const b = Array.isArray(v) ? codificar(v) : Buffer.from(v);
    partes.push(varint((num << 3) | 2), varint(b.length), b);
  }
  return Buffer.concat(partes);
}
function lerVarint(b, o) {
  let v = 0n, s = 0n, i = o;
  for (;;) { if (i >= b.length) return null; const x = b[i++]; v |= BigInt(x & 0x7f) << s; s += 7n; if (!(x & 0x80)) break; }
  return { v, o: i };
}
// Devolve { numero: [valores] } (varint vira Number; bytes ficam Buffer, para decodificar de novo se for mensagem)
export function decodificar(b) {
  const out = {}; let o = 0;
  while (o < b.length) {
    const ch = lerVarint(b, o); if (!ch) break; o = ch.o;
    const num = Number(ch.v >> 3n), tipo = Number(ch.v & 7n);
    let val;
    if (tipo === 0) { const r = lerVarint(b, o); if (!r) break; val = Number(BigInt.asIntN(64, r.v)); o = r.o; }
    else if (tipo === 2) { const r = lerVarint(b, o); if (!r) break; const n = Number(r.v); val = b.subarray(r.o, r.o + n); o = r.o + n; }
    else if (tipo === 5) { val = b.readUInt32LE(o); o += 4; }
    else if (tipo === 1) { val = b.readBigUInt64LE(o); o += 8; }
    else break;
    (out[num] ||= []).push(val);
  }
  return out;
}
const um = (m, n) => m?.[n]?.[0];
const sub = (m, n) => { const v = m?.[n]?.[0]; return Buffer.isBuffer(v) ? decodificar(v) : null; };

// Separa as mensagens que chegam pelo TLS (tamanho em varint + mensagem).
function leitor(aoMsg) {
  let buf = Buffer.alloc(0);
  return (dados) => {
    buf = Buffer.concat([buf, dados]);
    for (;;) {
      const t = lerVarint(buf, 0); if (!t) return;
      const n = Number(t.v); if (buf.length < t.o + n) return;
      const msg = buf.subarray(t.o, t.o + n); buf = buf.subarray(t.o + n);
      aoMsg(decodificar(msg));
    }
  };
}
const quadro = (campos) => { const m = codificar(campos); return Buffer.concat([varint(m.length), m]); };

// ---------- chave própria do controle (RSA 2048, guardada no banco do servidor) ----------
export function novaChaveRemoto() {
  const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048, publicExponent: 65537 });
  return privateKey.export({ format: 'jwk' });
}
const semZerosAEsquerda = (b) => { let i = 0; while (i < b.length - 1 && b[i] === 0) i++; return b.subarray(i); };
const hexParaBytes = (h) => { h = String(h).replace(/^0x/i, ''); if (h.length % 2) h = '0' + h; return semZerosAEsquerda(Buffer.from(h, 'hex')); };

function conectarTls(host, porta, cred, ms = 6000) {
  return new Promise((ok, falha) => {
    const s = tls.connect({ host, port: porta, cert: cred.cert, key: cred.key, rejectUnauthorized: false });
    const t = setTimeout(() => { s.destroy(); falha(new Error(`${host} não respondeu na porta ${porta}`)); }, ms);
    s.once('secureConnect', () => { clearTimeout(t); s.setNoDelay(true); ok(s); });
    s.once('error', (e) => { clearTimeout(t); falha(traduzir(e, host, porta)); });
  });
}
function traduzir(e, host, porta) {
  if (e.code === 'ECONNREFUSED') return new Error(`A TV em ${host} recusou a porta ${porta}: o "controle pelo celular" (Android TV Remote) está desligado nela`);
  if (['EHOSTUNREACH', 'ENETUNREACH', 'ETIMEDOUT', 'EHOSTDOWN'].includes(e.code)) return new Error(`${host} não está alcançável`);
  if (e.code === 'ECONNRESET' || /alert|handshake|certificate/i.test(e.message)) return Object.assign(new Error('A TV não reconhece o Calivix: pareie de novo'), { naoPareado: true });
  return e;
}

// ---------- pareamento (porta 6467) ----------
// const p = new Pareamento(host, cred, jwk); await p.iniciar();  (a TV mostra o código)  await p.confirmar('A1B2C3')
export class Pareamento {
  constructor(host, cred, jwk, nome = 'Calivix', porta = PORTA_PAREAMENTO) { this.host = host; this.porta = porta; this.cred = cred; this.jwk = jwk; this.nome = nome; this.fila = []; this.espera = null; }
  _proxima(ms = 15000) {
    if (this.fila.length) return Promise.resolve(this.fila.shift());
    if (this.encerrado) return Promise.reject(new Error('A TV encerrou o pareamento'));
    return new Promise((ok, falha) => {
      const t = setTimeout(() => { this.espera = null; falha(new Error('A TV parou de responder durante o pareamento')); }, ms);
      this.espera = { ok: (m) => { clearTimeout(t); ok(m); }, falha: (e) => { clearTimeout(t); falha(e); } };
    });
  }
  async _trocar(campos, esperado) {
    this.s.write(quadro([[1, 2], [2, 200], ...campos]));
    const m = await this._proxima();
    const st = um(m, 2);
    if (st !== 200) throw new Error(st === 402 ? 'Código errado: confira o código mostrado na TV' : `A TV recusou o pareamento (situação ${st})`);
    if (esperado && !m[esperado]) throw new Error('Resposta inesperada da TV no pareamento');
    return m;
  }
  async iniciar() {
    this.s = await conectarTls(this.host, this.porta, this.cred);
    this.s.on('data', leitor((m) => { if (this.espera) { const e = this.espera; this.espera = null; e.ok(m); } else this.fila.push(m); }));
    const fim = (e) => { this.encerrado = true; if (this.espera) { const x = this.espera; this.espera = null; x.falha(e instanceof Error ? e : new Error('A TV encerrou o pareamento')); } };
    this.s.on('close', fim); this.s.on('error', fim);
    const peer = this.s.getPeerCertificate();
    this.servidor = { n: hexParaBytes(peer.modulus || ''), e: hexParaBytes(peer.exponent || '0x10001') };
    if (this.servidor.n.length < 64) throw new Error('A TV não mandou um certificado RSA');
    await this._trocar([[10, [[1, 'atvremote'], [2, this.nome]]]], 11);
    // código hexadecimal de 6 símbolos; o Calivix é quem digita (papel de entrada)
    await this._trocar([[20, [[1, [[1, 3], [2, 6]]], [3, 1]]]], 20);
    await this._trocar([[30, [[1, [[1, 3], [2, 6]]], [2, 1]]]], 31);
    this.aberto = Date.now();
  }
  async confirmar(codigo) {
    const c = String(codigo || '').trim().toUpperCase().replace(/[^0-9A-F]/g, '');
    if (c.length !== 6) throw new Error('O código da TV tem 6 caracteres (números e letras de A a F)');
    const n = Buffer.from(this.jwk.n, 'base64url'), e = Buffer.from(this.jwk.e, 'base64url');
    const segredo = crypto.createHash('sha256')
      .update(semZerosAEsquerda(n)).update(semZerosAEsquerda(e))
      .update(this.servidor.n).update(this.servidor.e)
      .update(Buffer.from(c.slice(2), 'hex')).digest();
    if (segredo[0] !== parseInt(c.slice(0, 2), 16)) throw new Error('Código errado: confira o código mostrado na TV');
    await this._trocar([[40, [[1, segredo]]]], 41);
    this.fechar();
  }
  fechar() { try { this.s?.end(); this.s?.destroy(); } catch {} }
}

// ---------- comandos (porta 6466) ----------
// Eventos: 'estado' ({ ligada, volume, mudo, volumeMax, app }), 'pronto', 'fechou' (Error|null)
export class ConexaoRemoto extends EventEmitter {
  constructor(host, cred, { modelo = 'Calivix', fabricante = 'Calivix', porta = PORTA_COMANDOS } = {}) {
    super(); this.host = host; this.porta = porta; this.cred = cred; this.info = { modelo, fabricante };
    this.estado = { ligada: null, volume: null, mudo: null, volumeMax: null, app: null };
    this.pronta = false;
  }
  async conectar() {
    this.s = await conectarTls(this.host, this.porta, this.cred);
    const pronto = new Promise((ok, falha) => {
      this._ok = ok; this._falha = falha;
      setTimeout(() => { if (!this.pronta) { falha(new Error('A TV não completou a conexão do controle')); this.fechar(); } }, 8000);
    });
    this.s.on('data', leitor((m) => { try { this._msg(m); } catch (e) { this.fechar(e); } }));
    this.s.on('error', (e) => { this.erro ||= traduzir(e, this.host, this.porta); });
    this.s.on('close', () => {
      this.pronta = false; clearInterval(this.vigia);
      // a TV fecha logo depois do TLS quando não conhece o certificado
      const e = this.erro || (this._ok ? Object.assign(new Error('A TV não reconhece o Calivix: pareie de novo'), { naoPareado: true }) : new Error('A TV encerrou a conexão do controle'));
      this._falha?.(e); this._ok = this._falha = null;
      this.emit('fechou', e);
    });
    this.ultimoSinal = Date.now();
    // a TV manda ping a cada ~5 s; 20 s sem nada é conexão morta (ex.: TV tirada da tomada)
    this.vigia = setInterval(() => { if (Date.now() - this.ultimoSinal > 20000) this.fechar(new Error('A TV parou de responder')); }, 5000);
    await pronto;
    return this;
  }
  _enviar(campos) { if (!this.s || this.s.destroyed) throw new Error('Sem conexão com a TV'); this.s.write(quadro(campos)); }
  _msg(m) {
    this.ultimoSinal = Date.now();
    if (m[1]) { // remote_configure: a TV diz o que tem; respondemos com o que usamos e quem somos
      this._enviar([[1, [[1, RECURSOS], [2, [[1, this.info.modelo], [2, this.info.fabricante], [3, 1], [4, '1'], [5, 'atvremote'], [6, '1.0.0']]]]]]);
    }
    if (m[2]) {
      this._enviar([[2, [[1, RECURSOS]]]]);
      if (!this.pronta) { this.pronta = true; this._ok?.(); this._ok = this._falha = null; this.emit('pronto'); }
    }
    if (m[8]) { const p = sub(m, 8); this._enviar([[9, [[1, um(p, 1) || 0]]]]); }
    if (m[3]) this.emit('erro-tv', sub(m, 3));
    let mudou = false;
    if (m[40]) { const r = sub(m, 40); this.estado.ligada = !!um(r, 1); mudou = true; }
    if (m[50]) { const v = sub(m, 50); this.estado.volumeMax = um(v, 6) ?? this.estado.volumeMax; this.estado.volume = um(v, 7) ?? 0; this.estado.mudo = !!um(v, 8); mudou = true; }
    if (m[20]) { const ime = sub(m, 20); const app = sub(ime, 1); const pac = um(app, 12); if (pac) { this.estado.app = pac.toString(); mudou = true; } }
    if (mudou) this.emit('estado', { ...this.estado });
  }
  tecla(nome, acao = 'curto') {
    const k = TECLAS[nome] ?? (/^\d+$/.test(String(nome)) ? Number(nome) : null);
    if (!k) throw new Error('Tecla desconhecida: ' + nome);
    this._enviar([[10, [[1, k], [2, DIRECAO[acao] || 3]]]]);
  }
  // pacote (com.netflix.ninja) ou link (https://www.youtube.com/...)
  abrir(app) {
    const link = /:\/\//.test(app) ? app : `market://launch?id=${app}`;
    this._enviar([[90, [[1, link]]]]);
  }
  fechar(e) { this.erro ||= e; clearInterval(this.vigia); try { this.s?.destroy(); } catch {} }
}
