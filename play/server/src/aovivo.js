// "No Ar": placas de captura ligadas no USB do Umbrel, transmitidas para todos os aparelhos do Calivix.
// Quem lê a placa e transmite é o go2rtc (outro contêiner, na rede do próprio Umbrel, para o WebRTC chegar
// direto aos aparelhos pela rede de casa ou pela Tailnet). O servidor só descobre as placas, guarda os nomes
// e a qualidade (valem para todos os aparelhos) e diz ao go2rtc como ler cada placa. O ffmpeg de uma placa
// só roda enquanto alguém está assistindo.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { criarCameras } from './cameras.js';

const GO2RTC = (process.env.GO2RTC_URL || 'http://host.docker.internal:8559').replace(/\/$/, '');
const PORTA_API = Number(new URL(GO2RTC).port || 8559);
const PORTA_WEBRTC = Number(process.env.GO2RTC_WEBRTC || 8558);
const PORTA_RTSP = Number(process.env.GO2RTC_RTSP || 8560);
const SYS = process.env.SYS_DIR || '/sys';

// alvo de altura, limite de bits e qualidade do x264
export const QUALIDADES_AO_VIVO = {
  maxima: { nome: 'Máxima', altura: 2160, kbps: 10000, crf: 19 },
  alta: { nome: 'Alta (1080p)', altura: 1080, kbps: 6000, crf: 21 },
  media: { nome: 'Média (720p)', altura: 720, kbps: 2500, crf: 23 },
  leve: { nome: 'Leve (480p)', altura: 480, kbps: 1000, crf: 26 },
};
// 2.0.51: o padrão é a maior resolução que a placa captura (era sempre 1080p). Os aparelhos com internet fraca
// continuam com os degraus mais leves.
const PADRAO = { qualidade: 'maxima', fps: 30, som: true };
// bits e nitidez do x264: até 1080p a Máxima usa os da Alta (mais dados não apareciam na imagem e, no Wi-Fi, os quadros
// completos maiores perdiam pacotes); acima de 1080p, os dela
function taxaDe(alvo, altura) {
  const t = alvo === QUALIDADES_AO_VIVO.maxima && altura <= 1080 ? QUALIDADES_AO_VIVO.alta : alvo;
  return { kbps: t.kbps, crf: t.crf };
}
// Degraus: versões mais leves da mesma placa, para aparelhos com internet fraca (a box do carro, pela rede do
// celular). Cada degrau é feito a partir da imagem da própria vaga (o go2rtc a entrega pelo RTSP interno), só
// enquanto alguém assiste a ele; quem assiste à vaga principal não é afetado. Bits em ritmo constante e sem
// rajadas grandes: numa rede de celular, uma rajada enche a fila e a imagem engasga.
// 2.0.10: antes de baixar a resolução, a mesma 1080p com menos dados (o que mais incomodava na box era a imagem
// pequena); e degraus mais generosos em cada altura.
// 2.0.21: mais um degrau em 1080p (2200k) antes de baixar a resolução: na rede do carro, a box quase sempre se
// acerta com ele, sem a imagem ficar menor.
const DEGRAUS = [
  { altura: 1080, kbps: 3500 },
  { altura: 1080, kbps: 2200 },
  { altura: 720, kbps: 1600 },
  { altura: 540, kbps: 1200 },
  { altura: 360, kbps: 550 },
];
// O go2rtc só aceita transmissões com ffmpeg escritas no arquivo de configuração dele. Para não reiniciá-lo a cada
// placa nova ou troca de qualidade, ele tem vagas fixas: cada vaga roda o comando que o servidor deixa em
// vagas/<n>.cmd (e para sozinha quando o comando muda; quem estiver assistindo reconecta com o novo).
// 2.0.62: 24 vagas (eram 8): além das placas, as câmeras de outros aplicativos e as de rede
const VAGAS = 24;
const SCRIPT_VAGA = `#!/bin/sh
# Gerado pelo Calivix: roda o ffmpeg da placa desta vaga (vagas/<n>.cmd); se o comando mudar, para.
arq="/config/vagas/$1.cmd"
[ -s "$arq" ] || { echo "Calivix: nenhuma placa na vaga $1" >&2; exit 1; }
# som: algumas placas (MacroSilicon) voltam com a captura desligada ("Digital In") toda vez que são religadas
som="/config/vagas/$1.som"
if [ -s "$som" ] && command -v amixer >/dev/null 2>&1; then
  c=$(cat "$som")
  amixer -c "$c" scontrols 2>/dev/null | sed -n "s/^Simple mixer control '\\(.*\\)',\\([0-9]*\\)$/\\1,\\2/p" | while IFS= read -r ctl; do
    amixer -q -c "$c" sset "$ctl" cap 2>/dev/null
  done
fi
antes=$(cksum < "$arq")
# placa travada (2.0.39): a placa USB às vezes para de entregar quadros (o ffmpeg abre e fica esperando) e depois
# responde "Resource busy" para sempre, derrubando a transmissão em todos os aparelhos até alguém tirar o cabo.
# Se em 20 s nenhum quadro sair, reinicia a placa pela USB (no máximo a cada 2 min).
# 2.0.63: "ocupada" só reinicia se ela travou aqui nos últimos 10 min; senão é outro app usando, e
# reiniciar derrubava a câmera nele.
dev=$(sed -n 's/.*-f v4l2 .*-i \\(\\/dev\\/video[0-9]*\\).*/\\1/p' "$arq")
prog="/config/vagas/$1.prog"; log="/config/vagas/$1.log"
rm -f "$prog"
reiniciar() {
  [ -n "$dev" ] || return 0
  v=$(basename "$dev"); marca="/config/vagas/$v.reinicio"; agora=$(date +%s)
  [ -e "$marca" ] && [ $((agora - $(stat -c %Y "$marca"))) -lt 120 ] && return 0
  u=$(readlink -f "/sys/class/video4linux/$v/device/..")
  [ -n "$u" ] && [ -w "$u/authorized" ] || return 0
  touch "$marca"
  echo "Calivix: a placa $dev parou de entregar imagem; reiniciando pela USB" >&2
  echo 0 > "$u/authorized"; sleep 2; echo 1 > "$u/authorized"; sleep 3
}
cmd=$(cat "$arq")
[ -n "$dev" ] && cmd=$(printf '%s' "$cmd" | sed "s|^ffmpeg |ffmpeg -progress $prog -stats_period 2 |")
# exec: o processo em segundo plano vira o próprio ffmpeg (assim "kill $pid" para o ffmpeg, não só o shell)
eval "exec $cmd \\"$2\\"" 2>"$log" &
pid=$!
parar() { kill $pid 2>/dev/null; sleep 1; kill -9 $pid 2>/dev/null; cat "$log" >&2; }
trap 'parar; exit 0' TERM INT
# a cada 10 s confere a contagem de quadros; parada por 20 s (ou nenhum quadro em 20 s) = placa travada
t=0; ult=-1; parado=0
while kill -0 $pid 2>/dev/null; do
  sleep 1; t=$((t + 1))
  [ "$(cksum < "$arq" 2>/dev/null)" = "$antes" ] || { parar; exit 0; }
  if [ -n "$dev" ] && [ $((t % 10)) = 0 ]; then
    q=$(tail -c 600 "$prog" 2>/dev/null | sed -n 's/^frame=\\([0-9]*\\)$/\\1/p' | tail -n 1); q=\${q:-0}
    if [ "$q" = "$ult" ] || [ "$q" = 0 ]; then parado=$((parado + 10)); else parado=0; fi
    ult=$q
    [ $parado -ge 20 ] && { touch "/config/vagas/$(basename "$dev").travada"; parar; reiniciar; exit 1; }
  fi
done
wait $pid; r=$?
cat "$log" >&2
if [ -n "$dev" ] && grep -qi 'resource busy' "$log"; then
  tr="/config/vagas/$(basename "$dev").travada"
  [ -e "$tr" ] && [ $(($(date +%s) - $(stat -c %Y "$tr"))) -lt 600 ] && reiniciar
fi
exit $r
`;
// 2.0.41: perfil high. A box agora recebe os degraus como vídeo contínuo por TCP (nada se perde), então a imagem
// completa volta a ser a cada 1 s e a compressão é a "medium" (a "veryfast" deixava a imagem borrada na box): mais
// nitidez com a mesma internet. O servidor tem processador de sobra para isso. Reserva de 1 s nos bits.
const SCRIPT_DEGRAU = `#!/bin/sh
# Gerado pelo Calivix: versão mais leve (degrau $2) da placa da vaga $1, feita a partir da imagem da vaga.
[ -s "/config/vagas/$1.cmd" ] || { echo "Calivix: nenhuma placa na vaga $1" >&2; exit 1; }
case "$2" in
${DEGRAUS.map((d, i) => `  ${i + 1}) alt=${d.altura}; kb=${d.kbps};;`).join('\n')}
  *) exit 1;;
esac
# câmera compartilhada ou de rede: os quadros passam nos horários deles (algumas não informam a taxa, e o ffmpeg os repetia)
ritmo=""; grep -q '^node ' "/config/vagas/$1.cmd" && ritmo="-fps_mode passthrough"
exec ffmpeg -hide_banner -loglevel error -fflags nobuffer -flags low_delay -rtsp_transport tcp -i "rtsp://127.0.0.1:${PORTA_RTSP}/vaga$1" \\
  -map 0:v -map 0:a? -vf "scale=-2:'min($alt,ih)':flags=bicubic" $ritmo \\
  -c:v libx264 -preset medium -tune zerolatency -profile:v high -pix_fmt yuv420p -g 30 -keyint_min 30 -bf 0 \\
  -b:v \${kb}k -maxrate \${kb}k -bufsize \${kb}k -c:a copy -f rtsp "$3"
`;
// 2.0.62: a câmera compartilhada em H.265 passa como ela é; só para o aparelho que não toca H.265 ao vivo ela é convertida
// para H.264, com qualidade alta, enquanto ele assiste.
const SCRIPT_H264 = `#!/bin/sh
# Gerado pelo Calivix: a câmera da vaga $1 em H.264, para aparelhos que não tocam H.265.
[ -s "/config/vagas/$1.cmd" ] || { echo "Calivix: nenhuma câmera na vaga $1" >&2; exit 1; }
exec ffmpeg -hide_banner -loglevel error -fflags nobuffer -flags low_delay -rtsp_transport tcp -i "rtsp://127.0.0.1:${PORTA_RTSP}/vaga$1" \\
  -map 0:v -map 0:a? -fps_mode passthrough -c:v libx264 -preset superfast -tune zerolatency -profile:v high -pix_fmt yuv420p -g 15 -keyint_min 15 -bf 0 \\
  -crf 19 -maxrate 8000k -bufsize 8000k -c:a copy -f rtsp "$2"
`;
// Modo Estável (box do carro): a placa em pedaços de 1 s (HLS), em várias qualidades ao mesmo tempo, como o
// YouTube. O aparelho guarda alguns segundos adiantados e troca de qualidade entre um pedaço e outro, sem parar.
// Quem codifica é a placa de vídeo do Umbrel (H.265, menos dados com a mesma nitidez); quem roda é o contêiner do
// go2rtc (o único com acesso a /dev/dri: o Umbrel tira os "devices" do contêiner do servidor). O servidor só pede:
// escreve hls/<vaga>.cmd e renova hls/<vaga>.pedido enquanto alguém assiste; o vigia (hls.sh) liga e desliga.
const HLS_DEGRAUS = [
  { altura: 1080, kbps: 4500 },
  { altura: 720, kbps: 2200 },
  { altura: 480, kbps: 800 },
  { altura: 360, kbps: 400 },
];
const HLS_DEGRAUS_CPU = HLS_DEGRAUS.filter((d) => d.altura <= 720); // sem placa de vídeo: menos trabalho
const SCRIPT_HLS = `#!/bin/sh
# Gerado pelo Calivix: liga o ffmpeg do modo Estável de cada vaga enquanto alguém assiste (hls/<n>.pedido
# renovado há menos de 30 s) e desliga quando ninguém mais pede ou quando o comando muda.
# 2.0.18: também testa, quando o servidor pede (sondar/pedido), se as placas estão ocupadas por outro app do Umbrel
# (outro transmissor com a câmera aberta): o ffmpeg responde "Resource busy". Resultado em sondar/<videoN>.
d=/config/hls
s=/config/sondar
mkdir -p $d $s
rm -f $s/rodando
while true; do
  agora=$(date +%s)
  if [ -s $s/pedido ] && [ ! -e $s/rodando ]; then
    mv $s/pedido $s/lista; touch $s/rodando
    ( while read -r dev; do
        case "$dev" in /dev/video[0-9]*) ;; *) continue;; esac
        if timeout 5 ffmpeg -hide_banner -loglevel error -f v4l2 -i "$dev" -frames:v 1 -f null - 2>&1 | grep -qi busy; then e=ocupada; else e=livre; fi
        echo $e > "$s/$(basename "$dev")"
      done < $s/lista; rm -f $s/rodando ) &
  fi
  for cmd in $d/*.cmd; do
    [ -e "$cmd" ] || continue
    n=$(basename "$cmd" .cmd)
    usar="$cmd"; [ -e /dev/dri/renderD128 ] || usar="$d/$n.cpu"
    pid=$(cat "$d/$n.pid" 2>/dev/null)
    vivo=0; [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && vivo=1
    quer=0; [ -e "$d/$n.pedido" ] && [ $((agora - $(stat -c %Y "$d/$n.pedido"))) -lt 30 ] && quer=1
    ck=$(cksum < "$usar" 2>/dev/null)
    if [ $vivo = 1 ] && { [ $quer = 0 ] || [ "$ck" != "$(cat "$d/$n.ck" 2>/dev/null)" ]; }; then
      kill "$pid" 2>/dev/null; sleep 1; kill -9 "$pid" 2>/dev/null
      rm -f "$d/$n.pid"; rm -rf "$d/$n"; vivo=0
    fi
    if [ $vivo = 0 ] && [ $quer = 1 ] && [ -s "$usar" ]; then
      rm -rf "$d/$n"; mkdir -p "$d/$n"
      echo "$ck" > "$d/$n.ck"
      ( cd "$d/$n" && eval "exec $(cat "$usar")" ) > "$d/$n.log" 2>&1 &
      echo $! > "$d/$n.pid"
    fi
  done
  sleep 1
done
`;
const PREFERENCIA_FORMATO = ['mjpeg', 'h264', 'yuyv422', 'nv12', 'yuv420p'];
const ordemFormato = (f) => { const i = PREFERENCIA_FORMATO.indexOf(f); return i < 0 ? 99 : i; };

