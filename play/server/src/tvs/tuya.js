// Emissor infravermelho Tuya (Geonav, Smart Life, Tuya Smart…), o segundo tipo de emissor do Calivix Remote.
//
// O caminho escolhido: a nuvem da Tuya só para achar o emissor na conta e pegar a chave local dele (uma vez);
// ensinar e enviar teclas vão direto ao emissor pela rede de casa, no protocolo local da Tuya (3.3). Assim a
// tecla chega em ~100 ms, funciona sem internet e não gasta a cota de pedidos da conta gratuita da Tuya.
//
// A conta: um projeto na plataforma de desenvolvedores da Tuya (iot.tuya.com), com a conta do app Smart Life
// ligada a ele; o Calivix guarda o Access ID e o Access Secret (o mesmo projeto do OmniView serve).
//
// Protocolo local 3.3, no essencial (o mesmo da tomada do Benilab):
//   quadro = 000055aa | sequência | comando | tamanho | carga | crc32 | 0000aa55
//   carga  = AES-128-ECB(chave local, JSON); no comando de controle (7), "3.3" + 12 bytes zerados na frente.
// O emissor infravermelho tem dois jeitos de ser comandado (os dois aparecem nos aparelhos Tuya):
//   novo   : ponto 201 = JSON {"control":"study"} para ensinar; o código chega no ponto 202 (base64);
//            {"control":"send_ir","head":"","key1":"1"+código,"type":0,"delay":300} para enviar;
//   antigo : ponto 1 = "study" / "study_exit"; o código chega no ponto 2; ponto 1 "study_key" + ponto 7 = código
//            (o Geonav "HIRCIR - Central de Controle IR", conferido no modelo dele na nuvem Tuya).
// Alguns emissores (o Geonav é um) recusam a consulta de estado ("json obj data unvalid"), mas a resposta vem cifrada
// com a chave dele: isso basta para saber que a chave e o endereço estão certos.
import crypto from 'node:crypto';
import net from 'node:net';

// ---------- nuvem ----------
/** Centros de dados da Tuya (o mesmo escolhido ao criar o projeto). Contas do Brasil costumam ficar no "us". */
export const REGIOES = {
  us: { nome: 'América Ocidental (Brasil e EUA)', host: 'openapi.tuyaus.com' },
  'us-e': { nome: 'América Oriental', host: 'openapi-ueaz.tuyaus.com' },
  eu: { nome: 'Europa Central', host: 'openapi.tuyaeu.com' },
  'eu-w': { nome: 'Europa Ocidental', host: 'openapi-weaz.tuyaeu.com' },
  in: { nome: 'Índia', host: 'openapi.tuyain.com' },
  cn: { nome: 'China', host: 'openapi.tuyacn.com' },
};
// Categorias de controle remoto infravermelho na Tuya (wnykq = "controle universal", o do Geonav)
export const CATEGORIAS_IR = new Set(['wnykq', 'hwktwkq', 'infrared_ac', 'qt']);

const sha256 = (s) => crypto.createHash('sha256').update(s).digest('hex');
const hmac = (key, s) => crypto.createHmac('sha256', key).update(s).digest('hex').toUpperCase();

