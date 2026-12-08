// Broadlink (RM Mini 3, RM4…): emissor de infravermelho na rede de casa, para controlar aparelhos que não têm
// rede nem HDMI-CEC (receptor de TV a cabo, por exemplo). Protocolo local do Broadlink, por UDP na porta 80, sem a
// nuvem do fabricante: o aparelho precisa estar livre ("Bloquear dispositivo" desligado no app BroadLink, ou
// configurado sem o app). Aprende o sinal de uma tecla do controle original e repete esse sinal depois.
import crypto from 'node:crypto';
import dgram from 'node:dgram';

const CHAVE = Buffer.from('097628343fe99e23765c1513accf8b02', 'hex');
const IV = Buffer.from('562e17996d093d28ddb3ba695a2e6f58', 'hex');
const soma = (b) => { let s = 0xbeaf; for (const x of b) s += x; return s & 0xffff; };
const macTexto = (b) => [...b].reverse().map((x) => x.toString(16).padStart(2, '0')).join(':');
const macBytes = (s) => Buffer.from(String(s).replace(/[^0-9a-f]/gi, ''), 'hex').reverse();
const espera = (ms) => new Promise((r) => setTimeout(r, ms));

function aes(chave, cifrar, dados) {
  const c = (cifrar ? crypto.createCipheriv : crypto.createDecipheriv)('aes-128-cbc', chave, IV);
  c.setAutoPadding(false);
  return Buffer.concat([c.update(dados), c.final()]);
}

// Procura os Broadlink: pacote de descoberta para o broadcast e, um por um, para os endereços das redes dadas
// (ex.: "192.168.0"). Um por um porque o servidor roda num contêiner, onde o broadcast não chega à rede de casa.
export async function procurar({ redes = [], ips = [], ms = 2500 } = {}) {
  const s = dgram.createSocket('udp4');
  await new Promise((ok, falha) => { s.once('error', falha); s.bind(0, ok); });
  s.setBroadcast(true);
  const p = Buffer.alloc(0x30);
  const agora = new Date();
  p.writeInt32LE(Math.round(-agora.getTimezoneOffset() / 60), 0x08);
  p.writeUInt16LE(agora.getFullYear(), 0x0c);
  p[0x0e] = agora.getMinutes(); p[0x0f] = agora.getHours(); p[0x10] = agora.getFullYear() % 100;
  p[0x11] = agora.getDay() || 7; p[0x12] = agora.getDate(); p[0x13] = agora.getMonth() + 1;
  p.writeUInt16LE(s.address().port, 0x1c);
  p[0x26] = 6;
  p.writeUInt16LE(soma(p), 0x20);
  const achados = new Map();
  s.on('message', (m, de) => {
    if (m.length < 0x80) return;
    achados.set(de.address, {
      ip: de.address, mac: macTexto(m.subarray(0x3a, 0x40)), tipo: m.readUInt16LE(0x34),
      nome: m.subarray(0x40, 0x7f).toString('utf8').split('\0')[0], travado: !!m[0x7f],
    });
  });
  const destinos = new Set(['255.255.255.255', ...ips]);
  for (const r of redes) { destinos.add(r + '.255'); for (let i = 1; i < 255; i++) destinos.add(`${r}.${i}`); }
  for (let volta = 0; volta < 2; volta++) {
    for (const d of destinos) s.send(p, 80, d, () => {});
    await espera(volta ? ms : 400);
  }
  s.close();
  return [...achados.values()];
}

export class Broadlink {
  constructor({ ip, mac, tipo = 0x2737 }) {
    this.ip = ip; this.mac = macBytes(mac); this.tipo = tipo;
    this.chave = CHAVE; this.id = Buffer.alloc(4); this.conta = crypto.randomInt(0xffff); this.autenticado = false;
    this.fila = Promise.resolve();
  }
  async socket() {
    if (this.s) return this.s;
    const s = dgram.createSocket('udp4');
    await new Promise((ok, falha) => { s.once('error', falha); s.bind(0, ok); });
    s.on('error', () => {});
    s.unref();
    return (this.s = s);
  }
  fechar() { try { this.s?.close(); } catch {} this.s = null; this.autenticado = false; }

