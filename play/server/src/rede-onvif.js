// Câmeras de rede de qualquer marca: pelo endereço RTSP completo ou só pelo endereço da câmera (ONVIF, o padrão
// aberto que diz qual é o RTSP dela).
import crypto from 'node:crypto';
import { execFile } from 'node:child_process';

const falha = (mensagem, status) => Object.assign(new Error(mensagem), { status });
const x = (s) => String(s).replace(/[<>&'"]/g, (c) => `&#${c.charCodeAt(0)};`);
const un = (s) => s.replace(/&amp;/g, '&').replace(/&#(\d+);/g, (_, n) => String.fromCharCode(n)).trim();
const PORTAS = [80, 8000, 8080, 8899, 2020];

function seguranca(usuario, senha, desvio) {
  if (!usuario) return '';
  const nonce = crypto.randomBytes(16), criado = new Date(Date.now() + desvio).toISOString();
  const resumo = crypto.createHash('sha1').update(nonce).update(criado).update(senha).digest('base64');
  return `<w:Security xmlns:w="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd"><w:UsernameToken><w:Username>${x(usuario)}</w:Username><w:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">${resumo}</w:Password><w:Nonce>${nonce.toString('base64')}</w:Nonce><u:Created xmlns:u="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">${criado}</u:Created></w:UsernameToken></w:Security>`;
}
async function soap(url, corpo, cabeca = '', espera = 4000) {
  const r = await fetch(url, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(espera), headers: { 'content-type': 'application/soap+xml; charset=utf-8' },
    body: `<?xml version="1.0" encoding="UTF-8"?><s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Header>${cabeca}</s:Header><s:Body>${corpo}</s:Body></s:Envelope>`,
  });
  const t = (await r.text()).slice(0, 500000);
  if (r.status === 401 || /NotAuthorized|FailedAuthentication/i.test(t)) throw falha('A câmera recusou o usuário ou a senha.', 409);
  if (!r.ok) throw falha(`A câmera respondeu ${r.status} pelo ONVIF.`, 502);
  return t;
}
const TDS = 'xmlns="http://www.onvif.org/ver10/device/wsdl"', TRT = 'xmlns="http://www.onvif.org/ver10/media/wsdl"';

/** Endereço RTSP principal de uma câmera ONVIF (sem usuário e senha). */
export async function rtspPeloOnvif(host, porta, usuario, senha) {
  let base = '', relogio = '';
  const r = await Promise.allSettled((porta ? [porta] : PORTAS).map(async (p) => {
    const u = `http://${host}:${p}/onvif/device_service`;
    const t = await soap(u, `<GetSystemDateAndTime ${TDS}/>`);
    if (!/GetSystemDateAndTimeResponse/.test(t)) throw new Error('não é ONVIF');
    return [u, t];
  }));
  const ok = r.find((v) => v.status === 'fulfilled');
  if (!ok) throw falha('A câmera não respondeu pelo ONVIF. Use o endereço RTSP completo, que está no manual dela.', 502);
  [base, relogio] = ok.value;
  let desvio = 0;
  const utc = /UTCDateTime>([\s\S]*?)<\/[^>]*UTCDateTime>/.exec(relogio)?.[1];
  if (utc) {
    const n = (k) => Number(new RegExp(`<(?:\\w+:)?${k}>(\\d+)<`).exec(utc)?.[1]);
    const t = Date.UTC(n('Year'), n('Month') - 1, n('Day'), n('Hour'), n('Minute'), n('Second'));
    if (Number.isFinite(t)) desvio = t - Date.now();
  }
  const cab = () => seguranca(usuario, senha, desvio);
  const cap = await soap(base, `<GetCapabilities ${TDS}><Category>All</Category></GetCapabilities>`, cab());
  const media = /<(?:\w+:)?Media>[\s\S]*?<(?:\w+:)?XAddr>([^<]+)</.exec(cap)?.[1];
  // o endereço que a câmera diz pode ser o de outra rede: vale o que a pessoa escreveu
  const m = media ? new URL(un(media)) : new URL(base);
  m.hostname = host;
  const perfis = [...(await soap(m.href, `<GetProfiles ${TRT}/>`, cab())).matchAll(/<(?:\w+:)?Profiles\b[^>]*\btoken="([^"]+)"/g)].map((v) => un(v[1]));
  if (!perfis.length) throw falha('A câmera não informou nenhuma imagem pelo ONVIF.', 502);
  const uri = await soap(m.href, `<GetStreamUri ${TRT}><StreamSetup><Stream xmlns="http://www.onvif.org/ver10/schema">RTP-Unicast</Stream><Transport xmlns="http://www.onvif.org/ver10/schema"><Protocol>RTSP</Protocol></Transport></StreamSetup><ProfileToken>${x(perfis[0])}</ProfileToken></GetStreamUri>`, cab());
  const u = /<(?:\w+:)?Uri>([^<]+)</.exec(uri)?.[1];
  if (!u || !/^rtsps?:\/\//i.test(un(u))) throw falha('A câmera não informou o endereço da imagem pelo ONVIF.', 502);
  const s = new URL(un(u));
  s.hostname = host;
  return s.href;
}

/** Abre a câmera por um instante e diz o que ela manda. O endereço (com a senha) não aparece nos erros. */
export const medirRtsp = (url) => new Promise((ok, nao) => {
  execFile('ffprobe', ['-v', 'error', '-rtsp_transport', 'tcp', '-timeout', '8000000', '-show_entries', 'stream=codec_type,codec_name,width,height,avg_frame_rate,has_b_frames', '-of', 'json', url], { timeout: 15000, maxBuffer: 1e6 }, (e, saida, err) => {
    if (e) {
      if (/401|403|Unauthorized|Forbidden/i.test(err)) return nao(falha('A câmera recusou o usuário ou a senha.', 409));
      if (/404/.test(err)) return nao(falha('A câmera respondeu, mas não tem imagem nesse endereço.', 409));
      return nao(falha('A câmera não mandou imagem nesse endereço.', 502));
    }
    let s = [];
    try { s = JSON.parse(saida).streams || []; } catch {}
    const v = s.find((k) => k.codec_type === 'video');
    if (!v) return nao(falha('A câmera não mandou imagem nesse endereço.', 502));
    const [a, b] = String(v.avg_frame_rate || '').split('/').map(Number);
    ok({ codec: v.codec_name === 'hevc' ? 'h265' : v.codec_name, w: v.width || 0, h: v.height || 0, fps: a && b ? Math.round(a / b) : 0, som: s.some((k) => k.codec_type === 'audio'), converter: !['h264', 'hevc'].includes(v.codec_name) || v.has_b_frames > 0 });
  });
});