export class NuvemTuya {
  constructor({ regiao = 'us', clientId, clientSecret }) {
    if (!REGIOES[regiao]) throw new Error('Região da Tuya inválida');
    Object.assign(this, { regiao, host: REGIOES[regiao].host, clientId, clientSecret });
    this.token = null; this.expira = 0;
  }
  /** Pedido assinado (HMAC-SHA256, padrão da Tuya OpenAPI). */
  async pedido(metodo, caminho, corpo = null, { semToken = false } = {}) {
    if (!semToken) await this.garanteToken();
    const t = String(Date.now()), nonce = crypto.randomUUID();
    const texto = corpo ? JSON.stringify(corpo) : '';
    const [p, q = ''] = caminho.split('?');
    const url = q ? `${p}?${[...new URLSearchParams(q)].sort((a, b) => a[0].localeCompare(b[0])).map(([k, v]) => `${k}=${v}`).join('&')}` : p;
    const sign = hmac(this.clientSecret, this.clientId + (semToken ? '' : this.token) + t + nonce + `${metodo}\n${sha256(texto)}\n\n${url}`);
    const headers = { client_id: this.clientId, sign, t, nonce, sign_method: 'HMAC-SHA256', 'content-type': 'application/json' };
    if (!semToken) headers.access_token = this.token;
    let r;
    try { r = await fetch(`https://${this.host}${url}`, { method: metodo, headers, body: corpo ? texto : undefined, signal: AbortSignal.timeout(10000) }); }
    catch { throw new Error('a nuvem da Tuya não respondeu'); }
    const j = await r.json().catch(() => ({}));
    if (!j.success) {
      if (!semToken && [1010, 1011].includes(j.code)) { this.token = null; return this.pedido(metodo, caminho, corpo); } // token vencido
      throw new Error(traduzir(j));
    }
    return j.result;
  }
  async garanteToken() {
    if (this.token && Date.now() < this.expira - 60000) return;
    const r = await this.pedido('GET', '/v1.0/token?grant_type=1', null, { semToken: true });
    this.token = r.access_token; this.expira = Date.now() + (r.expire_time || 3600) * 1000;
  }
  /** Aparelhos das contas de app (Smart Life/Tuya Smart) ligadas ao projeto. */
  async aparelhos() {
    const out = [];
    let ultimo = '';
    for (let i = 0; i < 10; i++) {
      const r = await this.pedido('GET', `/v1.0/iot-01/associated-users/devices?size=100${ultimo ? `&last_row_key=${ultimo}` : ''}`);
      out.push(...(r.devices || []));
      if (!r.has_more || !r.last_row_key) break;
      ultimo = r.last_row_key;
    }
    return out.map((d) => ({ id: d.id, nome: d.name, categoria: d.category, produto: d.product_name, online: !!d.online, ir: CATEGORIAS_IR.has(d.category) }));
  }
  /** Chave local, nome e jeito (pontos novos 201/202 ou antigos 1/2/7) de um aparelho; a chave nunca sai do servidor. */
  async detalhe(id) {
    const d = await this.pedido('GET', `/v1.0/devices/${encodeURIComponent(id)}`);
    let jeito = null;
    try {
      const m = await this.pedido('GET', `/v2.0/cloud/thing/${encodeURIComponent(id)}/model`);
      const props = JSON.parse(m.model).services.flatMap((x) => x.properties || []);
      if (props.some((p) => p.abilityId === 201)) jeito = 'novo';
      else if (props.some((p) => p.abilityId === 1 && p.code === 'control')) jeito = 'antigo';
    } catch {}
    return { id: d.id, nome: d.name, chave: d.local_key, categoria: d.category, online: !!d.online, jeito };
  }
}

function traduzir(j) {
  const m = String(j.msg || '');
  if (j.code === 1004 || /sign invalid/i.test(m)) return 'Access ID ou Access Secret da Tuya incorretos';
  if (j.code === 1106 || /permission deny/i.test(m)) return 'o projeto da Tuya não tem permissão para isso (confira os serviços autorizados e a conta do app ligada ao projeto)';
  if (j.code === 28841105 || /not authorized/i.test(m)) return 'o projeto da Tuya não tem o serviço necessário autorizado (ou o período de teste venceu: renove em iot.tuya.com)';
  if (j.code === 2009 || /clientId is invalid/i.test(m)) return 'Access ID não encontrado: confira o Access ID e se o centro de dados é o mesmo do projeto na Tuya';
  return `a Tuya respondeu: ${m || `erro ${j.code}`}`;
}

