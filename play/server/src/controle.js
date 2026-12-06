// Controle remoto (Calivix Remote) no player (No Ar) e no app de iPhone: as rotas /api/controle/... são as do
// motor das TVs (src/tvs/controle.js), atendidas no mesmo servidor. Aqui só entra o que o No Ar sabe: qual
// aparelho está ligado no HDMI de cada placa (o app do iPhone controla a que está no ar).
import { spawn } from 'node:child_process';

// Detecção: a imagem da placa e a tela de cada TV, reduzidas a 64×36 em tons de cinza, comparadas pela correlação.
const W = 64, H = 36;
const MINIMO = 0.6;  // parecença mínima para ligar a placa ao aparelho
const FOLGA = 0.15;  // e quanto ele precisa ganhar do segundo mais parecido (duas TVs na mesma tela inicial)

function cinza(img) {
  return new Promise((ok) => {
    if (!img?.length) return ok(null);
    const p = spawn('ffmpeg', ['-v', 'error', '-f', 'image2pipe', '-i', 'pipe:0', '-vf', `scale=${W}:${H}:flags=area,format=gray`,
      '-frames:v', '1', '-f', 'rawvideo', 'pipe:1']);
    const partes = [];
    const t = setTimeout(() => p.kill('SIGKILL'), 10000);
    p.stdout.on('data', (d) => partes.push(d));
    p.on('error', () => { clearTimeout(t); ok(null); });
    p.on('close', () => { clearTimeout(t); const b = Buffer.concat(partes); ok(b.length === W * H ? b : null); });
    p.stdin.on('error', () => {});
    p.stdin.end(img);
  });
}
// média e espalhamento: imagem quase lisa (tela preta, vídeo protegido que sai preto na foto) não serve
function medidas(a) {
  let s = 0; for (const v of a) s += v;
  const m = s / a.length; let d = 0; for (const v of a) d += (v - m) ** 2;
  return { m, d, liso: Math.sqrt(d / a.length) < 8 };
}
function correlacao(a, ma, b, mb) {
  let n = 0; for (let i = 0; i < a.length; i++) n += (a[i] - ma.m) * (b[i] - mb.m);
  return n / Math.sqrt(ma.d * mb.d);
}
// webcam não tem aparelho no HDMI: nela só vale a imagem igual
const CAMERA = /webcam|c[aâ]mera|\bcam\b/i;
const comTempo = (p, ms) => Promise.race([p, new Promise((_, rej) => setTimeout(() => rej(new Error('demorou')), ms))]);