// a > b, comparando item por item (o primeiro que for diferente decide)
const maior = (a, b) => { for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return a[i] > b[i]; return false; };
const ler = (arq) => { try { return fs.readFileSync(arq, 'utf8').trim(); } catch { return ''; } };
const real = (arq) => { try { return fs.realpathSync(arq); } catch { return ''; } };

export function criarAoVivo({ dados, db, gravar }) {
  db.aovivo ||= {};
  db.aovivo.nomes ||= {};
  db.aovivo.ajustes ||= {};
  db.aovivo.controle ||= {}; // placa -> aparelho do controle remoto ligado no HDMI dela (id do Calivix)
  // grupos da aba No Ar (2.0.65), iguais em todos os aparelhos: [{ id, nome }] na ordem da tela e fonte -> id do grupo
  db.aovivo.grupos ||= [];
  db.aovivo.grupoDe ||= {};
  const A = db.aovivo;

  // ---------- configuração do go2rtc (escrita aqui; o contêiner dele espera o arquivo existir) ----------
  const dir = path.join(dados, 'go2rtc');
  fs.mkdirSync(dir, { recursive: true });
  const arqSenha = path.join(dir, '.senha');
  let senha = ler(arqSenha);
  if (!/^[\w-]{20,}$/.test(senha)) { senha = crypto.randomBytes(24).toString('base64url'); fs.writeFileSync(arqSenha, senha, { mode: 0o600 }); }
  const auth = 'Basic ' + Buffer.from('calivix:' + senha).toString('base64');
  // câmeras compartilhadas por outros aplicativos e câmeras de rede (2.0.64)
  const cameras = criarCameras({ dir, portasProprias: [Number(process.env.PORT || 8798), PORTA_API, PORTA_WEBRTC], aoMudar: () => { cache.em = 0; } });
  const yaml = [
    '# Gerado pelo Calivix (aba Ao vivo › No Ar). Não edite: é refeito sempre que o servidor começa.',
    'api:',
    `  listen: ":${PORTA_API}"`,
    '  username: "calivix"',
    `  password: "${senha}"`,
    'rtsp:',
    `  listen: "127.0.0.1:${PORTA_RTSP}"`,
    'webrtc:',
    `  listen: ":${PORTA_WEBRTC}"`,
    '  filters:',
    '    networks: [udp4, tcp4]',
    'log:',
    '  level: warn',
    'streams:',
    ...Array.from({ length: VAGAS }, (_, i) => `  vaga${i + 1}: "exec:sh /config/vaga.sh ${i + 1} {output}#killsignal=15#killtimeout=4"`),
    ...Array.from({ length: VAGAS }, (_, i) => DEGRAUS.map((_, k) => `  vaga${i + 1}_${k + 1}: "exec:sh /config/degrau.sh ${i + 1} ${k + 1} {output}#killsignal=15#killtimeout=4"`)).flat(),
    ...Array.from({ length: VAGAS }, (_, i) => `  vaga${i + 1}_h264: "exec:sh /config/h264.sh ${i + 1} {output}#killsignal=15#killtimeout=4"`),
    '',
  ].join('\n');
  fs.writeFileSync(path.join(dir, 'vaga.sh'), SCRIPT_VAGA, { mode: 0o755 });
  fs.writeFileSync(path.join(dir, 'degrau.sh'), SCRIPT_DEGRAU, { mode: 0o755 });
  fs.writeFileSync(path.join(dir, 'h264.sh'), SCRIPT_H264, { mode: 0o755 });
  // só se mudou: o vigia está rodando este arquivo
  if (ler(path.join(dir, 'hls.sh')) !== SCRIPT_HLS.trim()) fs.writeFileSync(path.join(dir, 'hls.sh'), SCRIPT_HLS, { mode: 0o755 });
  const dirHls = path.join(dir, 'hls');
  fs.mkdirSync(dirHls, { recursive: true });
  const dirVagas = path.join(dir, 'vagas');
  fs.mkdirSync(dirVagas, { recursive: true });
  A.vagas ||= {}; // id da placa -> número da vaga
  const arqYaml = path.join(dir, 'go2rtc.yaml');
  const mudouConfig = ler(arqYaml) !== yaml.trim();
  if (mudouConfig) fs.writeFileSync(arqYaml, yaml);

  async function g2(caminho, op = {}) {
    const r = await fetch(GO2RTC + caminho, { ...op, headers: { authorization: auth, ...(op.headers || {}) }, signal: AbortSignal.timeout(op.espera || 6000) });
    if (!r.ok) throw Object.assign(new Error(`go2rtc respondeu ${r.status}: ${(await r.text()).slice(0, 200)}`), { status: 502 });
    return r;
  }
  // configuração nova com o go2rtc já rodando (atualização do app): ele relê o arquivo
  if (mudouConfig) setTimeout(() => g2('/api/restart', { method: 'POST' }).catch(() => {}), 3000).unref();

  // ---------- placas ----------
  // Lista do go2rtc (só entradas de vídeo de verdade, com os modos) + informações do USB pelo /sys.
  let cache = { em: 0, fontes: [] };
  async function placas() {
    if (Date.now() - cache.em < 2500) return cache.fontes;
    // sem nenhuma câmera ou placa no Umbrel o go2rtc responde "no sources" (não é erro)
    let j = { sources: [] };
    try { j = await (await g2('/api/v4l2', { espera: 8000 })).json(); } catch (e) { if (!/no sources/i.test(e.message)) throw e; }
    const porDisp = new Map();
    for (const s of j.sources || []) {
      const q = new URLSearchParams((s.url || '').split('?')[1] || '');
      const disp = q.get('video'), formato = q.get('input_format');
      if (!disp || !formato) continue;
      const modos = String(s.info || '').split(/\s+/).map((t) => {
        const [res, ...fps] = t.split('@');
        const [w, h] = res.split('x').map(Number);
        return w && h ? { w, h, fps: fps.map(Number).filter((f) => f > 0) } : null;
      }).filter(Boolean);
      if (!porDisp.has(disp)) porDisp.set(disp, []);
      porDisp.get(disp).push({ formato, modos });
    }
    const cartoes = fs.existsSync(path.join(SYS, 'class/sound')) ? fs.readdirSync(path.join(SYS, 'class/sound')).filter((n) => /^card\d+$/.test(n)) : [];
    const fontes = [];
    for (const [disp, formatos] of porDisp) {
      const nome = path.basename(disp);
      const intf = real(path.join(SYS, 'class/video4linux', nome, 'device'));
      const usb = intf ? path.dirname(intf) : '';
      const info = (k) => (usb ? ler(path.join(usb, k)) : '');
      const fabricante = info('manufacturer'), produto = info('product') || ler(path.join(SYS, 'class/video4linux', nome, 'name')).split(':')[0] || nome;
      // id estável: o mesmo aparelho USB (fabricante, modelo e número de série) ou, sem número de série, a mesma porta
      const chave = info('serial') ? `${info('idVendor')}:${info('idProduct')}:${info('serial')}` : `${info('idVendor')}:${info('idProduct')}@${path.basename(usb) || disp}`;
      const id = crypto.createHash('sha1').update(chave).digest('hex').slice(0, 10);
      // som da mesma placa: a placa de som que está no mesmo aparelho USB
      let som = null;
      for (const c of cartoes) {
        const d = real(path.join(SYS, 'class/sound', c, 'device'));
        if (usb && d && path.dirname(d) === usb) { som = { cartao: Number(c.slice(4)), nome: ler(path.join(SYS, 'class/sound', c, 'id')) }; break; }
      }
      formatos.sort((a, b) => ordemFormato(a.formato) - ordemFormato(b.formato));
      fontes.push({ id, disp, usb: info('serial') ? chave : null, nomeOriginal: produto, fabricante, som, formatos });
    }
    // fonte de teste (só com AOVIVO_TESTE=1): imagem e som gerados, para testar sem placa
    if (process.env.AOVIVO_TESTE === '1') fontes.push({ id: 'teste', disp: null, teste: true, nomeOriginal: 'Fonte de teste', fabricante: '', som: { cartao: -1 }, formatos: [{ formato: 'teste', modos: [{ w: 1920, h: 1080, fps: [30, 60] }] }] });
    fontes.push(...await cameras.fontes());
    cache = { em: Date.now(), fontes };
    try { escreverVagas(fontes); } catch (e) { console.log('Ao vivo: vagas: ' + e.message); }
    return fontes;
  }

  const ajustesDe = (id) => ({ ...PADRAO, ...(A.ajustes[id] || {}) });

  // O modo da placa para a qualidade pedida: primeiro os quadros por segundo, depois a nitidez (até o alvo).
  function escolherModo(fonte, aj) {
    const alvo = QUALIDADES_AO_VIVO[aj.qualidade] || QUALIDADES_AO_VIVO.alta;
    let melhor = null;
    // muitas placas oferecem 1600x1200 (4:3), mais alto que 1920x1080 mas com a imagem deformada: havendo modos
    // largos (16:9) em HD, só eles contam
    const largo = (m) => m.w / m.h > 1.7 && m.h >= 720;
    const temLargo = fonte.formatos.some((f) => f.modos.some(largo));
    for (const f of fonte.formatos) {
      for (const m of f.modos) {
        if (temLargo && !largo(m)) continue;
        for (const fps of m.fps.length ? m.fps : [30]) {
          const efFps = Math.min(fps, aj.fps), efAlt = Math.min(m.h, alvo.altura);
          const nota = [efFps, efAlt, -m.h, -Math.abs(fps - aj.fps), -ordemFormato(f.formato)];
          if (!melhor || maior(nota, melhor.nota)) melhor = { nota, formato: f.formato, w: m.w, h: m.h, fps };
        }
      }
    }
    return melhor ? { ...melhor, alvo: { ...alvo, ...taxaDe(alvo, Math.min(melhor.h, alvo.altura)) } } : null;
  }

  function comando(fonte) {
    const aj = ajustesDe(fonte.id);
    // câmera compartilhada ou de rede: na Máxima, o vídeo passa sem comprimir de novo; nas outras, é convertido para a
    // altura pedida (e também na Máxima, se os aparelhos não tocarem o formato dela)
    if (fonte.cam) {
      const alvo = QUALIDADES_AO_VIVO[aj.qualidade] || QUALIDADES_AO_VIVO.maxima, m = fonte.medida;
      const copia = alvo === QUALIDADES_AO_VIVO.maxima && !fonte.converter;
      return {
        src: `exec:node /config/camera.mjs ${fonte.id} ${copia ? 'copia' : `${alvo.altura}:${alvo.kbps}:${alvo.crf}`} ${aj.som && fonte.som ? 1 : 0} {output}`,
        modo: { w: m?.w || 1920, h: m?.h || 1080, fps: m?.fps || 30, formato: 'camera', saidaAltura: Math.min(m?.h || 1080, alvo.altura) },
      };
    }
    const m = escolherModo(fonte, aj);
    if (!m) throw Object.assign(new Error('A placa não informou nenhum modo de imagem'), { status: 409 });
    const fps = Math.min(m.fps, aj.fps);
    // 2.0.48: um quadro completo a cada meio segundo (era 1 s). No Wi-Fi de casa, o quadro completo de 1 s era grande
    // a ponto de perder pacotes, e cada perda deixava a imagem parada ~1 s nos aparelhos até o próximo; com 0,5 s,
    // os quadros completos ficam menores e, se algo se perder, a imagem volta em meio segundo.
    const g = Math.max(15, Math.round(fps / 2));
    const filtros = [];
    if (m.h > m.alvo.altura) filtros.push(`scale=-2:${m.alvo.altura}:flags=fast_bilinear`);
    const temSom = aj.som && fonte.som;
    if (fonte.teste) {
      const alt = Math.min(1080, m.alvo.altura);
      return { src: `exec:ffmpeg -hide_banner -loglevel error -re -f lavfi -i testsrc2=size=${Math.round(alt * 16 / 9 / 2) * 2}x${alt}:rate=${fps} -f lavfi -i sine=frequency=440:sample_rate=48000 -c:v libx264 -preset superfast -tune zerolatency -pix_fmt yuv420p -g ${g} -bf 0 -crf ${m.alvo.crf} -maxrate ${m.alvo.kbps}k -bufsize ${m.alvo.kbps}k ${temSom ? '-c:a libopus -b:a 128k -ac 2' : '-an'} -f rtsp {output}`, modo: { w: 1920, h: 1080, fps, formato: 'teste', saidaAltura: alt } };
    }
    const partes = [
      'exec:ffmpeg -hide_banner -loglevel error -fflags nobuffer',
      // imagem e som marcados pelo mesmo relógio (-ts abs na imagem, -isync no som): cada entrada começava do zero
      // no instante em que abria, e a diferença virava atraso entre a imagem e o som
      `-f v4l2 -input_format ${m.formato} -video_size ${m.w}x${m.h} -framerate ${m.fps} -ts abs -i ${fonte.disp}`,
      temSom ? `-isync 0 -f alsa -sample_rate 48000 -ch_layout stereo -i plughw:${fonte.som.cartao},0` : '',
      '-map 0:v', temSom ? '-map 1:a' : '',
      filtros.length ? `-vf ${filtros.join(',')}` : '',
      m.fps > fps + 0.5 ? `-r ${fps}` : '',
      `-c:v libx264 -preset superfast -tune zerolatency -profile:v high -level:v ${Math.min(m.h, m.alvo.altura) > 1088 ? 5.1 : 4.2} -pix_fmt yuv420p -g ${g} -keyint_min ${g} -bf 0 -crf ${m.alvo.crf} -maxrate ${m.alvo.kbps}k -bufsize ${m.alvo.kbps}k`,
      // som com horários contínuos (pela contagem de amostras): lido pelo relógio, cada pacote de 20 ms vinha
      // marcado entre 17 e 23 ms e o som chegava entrecortado nos aparelhos
      temSom ? '-af aresample=async=1000 -c:a libopus -b:a 128k -ar 48000 -ac 2 -application lowdelay' : '-an',
      '-f rtsp {output}',
    ];
    return { src: partes.filter(Boolean).join(' '), modo: { w: m.w, h: m.h, fps, formato: m.formato, saidaAltura: Math.min(m.h, m.alvo.altura) } };
  }

  // vaga da placa (a mesma de antes, se ainda estiver livre)
  function vagaDe(id, ligadas) {
    const ocupadas = new Set(Object.entries(A.vagas).filter(([k]) => k !== id && ligadas.has(k)).map(([, n]) => n));
    if (A.vagas[id] && !ocupadas.has(A.vagas[id])) return A.vagas[id];
    for (let n = 1; n <= VAGAS; n++) if (!ocupadas.has(n)) { A.vagas[id] = n; gravar(); return n; }
    return null;
  }
  const nomeStream = (id) => 'vaga' + A.vagas[id];

  // níveis de uma placa: 0 = a qualidade escolhida; depois os degraus mais leves que ela
  function niveis(modo, aj) {
    const alvo = QUALIDADES_AO_VIVO[aj.qualidade] || QUALIDADES_AO_VIVO.alta;
    const alt = modo?.saidaAltura || alvo.altura;
    const { kbps } = taxaDe(alvo, alt);
    const n = [{ nivel: 0, altura: alt, kbps }];
    DEGRAUS.forEach((d, i) => { if (d.kbps < kbps * 0.8 && d.altura <= alt) n.push({ nivel: i + 1, altura: d.altura, kbps: d.kbps }); });
    return n;
  }

  async function streams() {
    try { return await (await g2('/api/streams')).json(); } catch { return {}; }
  }

  // escreve o comando de cada vaga (só quando muda: o script da vaga para o ffmpeg antigo sozinho)
  // Comando mudou (qualidade nova, placa religada): a placa vai para OUTRA vaga e a antiga é desligada.
  // Assim quem está assistindo vê a imagem parar e reconecta já na vaga nova (o go2rtc misturaria a imagem
  // nova na conexão antiga, e o aparelho mostraria a imagem embaralhada).
  function escreverVagas(fontes) {
    const ligadas = new Set(fontes.map((f) => f.id));
    const usadas = new Set();
    for (const f of fontes) {
      let n = vagaDe(f.id, ligadas);
      if (!n) continue;
      let cmd = '';
      try { cmd = comando(f).src.replace(/^exec:/, '').replace(/ \{output\}$/, ''); } catch { usadas.add(n); continue; }
      let arq = path.join(dirVagas, n + '.cmd');
      const atual = ler(arq);
      if (atual && atual !== cmd) {
        fs.rmSync(arq, { force: true });
        const ocupadas = new Set([...usadas, ...Object.entries(A.vagas).filter(([k]) => k !== f.id && ligadas.has(k)).map(([, v]) => v), n]);
        for (let k = 1; k <= VAGAS; k++) {
          const livre = !ocupadas.has(k) && !ler(path.join(dirVagas, k + '.cmd'));
          if (livre) { n = k; A.vagas[f.id] = k; gravar(); break; }
        }
        arq = path.join(dirVagas, n + '.cmd');
      }
      usadas.add(n);
      // placa de som da placa (o script da vaga liga a captura de som dela antes de transmitir)
      const arqSom = path.join(dirVagas, n + '.som');
      const som = f.som && f.som.cartao >= 0 && ajustesDe(f.id).som ? String(f.som.cartao) : '';
      if (ler(arqSom) !== som) { if (som) fs.writeFileSync(arqSom, som); else fs.rmSync(arqSom, { force: true }); }
      if (ler(arq) !== cmd) fs.writeFileSync(arq, cmd);
    }
    for (let n = 1; n <= VAGAS; n++) if (!usadas.has(n)) for (const x of ['.cmd', '.som']) fs.rmSync(path.join(dirVagas, n + x), { force: true });
  }

  async function garantir(fonte) {
    escreverVagas(await placas());
    if (!A.vagas[fonte.id]) throw Object.assign(new Error('Placas demais ligadas no servidor (até ' + VAGAS + ')'), { status: 409 });
  }

  function resumoModos(fonte) {
    let maxW = 0, maxH = 0, maxF = 0;
    for (const f of fonte.formatos) for (const m of f.modos) { if (m.w * m.h > maxW * maxH) { maxW = m.w; maxH = m.h; } maxF = Math.max(maxF, ...m.fps); }
    return { maxW, maxH, maxF };
  }

  // ---------- modo Estável (HLS) ----------
  function comandosHls(fonte, n) {
    const { modo } = comando(fonte);
    const alt = modo.saidaAltura || 1080;
    const temSom = ajustesDe(fonte.id).som && fonte.som;
    const montar = (degraus, gpu) => {
      const ds = degraus.filter((d) => d.altura <= alt);
      if (!ds.length) ds.push(degraus[degraus.length - 1]);
      const k = ds.length;
      const esc = gpu
        ? (d) => `scale_vaapi=w=trunc(iw*${d.altura}/ih/2)*2:h=${d.altura}`
        : (d) => `scale=-2:${d.altura}:flags=bilinear`;
      const filtro = `[0:v]split=${k}${ds.map((_, i) => `[s${i}]`).join('')};` + ds.map((d, i) => `[s${i}]${esc(d)}[o${i}]`).join(';');
      const taxas = ds.map((d, i) => `-b:v:${i} ${d.kbps}k -maxrate:v:${i} ${d.kbps}k -bufsize:v:${i} ${d.kbps}k`).join(' ');
      // o som vai junto em cada qualidade (a forma que todos os players entendem)
      const mapa = ds.map((_, i) => (temSom ? `v:${i},a:${i}` : `v:${i}`)).join(' ');
      return [
        'ffmpeg -hide_banner -loglevel error',
        gpu ? '-init_hw_device vaapi=va:/dev/dri/renderD128 -hwaccel vaapi -hwaccel_output_format vaapi -hwaccel_device va' : '',
        `-fflags nobuffer -rtsp_transport tcp -i rtsp://127.0.0.1:${PORTA_RTSP}/vaga${n}`,
        `-filter_complex '${filtro}'`,
        ds.map((_, i) => `-map '[o${i}]'` + (temSom ? ' -map 0:a' : '')).join(' '),
        gpu ? '-c:v hevc_vaapi -rc_mode VBR -tag:v hev1' : '-c:v libx264 -preset veryfast -tune zerolatency -pix_fmt yuv420p -bf 0',
        taxas,
        fonte.cam ? '-fps_mode passthrough' : '',
        // um quadro completo a cada segundo: cada pedaço começa nele
        `-force_key_frames 'expr:gte(t,n_forced*1)'`,
        temSom ? '-c:a aac -b:a 128k -ac 2' : '',
        '-f hls -hls_time 1 -hls_list_size 20 -hls_flags delete_segments+independent_segments+omit_endlist -hls_segment_type fmp4',
        `-master_pl_name master.m3u8 -var_stream_map '${mapa}' -hls_fmp4_init_filename 'i%v.mp4' -hls_segment_filename 'v%v_%d.m4s' 'v%v.m3u8'`,
      ].filter(Boolean).join(' ');
    };
    return { gpu: montar(HLS_DEGRAUS, true), cpu: montar(HLS_DEGRAUS_CPU, false) };
  }

  const pedidos = new Map(); // vaga -> último aviso ao vigia
  const TIPOS_HLS = { m3u8: 'application/vnd.apple.mpegurl', m4s: 'video/iso.segment', mp4: 'video/mp4' };
  const esperar = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const segmentos = (arq) => (ler(arq).match(/\.m4s/g) || []).length;

  // Um arquivo do modo Estável da placa `id` (master.m3u8, v0.m3u8, i0.mp4, v0_12.m4s...). Cada pedido mantém
  // o ffmpeg dela ligado; o primeiro espera os primeiros pedaços ficarem prontos.
  async function hls(id, arq) {
    if (!/^(master\.m3u8|v\d\.m3u8|i\d\.mp4|v\d_\d+\.m4s)$/.test(arq)) throw Object.assign(new Error('Arquivo inválido'), { status: 404 });
    const f = await fonte(id);
    await garantir(f);
    const n = A.vagas[f.id];
    const cmds = comandosHls(f, n);
    const arqCmd = path.join(dirHls, n + '.cmd'), arqCpu = path.join(dirHls, n + '.cpu');
    if (ler(arqCmd) !== cmds.gpu) fs.writeFileSync(arqCmd, cmds.gpu);
    if (ler(arqCpu) !== cmds.cpu) fs.writeFileSync(arqCpu, cmds.cpu);
    if (Date.now() - (pedidos.get(n) || 0) > 3000) { pedidos.set(n, Date.now()); fs.writeFileSync(path.join(dirHls, n + '.pedido'), String(Date.now())); }
    const pasta = path.join(dirHls, String(n));
    const caminho = path.join(pasta, arq);
    const tipo = TIPOS_HLS[arq.split('.').pop()];
    if (arq === 'master.m3u8') {
      // espera o ffmpeg começar (o vigia confere a cada segundo) e ter alguns pedaços
      for (let i = 0; i < 40 && !(fs.existsSync(caminho) && segmentos(path.join(pasta, 'v0.m3u8')) >= 3); i++) await esperar(500);
      if (!fs.existsSync(caminho)) throw Object.assign(new Error('A transmissão estável não começou. Tente de novo.'), { status: 503 });
      // tira a "variante" só de som (o player poderia escolher ficar sem imagem) e completa os formatos (CODECS),
      // que o ffmpeg nem sempre escreve: sem eles alguns players ignoram o som
      const linhas = ler(caminho).split('\n'), saida = [];
      let init = '';
      try { init = fs.readFileSync(path.join(pasta, 'i0.mp4')).subarray(0, 8192).toString('latin1'); } catch {}
      const temSomHls = init.includes('mp4a');
      const hevc = init.includes('hev1') || init.includes('hvc1');
      const nivelHevc = (alt) => (alt > 720 ? 120 : alt > 480 ? 93 : alt > 360 ? 90 : 63);
      for (let i = 0; i < linhas.length; i++) {
        let l = linhas[i];
        if (l.startsWith('#EXT-X-STREAM-INF') && !/RESOLUTION=/.test(l)) { i++; continue; }
        if (l.startsWith('#EXT-X-STREAM-INF') && !/CODECS=/.test(l)) {
          const alt = Number((/RESOLUTION=\d+x(\d+)/.exec(l) || [])[1]) || 1080;
          const v = hevc ? `hev1.1.6.L${nivelHevc(alt)}.B0` : 'avc1.640028';
          l += `,CODECS="${v}${temSomHls ? ',mp4a.40.2' : ''}"`;
        }
        saida.push(l);
      }
      return { texto: saida.join('\n') + '\n', tipo };
    }
    if (!fs.existsSync(caminho)) throw Object.assign(new Error('Pedaço não encontrado'), { status: 404 });
    if (arq.endsWith('.m3u8')) return { texto: fs.readFileSync(caminho, 'utf8'), tipo };
    return { caminho, tipo };
  }

  // 2.0.18: placas abertas por outro app do Umbrel: o vigia do go2rtc testa e o servidor
  // só lê. Testa de novo a cada 15 s as ocupadas e a cada 2 min as livres (numa câmera livre, o teste acende a
  // luz dela por um instante); as que o Calivix está transmitindo não são testadas.
  // 2.0.23: vale sempre o último resultado do teste, mesmo antigo (o teste novo corre por trás). Antes, depois de
  // 2 min sem ninguém olhar, a placa ocupada voltava a contar como livre: a lista abria com todas as placas e só
  // escondia as ocupadas alguns segundos depois. Placa ainda sem nenhum teste (servidor recém-ligado): a lista
  // espera o primeiro resultado (até 7 s) em vez de mostrá-la como livre.
  const dirSondar = path.join(dir, 'sondar');
  function ocupadas(fontes, st) {
    const agora = Date.now(), pedir = [], res = new Set(), semTeste = [];
    for (const f of fontes) {
      if (!f.disp || f.teste || f.cam || (st[nomeStream(f.id)]?.consumers || []).length) continue;
      const arq = path.join(dirSondar, path.basename(f.disp));
      let estado = '', idade = Infinity;
      try { idade = agora - fs.statSync(arq).mtimeMs; estado = ler(arq); } catch {}
      if (estado === 'ocupada') res.add(f.id);
      if (!estado) semTeste.push(f.id);
      if (idade > (estado === 'ocupada' ? 15000 : 120000)) pedir.push(f.disp);
    }
    if (pedir.length) try { fs.mkdirSync(dirSondar, { recursive: true }); if (!fs.existsSync(path.join(dirSondar, 'pedido'))) fs.writeFileSync(path.join(dirSondar, 'pedido'), pedir.join('\n') + '\n'); } catch {}
    return { res, semTeste };
  }
  async function ocupadasJa(fontes, st) {
    let r = ocupadas(fontes, st);
    for (const fim = Date.now() + 7000; r.semTeste.length && Date.now() < fim;) {
      await new Promise((ok) => setTimeout(ok, 500));
      r = ocupadas(fontes, st);
    }
    return r.res;
  }

  async function lista() {
    let fontes;
    try { fontes = await placas(); } catch (e) { return { disponivel: false, ...cameras.situacao(), motivo: 'O transmissor do servidor (go2rtc) não respondeu. Atualize ou reinicie o Calivix no servidor.', fontes: [] }; }
    const st = await streams();
    const emUso = await ocupadasJa(fontes, st);
    // placa em uso por um aplicativo que a compartilha: vale a câmera compartilhada, que funciona
    const compartilhadas = new Set(fontes.filter((f) => f.cam && f.usb).map((f) => f.usb));
    fontes = fontes.filter((f) => !(f.disp && f.usb && emUso.has(f.id) && compartilhadas.has(f.usb)));
    return {
      disponivel: true,
      ...cameras.situacao(),
      grupos: A.grupos,
      qualidades: Object.entries(QUALIDADES_AO_VIVO).map(([id, q]) => ({ id, nome: q.nome })),
      fontes: fontes.map((f) => {
        const aj = ajustesDe(f.id);
        let modo = null;
        try { modo = comando(f).modo; } catch {}
        if (f.cam && !f.medida) modo = null; // ainda não assistida: a resolução aparece depois da primeira vez
        return {
          id: f.id, nome: A.nomes[f.id] || f.nomeOriginal, nomeOriginal: f.nomeOriginal, fabricante: f.fabricante,
          temSom: !!f.som, ajustes: aj, modo, niveis: niveis(modo, aj), ...resumoModos(f),
          assistindo: (st[nomeStream(f.id)]?.consumers || []).length, controle: A.controle[f.id] || null, grupo: A.grupoDe[f.id] || null, ocupada: emUso.has(f.id),
          ...(f.cam ? { origem: f.origem } : {}),
        };
      }),
    };
  }

  async function fonte(id) {
    const f = (await placas()).find((x) => x.id === id);
    if (!f) throw Object.assign(new Error('Essa placa não está mais ligada no servidor'), { status: 404 });
    return f;
  }

  // ---------- grupos ----------
  const falha = (m, status) => Object.assign(new Error(m), { status });
  const nomeGrupo = (v, menos) => {
    const n = String(v ?? '').trim().replace(/\s+/g, ' ').slice(0, 40);
    if (!n) throw falha('Dê um nome ao grupo', 400);
    if (A.grupos.some((g) => g.id !== menos && g.nome.toLocaleLowerCase('pt-BR') === n.toLocaleLowerCase('pt-BR'))) throw falha('Já existe um grupo com esse nome', 409);
    return n;
  };
  const ids = (v) => (Array.isArray(v) ? v : []).map(String).filter((x) => /^\w{1,40}$/.test(x)).slice(0, 200);
  function porNoGrupo(g, b) {
    for (const f of ids(b.por)) A.grupoDe[f] = g.id;
    for (const f of ids(b.tirar)) if (A.grupoDe[f] === g.id) delete A.grupoDe[f];
  }
  // um grupo que fica sem nenhuma transmissão some sozinho
  const limparGrupos = () => { const usados = new Set(Object.values(A.grupoDe)); A.grupos = A.grupos.filter((g) => usados.has(g.id)); };
  // b: { nome, por: [fontes] }
  function criarGrupo(b) {
    if (A.grupos.length >= 50) throw falha('São grupos demais', 409);
    const g = { id: crypto.randomBytes(5).toString('hex'), nome: nomeGrupo(b.nome) };
    if (!ids(b.por).length) throw falha('Escolha pelo menos uma transmissão para o grupo', 400);
    A.grupos.push(g); porNoGrupo(g, b); limparGrupos(); gravar();
    return { grupos: A.grupos, novo: g.id };
  }
  // b: { nome, por: [fontes], tirar: [fontes], ordem: [ids dos grupos] }
  function alterarGrupo(id, b) {
    const g = A.grupos.find((x) => x.id === id);
    if (!g) throw falha('Esse grupo não existe mais', 404);
    if (b.nome !== undefined) g.nome = nomeGrupo(b.nome, id);
    porNoGrupo(g, b);
    if (Array.isArray(b.ordem)) { const pos = (x) => { const i = b.ordem.indexOf(x.id); return i < 0 ? b.ordem.length : i; }; A.grupos.sort((x, y) => pos(x) - pos(y)); }
    limparGrupos(); gravar();
    return { grupos: A.grupos };
  }
  // apagar o grupo não mexe nas transmissões: elas voltam a ficar sem grupo
  function apagarGrupo(id) {
    A.grupos = A.grupos.filter((g) => g.id !== id);
    for (const [f, g] of Object.entries(A.grupoDe)) if (g === id) delete A.grupoDe[f];
    gravar();
    return { grupos: A.grupos };
  }

  async function alterar(id, b) {
    const f = await fonte(id);
    if (b.grupo !== undefined) {
      if (b.grupo && !A.grupos.some((g) => g.id === b.grupo)) throw falha('Esse grupo não existe mais', 404);
      if (b.grupo) A.grupoDe[id] = b.grupo; else delete A.grupoDe[id];
      limparGrupos();
    }
    if (typeof b.nome === 'string') {
      const n = b.nome.trim().slice(0, 60);
      if (n && n !== f.nomeOriginal) A.nomes[id] = n; else delete A.nomes[id];
    }
    if (b.controle !== undefined) {
      if (b.controle && !/^[a-f0-9]{16}$/.test(String(b.controle))) throw Object.assign(new Error('Aparelho inválido'), { status: 400 });
      if (b.controle) A.controle[id] = String(b.controle); else delete A.controle[id];
    }
    const aj = { ...ajustesDe(id) };
    let mudou = false;
    if (b.qualidade && QUALIDADES_AO_VIVO[b.qualidade] && b.qualidade !== aj.qualidade) { aj.qualidade = b.qualidade; mudou = true; }
    if ([24, 25, 30, 50, 60].includes(Number(b.fps)) && Number(b.fps) !== aj.fps) { aj.fps = Number(b.fps); mudou = true; }
    if (typeof b.som === 'boolean' && b.som !== aj.som) { aj.som = b.som; mudou = true; }
    if (mudou) { A.ajustes[id] = aj; escreverVagas(await placas()); }
    gravar();
    return (await lista()).fontes.find((x) => x.id === id);
  }

  // Um quadro (JPEG) da imagem da placa agora: para descobrir qual aparelho está ligado no HDMI dela.
  async function quadro(id) {
    const f = await fonte(id);
    if (f.cam?.conexao) return cameras.quadro(f);
    if (!A.vagas[id]) throw Object.assign(new Error('Placa sem vaga no transmissor'), { status: 409 });
    const r = await g2('/api/frame.jpeg?src=' + nomeStream(id), { espera: 12000 });
    return Buffer.from(await r.arrayBuffer());
  }

  // WebRTC: o aparelho manda a oferta (SDP); o go2rtc responde direto com os endereços dele (rede de casa e Tailnet)
  // nivel: 0 = a qualidade escolhida; 1, 2, 3 = degraus mais leves (os aparelhos com internet fraca pedem)
  async function webrtc(id, oferta, nivel = 0) {
    const f = await fonte(id);
    await garantir(f);
    const n = Number.isInteger(nivel) && nivel > 0 && nivel <= DEGRAUS.length ? nivel : 0;
    // vídeo em H.265 sem conversão, e o aparelho não disse que o toca: recebe a versão em H.264
    const h264 = f.cam && f.codec === 'h265' && !f.converter && ajustesDe(id).qualidade === 'maxima' && !/^a=rtpmap:\d+ H265\//im.test(oferta);
    try {
      const r = await g2(`/api/webrtc?src=${encodeURIComponent(nomeStream(id) + (n ? '_' + n : h264 ? '_h264' : ''))}`, { method: 'POST', headers: { 'content-type': 'application/sdp' }, body: oferta, espera: 15000 });
      return await r.text();
    } catch (e) {
      if (f.cam) throw Object.assign(new Error(f.cam.rede ? 'A câmera não respondeu. Veja se ela está ligada e tente de novo.' : `A câmera não respondeu em ${f.origem}. Veja se ela aparece por lá e tente de novo.`), { status: 502 });
      // erros do ffmpeg em palavras simples
      if (/Resource busy|Device or resource busy/i.test(e.message)) throw Object.assign(new Error('A placa está sendo usada por outro app do servidor. Feche o uso dela por lá e tente de novo.'), { status: 409 });
      if (/No such file|No such device/i.test(e.message)) { cache.em = 0; throw Object.assign(new Error('A placa foi desligada do servidor.'), { status: 404 }); }
      if (/alsa|plughw|audio/i.test(e.message) && f.som) throw Object.assign(new Error('O som da placa não abriu. Desligue o som dela em Qualidade e tente de novo.'), { status: 409 });
      throw e;
    }
  }

  // 2.0.41: Ao vivo contínuo da box: a placa como um MP4 sem fim (H.264 + Opus) pela conexão do servidor. Por TCP, o
  // que se perde na rede do celular é reenviado (o WebRTC do go2rtc não reenvia: cada perda congelava a imagem).
  async function continuo(id, nivel = 0, sinal) {
    const f = await fonte(id);
    await garantir(f);
    const n = Number.isInteger(nivel) && nivel > 0 && nivel <= DEGRAUS.length ? nivel : 0;
    const r = await fetch(`${GO2RTC}/api/stream.mp4?src=${encodeURIComponent(nomeStream(id) + (n ? '_' + n : ''))}&mp4=all`, { headers: { authorization: auth }, signal: sinal });
    if (!r.ok) throw Object.assign(new Error(`go2rtc respondeu ${r.status}`), { status: 502 });
    return r;
  }

  const refazer = async (r) => { cache.em = 0; await placas().catch(() => {}); return r; };
  const origens = {
    procurar: (b) => cameras.procurar(b),
    conectar: (b) => cameras.conectar(b),
    desconectar: (id) => refazer(cameras.desconectar(id)),
    adicionarRede: async (b) => refazer(await cameras.adicionarRede(b)),
    removerRede: (id) => refazer(cameras.removerRede(id)),
  };

  return { origens, lista, alterar, criarGrupo, alterarGrupo, apagarGrupo, webrtc, hls, quadro, continuo };
}