// ---------- protocolo local 3.3 ----------
const PREFIXO = 0x000055aa, SUFIXO = 0x0000aa55;
const CMD = { CONTROLE: 0x07, ESTADO: 0x08, PULSO: 0x09, CONSULTA: 0x0a };
const tabelaCrc = (() => {
  const t = new Int32Array(256);
  for (let n = 0; n < 256; n++) { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; t[n] = c; }
  return t;
})();
function crc32(b) { let c = -1; for (let i = 0; i < b.length; i++) c = tabelaCrc[(c ^ b[i]) & 0xff] ^ (c >>> 8); return (c ^ -1) >>> 0; }
const cifrar = (chave, texto) => { const c = crypto.createCipheriv('aes-128-ecb', Buffer.from(chave, 'utf8'), null); return Buffer.concat([c.update(Buffer.from(texto, 'utf8')), c.final()]); };
const decifrar = (chave, dados) => { const d = crypto.createDecipheriv('aes-128-ecb', Buffer.from(chave, 'utf8'), null); return Buffer.concat([d.update(dados), d.final()]).toString('utf8'); };
function quadro(seq, cmd, carga) {
  const cab = Buffer.alloc(16);
  cab.writeUInt32BE(PREFIXO, 0); cab.writeUInt32BE(seq, 4); cab.writeUInt32BE(cmd, 8); cab.writeUInt32BE(carga.length + 8, 12);
  const corpo = Buffer.concat([cab, carga]);
  const fim = Buffer.alloc(8); fim.writeUInt32BE(crc32(corpo), 0); fim.writeUInt32BE(SUFIXO, 4);
  return Buffer.concat([corpo, fim]);
}
// Separa os quadros que chegaram (podem vir dois juntos, ou um pela metade).
function lerQuadros(buf) {
  const q = [];
  let i = 0;
  while (buf.length - i >= 24) {
    if (buf.readUInt32BE(i) !== PREFIXO) { i++; continue; }
    const tam = buf.readUInt32BE(i + 12);
    if (buf.length - i < 16 + tam) break;
    // respostas do aparelho: 4 bytes de código de retorno depois do cabeçalho; crc + sufixo no fim
    q.push({ cmd: buf.readUInt32BE(i + 8), carga: buf.subarray(i + 20, i + 16 + tam - 8) });
    i += 16 + tam;
  }
  return { quadros: q, resto: buf.subarray(i) };
}
function lerCarga(chave, carga) {
  if (!carga?.length) return null;
  let c = carga;
  if (c.subarray(0, 3).toString() === '3.3') c = c.subarray(15);
  let texto = null;
  try { texto = decifrar(chave, c); } catch {}
  if (texto !== null) { try { return JSON.parse(texto); } catch { return { texto, decifrado: true }; } }
  try { return JSON.parse(c.toString('utf8')); } catch { return { texto: c.toString('utf8') }; }
}
const erroSemResposta = (m) => Object.assign(new Error(m), { semResposta: true });