  // Um pacote por vez (o Broadlink responde em ordem e o contador de pacotes precisa casar).
  pedir(cmd, carga, ms = 2500) {
    const p = this.fila.then(() => this.pedirJa(cmd, carga, ms));
    this.fila = p.catch(() => {});
    return p;
  }
  async pedirJa(cmd, carga, ms) {
    const s = await this.socket();
    this.conta = (this.conta + 1) & 0xffff;
    const dados = Buffer.alloc(Math.ceil(carga.length / 16) * 16 || 16); carga.copy(dados);
    const h = Buffer.alloc(0x38);
    Buffer.from('5aa5aa555aa5aa55', 'hex').copy(h);
    h.writeUInt16LE(this.tipo, 0x24); h[0x26] = cmd; h.writeUInt16LE(this.conta, 0x28);
    this.mac.copy(h, 0x2a); this.id.copy(h, 0x30); h.writeUInt16LE(soma(dados), 0x34);
    const pacote = Buffer.concat([h, aes(this.chave, true, dados)]);
    pacote.writeUInt16LE(soma(pacote), 0x20);
    const conta = this.conta;
    return new Promise((ok, falha) => {
      const fim = (f) => { clearTimeout(t); s.off('message', ouvir); f(); };
      const t = setTimeout(() => fim(() => falha(Object.assign(new Error('O Broadlink não respondeu'), { semResposta: true }))), ms);
      const ouvir = (m) => {
        if (m.length < 0x38 || m.readUInt16LE(0x28) !== conta) return;
        const erro = m.readInt16LE(0x22);
        const resp = m.length > 0x38 ? aes(this.chave, false, m.subarray(0x38)) : Buffer.alloc(0);
        fim(() => ok({ erro, resp }));
      };
      s.on('message', ouvir);
      s.send(pacote, 80, this.ip, (e) => { if (e) fim(() => falha(e)); });
    });
  }
  async autenticar() {
    this.chave = CHAVE; this.id = Buffer.alloc(4);
    const c = Buffer.alloc(0x50);
    c.fill(0x31, 0x04, 0x14); c[0x1e] = 1; c[0x2d] = 1; Buffer.from('Calivix').copy(c, 0x30);
    const { erro, resp } = await this.pedir(0x65, c);
    if (erro) throw new Error(erro === -7 ? 'O Broadlink está bloqueado: desligue "Bloquear dispositivo" no app BroadLink' : `O Broadlink recusou a conexão (erro ${erro})`);
    this.id = Buffer.from(resp.subarray(0, 4)); this.chave = Buffer.from(resp.subarray(4, 20));
    this.autenticado = true;
  }
  // Comando de infravermelho (0x6a): autentica antes, se preciso, e de novo se a sessão tiver caído.
  async comando(carga, ms) {
    if (!this.autenticado) await this.autenticar();
    let r = await this.pedir(0x6a, carga, ms);
    if (r.erro === -7 || r.erro === -4) { await this.autenticar(); r = await this.pedir(0x6a, carga, ms); }
    return r;
  }
  // Sinal no formato do Broadlink (texto hexadecimal), como foi aprendido
  async enviar(hex) {
    const sinal = Buffer.from(hex, 'hex');
    const c = Buffer.alloc(4 + sinal.length); c[0] = 0x02; sinal.copy(c, 4);
    const { erro } = await this.comando(c);
    if (erro) throw new Error(`O Broadlink não emitiu o sinal (erro ${erro})`);
  }
  // Entra no modo de aprender (a luz acende) e espera alguém apertar a tecla no controle original.
  async aprender(ms = 25000, cancelado = () => false) {
    await this.comando(Buffer.from([0x03, 0, 0, 0]));
    const fim = Date.now() + ms;
    while (Date.now() < fim && !cancelado()) {
      await espera(700);
      const { erro, resp } = await this.comando(Buffer.from([0x04, 0, 0, 0]));
      if (!erro && resp.length > 8) {
        // resposta: 4 bytes de cabeçalho e o sinal (0x26 = infravermelho), com o tamanho em [2..3]
        const sinal = resp.subarray(4);
        const tam = sinal.length >= 4 ? sinal.readUInt16LE(2) + 4 : sinal.length;
        return sinal.subarray(0, Math.min(tam, sinal.length)).toString('hex');
      }
    }
    return null;
  }
}