export function criarControle({ tvs, aoVivo }) {
  async function noAr() {
    const l = await aoVivo.lista().catch(() => ({ fontes: [] }));
    return (l.fontes || []).map((f) => ({ placa: f.id, nome: f.nome, nomeOriginal: f.nomeOriginal, aparelho: f.controle || null, assistindo: f.assistindo || 0 }));
  }

  // Qual aparelho está ligado no HDMI da placa: a TV cuja tela mais se parece com a imagem da placa agora.
  // Achou com folga: guarda na placa (vale para todos os apps). Senão fica o que já estava guardado.
  const deteccoes = new Map(); // placa -> { em, p }
  function detectar(placa) {
    const ant = deteccoes.get(placa);
    if (ant && Date.now() - ant.em < 60000) return ant.p;
    const p = (async () => {
      const lista = await noAr();
      const aqui = lista.find((x) => x.placa === placa);
      const atual = aqui?.aparelho || null;
      const deOutras = new Set(lista.filter((x) => x.placa !== placa && x.aparelho).map((x) => x.aparelho));
      const ids = tvs.controle.candidatos();
      const fora = {}; // aparelho -> por que saiu da conta
      const [q, ...telas] = await Promise.all([
        aoVivo.quadro(placa).then(cinza).catch(() => null),
        ...ids.map(async (id) => {
          try {
            const t = await comTempo(tvs.controle.tela(id), 15000);
            if (!t) return null;
            if (!t.acordada) { fora[id] = 'desligada'; return null; }
            return { ...t, g: await cinza(t.png) };
          } catch (e) { fora[id] = e.message; return null; }
        }),
      ]);
      const mq = q && medidas(q);
      if (!q || mq.liso) return { aparelho: atual, detectado: false, fora, motivo: 'A imagem da placa está escura ou indisponível' };
      // Foto com imagem: compara. Foto preta com o aparelho ligado: quase sempre vídeo tocando (a camada do vídeo
      // não sai na foto em muitas TV boxes), então ele continua possível.
      const notas = [], possiveis = [];
      telas.forEach((t, i) => {
        if (!t) return;
        const id = ids[i];
        const mg = t.g && medidas(t.g);
        if (!t.g || mg.liso) { possiveis.push({ id, tipo: t.tipo, tocando: t.tocando }); return; }
        const r = correlacao(q, mq, t.g, mg);
        notas.push({ id, r });
        if (r >= 0.3) possiveis.push({ id, tipo: t.tipo, tocando: t.tocando, r }); else fora[id] = 'mostra outra imagem';
      });
      notas.sort((a, b) => b.r - a.r);
      const res = { notas: notas.map((n) => ({ id: n.id, r: Math.round(n.r * 100) / 100 })), fora };
      const [melhor, segundo] = notas;
      let achado = null, como = '';
      if (melhor && melhor.r >= MINIMO && (!segundo || melhor.r - segundo.r >= FOLGA)) { achado = melhor.id; como = 'imagem'; }
      else if (!CAMERA.test(aqui?.nome || '') && !CAMERA.test(aqui?.nomeOriginal || '')) {
        // Sem uma imagem igual: por eliminação. Fica de fora quem já está ligado em outra placa; entre os que
        // sobram, vale o único, senão o único tocando vídeo, senão a única TV box (uma TV tem a própria tela).
        const resto = possiveis.filter((x) => !deOutras.has(x.id));
        const um = (l) => (l.length === 1 ? l[0].id : null);
        if ((achado = um(resto))) como = 'único possível';
        else if ((achado = um(resto.filter((x) => x.tocando)))) como = 'único tocando vídeo';
        else if ((achado = um(resto.filter((x) => x.tipo !== 'tv')))) como = 'única TV box possível';
      }
      if (!achado) return { ...res, aparelho: atual, detectado: false, possiveis: possiveis.map((x) => x.id) };
      if (achado !== atual) {
        await aoVivo.alterar(placa, { controle: achado });
        console.log(`[controle] placa ${placa}: aparelho ${achado} detectado (${como})`);
      }
      return { ...res, aparelho: achado, detectado: true, como };
    })();
    deteccoes.set(placa, { em: Date.now(), p });
    p.catch(() => deteccoes.delete(placa));
    return p;
  }

  const json = (res, st, obj) => {
    res.writeHead(st, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
    res.end(JSON.stringify(obj));
  };

  // Devolve true quando respondeu. `ligado` fica sempre true: os apps até a 0.4.10 pediam a senha do Calivix
  // quando ele vinha false (o Play e o Calivix eram servidores separados).
  async function tratar(req, res, p, sessao) {
    if (p === '/api/controle' && req.method === 'GET') {
      json(res, 200, { ligado: true, endereco: '', ...tvs.controle.situacao(), noAr: await noAr() });
      return true;
    }
    if (p === '/api/controle/ligar') { json(res, 200, { ligado: true }); return true; }
    const m = p.match(/^\/api\/controle\/detectar\/([\w-]{1,40})$/);
    if (m && req.method === 'POST') {
      try { json(res, 200, await detectar(m[1])); } catch (e) { json(res, e.status || 500, { erro: e.message }); }
      return true;
    }
    return tvs.rotear(req, res, p, sessao);
  }
  return { tratar, detectar };
}