/** Uma conexão local com um aparelho Tuya; fica aberta enquanto é usada e fecha sozinha depois de 1 min parada. */
class ConexaoTuya {
  constructor({ ip, id, chave }) { Object.assign(this, { ip, id, chave }); this.seq = 1; this.ouvintes = new Set(); this.s = null; }
  abrir(ms = 3000) {
    if (this.s && !this.s.destroyed && this.pronta) return Promise.resolve();
    this.fechar();
    return new Promise((ok, falha) => {
      const s = net.createConnection({ host: this.ip, port: 6668 });
      this.s = s; this.buf = Buffer.alloc(0); this.pronta = false;
      const rel = setTimeout(() => { s.destroy(); falha(erroSemResposta('o emissor Tuya não respondeu na rede de casa')); }, ms);
      s.setNoDelay(true);
      s.on('connect', () => { clearTimeout(rel); this.pronta = true; this.pulso = setInterval(() => this.escrever(CMD.PULSO, {}).catch(() => {}), 10000); ok(); });
      s.on('error', (e) => { clearTimeout(rel); if (this.s === s) this.fechar(); falha(erroSemResposta(`sem conexão com o emissor Tuya (${e.code || e.message})`)); });
      s.on('close', () => { if (this.s !== s) return; this.pronta = false; clearInterval(this.pulso); for (const f of [...this.ouvintes]) f(null); });
      s.on('data', (d) => {
        this.buf = Buffer.concat([this.buf, d]);
        const r = lerQuadros(this.buf); this.buf = r.resto;
        for (const q of r.quadros) { const o = q.cmd === CMD.PULSO ? null : lerCarga(this.chave, q.carga); for (const f of [...this.ouvintes]) f({ cmd: q.cmd, o }); }
      });
    });
  }
  fechar() { clearInterval(this.pulso); clearTimeout(this.ocioso); const s = this.s; this.s = null; this.pronta = false; try { s?.destroy(); } catch {} }
  usar() { clearTimeout(this.ocioso); this.ocioso = setTimeout(() => this.fechar(), 60000); }
  async escrever(cmd, json) {
    if (!this.s) throw erroSemResposta('sem conexão com o emissor Tuya');
    let carga = cmd === CMD.PULSO ? Buffer.alloc(0) : cifrar(this.chave, JSON.stringify(json));
    if (cmd === CMD.CONTROLE) carga = Buffer.concat([Buffer.from('3.3'), Buffer.alloc(12), carga]);
    this.s.write(quadro(this.seq++, cmd, carga));
  }
  /** Manda um comando e espera o primeiro quadro que `aceita`. */
  async pedir(cmd, json, { ms = 4000, aceita = () => true } = {}) {
    await this.abrir(); this.usar();
    return new Promise((ok, falha) => {
      const fim = (e, v) => { clearTimeout(rel); this.ouvintes.delete(ouvir); if (e) falha(e); else ok(v); };
      const rel = setTimeout(() => fim(erroSemResposta('o emissor Tuya não respondeu')), ms);
      const ouvir = (q) => {
        if (!q) return fim(erroSemResposta('o emissor Tuya fechou a conexão'));
        if (q.cmd === CMD.PULSO) return;
        // recusa em texto aberto: a chave não é a dele; cifrada com a chave: só não entendeu o pedido (ex.: a consulta)
        if (q.o?.texto && !q.o.decifrado && /data unvalid|json obj/i.test(q.o.texto)) return fim(new Error('o emissor Tuya recusou o comando (chave local errada? tire o aparelho e adicione de novo)'));
        if (aceita(q)) fim(null, q.o || {});
      };
      this.ouvintes.add(ouvir);
      this.escrever(cmd, json).catch((e) => fim(e));
    });
  }
  /** Espera um ponto chegar (ex.: o código aprendido), sem mandar nada. */
  esperarPonto(pontos, ms, cancelado) {
    return new Promise((ok) => {
      const fim = (v) => { clearTimeout(rel); clearInterval(olha); this.ouvintes.delete(ouvir); ok(v); };
      const rel = setTimeout(() => fim(null), ms);
      const olha = setInterval(() => { if (cancelado()) fim(null); }, 300);
      const ouvir = (q) => {
        if (!q) return fim(null);
        const dps = q.o?.dps || {};
        for (const p of pontos) if (typeof dps[p] === 'string' && dps[p].length > 8) return fim(dps[p]);
      };
      this.ouvintes.add(ouvir);
    });
  }
  consultar() {
    const t = String(Math.floor(Date.now() / 1000));
    return this.pedir(CMD.CONSULTA, { gwId: this.id, devId: this.id, uid: this.id, t }, { aceita: (q) => q.cmd === CMD.CONSULTA || !!q.o?.dps });
  }
  controle(dps, opcoes) {
    const t = String(Math.floor(Date.now() / 1000));
    return this.pedir(CMD.CONTROLE, { devId: this.id, uid: this.id, t, dps }, opcoes);
  }
}

