// 2.0.46: códigos infravermelho prontos, sem precisar ensinar (o Magic Remote da LG fala com a TV por Bluetooth e
// manda infravermelho só em poucos botões). As TVs LG usam o protocolo NEC no endereço 0x04; cada tecla é um número
// de comando (conferido com as teclas ensinadas de uma LG OLED55CX: liga/desliga 0x08, entradas 0x0B, ajustes 0x43).
// O sinal sai no formato de cada emissor: Tuya (Geonav) = base64 dos tempos em µs (uint16 little-endian);
// Broadlink = pacote 0x26 em hexadecimal, tempos em unidades de 269/8192 ms.

export const CODIGOS_LG = {
  POWER: 0x08, INPUT: 0x0B, SETTINGS: 0x43, UP: 0x40, DOWN: 0x41, LEFT: 0x07, RIGHT: 0x06, OK: 0x44, BACK: 0x28,
  HOME: 0x7C, EXIT: 0x5B, GUIDE: 0xAB, VOL_UP: 0x02, VOL_DOWN: 0x03, MUTE: 0x09, CH_UP: 0x00, CH_DOWN: 0x01, LIST: 0x53,
  RED: 0x72, GREEN: 0x71, YELLOW: 0x63, BLUE: 0x61, PLAY: 0xB0, PAUSE: 0xBA, STOP: 0xB1, REWIND: 0x8F, FORWARD: 0x8E,
  NETFLIX: 0x56, PRIME: 0x5C, INFO: 0xAA,
  ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, 0x10 + n])),
};

// Tempos (µs, marca e espaço alternados) de um quadro NEC seguido de um quadro de repetição
export function temposNec(endereco, comando) {
  const t = [9000, 4500];
  for (const b of [endereco, endereco ^ 0xFF, comando, comando ^ 0xFF]) {
    for (let i = 0; i < 8; i++) t.push(560, (b >> i) & 1 ? 1690 : 560);
  }
  t.push(560, 40000, 9000, 2250, 560, 52000);
  return t;
}

export function paraTuya(tempos) {
  const b = Buffer.alloc(tempos.length * 2);
  tempos.forEach((v, i) => b.writeUInt16LE(Math.min(v, 65535), i * 2));
  return b.toString('base64');
}

export function paraBroadlink(tempos) {
  const corpo = [];
  for (const us of tempos) {
    const n = Math.round((us * 8192) / 269000);
    if (n < 256) corpo.push(n); else corpo.push(0, (n >> 8) & 0xFF, n & 0xFF);
  }
  corpo.push(0x0d, 0x05);
  const cab = Buffer.from([0x26, 0x00, corpo.length & 0xFF, corpo.length >> 8]);
  return Buffer.concat([cab, Buffer.from(corpo)]).toString('hex');
}

// Os modelos de controle que têm códigos prontos e as teclas de cada um
export const MODELOS_COM_CODIGOS = { 'tv-lg': { endereco: 0x04, tabela: CODIGOS_LG, nome: 'LG' } };

export function codigoPadrao(layout, emissor, tecla) {
  const m = MODELOS_COM_CODIGOS[layout];
  const cmd = m?.tabela[tecla];
  if (cmd === undefined) return null;
  const t = temposNec(m.endereco, cmd);
  return emissor === 'tuya' ? paraTuya(t) : paraBroadlink(t);
}