/** O emissor infravermelho Tuya, com a mesma cara do Broadlink para o controle (autenticar, enviar, aprender). */
export class EmissorTuya {
  constructor({ ip, id, chave, jeito }) {
    Object.assign(this, { ip, id, jeito: jeito || null }); // jeito: 'novo' (pontos 201/202) ou 'antigo' (1/2/3)
    this.c = new ConexaoTuya({ ip, id, chave });
    this.autenticado = false;
  }
  fechar() { this.c.fechar(); this.autenticado = false; }
  // Conecta e descobre o jeito do aparelho pelos pontos que ele informa (o ponto 1 só existe no antigo).
  async autenticar() {
    const r = await this.c.consultar();
    if (r.texto && !r.decifrado) throw new Error('o emissor Tuya não aceitou a chave local (tire o aparelho e adicione de novo)');
    if (!this.jeito && r.dps) this.jeito = '1' in r.dps ? 'antigo' : '201' in r.dps ? 'novo' : null;
    this.jeito ||= 'antigo';
    this.autenticado = true;
    return r;
  }
  async enviar(codigo) {
    if (!this.autenticado || !this.c.pronta) await this.autenticar();
    const dps = this.jeito === 'antigo'
      ? { 1: 'study_key', 7: codigo }
      : { 201: JSON.stringify({ control: 'send_ir', head: '', key1: '1' + codigo, type: 0, delay: 300 }) };
    // O emissor confirma o controle com um quadro (às vezes vazio): basta ele
    await this.c.controle(dps, { ms: 3000 });
  }
  async aprender(ms = 25000, cancelado = () => false) {
    if (!this.autenticado || !this.c.pronta) await this.autenticar();
    const novo = this.jeito !== 'antigo';
    const sair = () => this.c.controle(novo ? { 201: JSON.stringify({ control: 'study_exit' }) } : { 1: 'study_exit' }, { ms: 2000 }).catch(() => {});
    const esperando = this.c.esperarPonto(novo ? ['202', '2'] : ['2', '202'], ms, cancelado);
    await this.c.controle(novo ? { 201: JSON.stringify({ control: 'study' }) } : { 1: 'study' }, { ms: 3000 });
    const codigo = await esperando;
    await sair();
    return codigo;
  }
}

// ---------- achar o emissor na rede de casa ----------
// O contêiner do Calivix não ouve os anúncios (UDP 6667) da rede de casa; então procura quem tem a porta 6668 aberta
// e pergunta a cada um com a chave do emissor: só ele responde algo que essa chave abre.
function portaAberta(ip, ms = 700) {
  return new Promise((ok) => {
    const s = net.createConnection({ host: ip, port: 6668 });
    const fim = (v) => { s.destroy(); ok(v); };
    s.setTimeout(ms, () => fim(false)); s.on('connect', () => fim(true)); s.on('error', () => fim(false));
  });
}
export async function localizar({ id, chave, redes = [], ips = [] }) {
  const tentar = async (ip) => {
    const c = new ConexaoTuya({ ip, id, chave });
    try { const r = await c.consultar(); return r && (r.dps || r.devId || r.decifrado) ? ip : null; } catch { return null; } finally { c.fechar(); }
  };
  for (const ip of ips) if (ip && await portaAberta(ip) && await tentar(ip)) return ip;
  const candidatos = [];
  for (const r of redes) {
    const l = Array.from({ length: 254 }, (_, i) => `${r}.${i + 1}`).filter((ip) => !ips.includes(ip));
    for (let i = 0; i < l.length; i += 64) {
      const lote = l.slice(i, i + 64);
      const abertos = await Promise.all(lote.map((ip) => portaAberta(ip)));
      candidatos.push(...lote.filter((_, k) => abertos[k]));
    }
  }
  for (let i = 0; i < candidatos.length; i += 8) {
    const achou = (await Promise.all(candidatos.slice(i, i + 8).map(tentar))).find(Boolean);
    if (achou) return achou;
  }
  return null;
}

export const _interno = { quadro, lerQuadros, lerCarga, cifrar, decifrar, crc32, ConexaoTuya };
