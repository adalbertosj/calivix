// Controle remoto (Calivix Remote) no player (No Ar) e no app de iPhone: as rotas /api/controle/... são as do
// motor das TVs (src/tvs/controle.js), atendidas no mesmo servidor. Aqui só entra o que o No Ar sabe: qual
// aparelho está ligado no HDMI de cada placa (o app do iPhone controla a que está no ar).
import { spawn } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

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

// 2.0.42: figura (logo de canal, foto…) por cima de um botão. A imagem enviada é reduzida a no máximo 512×512 (256 até a 2.0.43) (PNG,
// guarda a transparência dos logos) e fica em <dados>/figuras/<id>.png; o id é a impressão do PNG (a mesma imagem
// enviada duas vezes vira um arquivo só) e nunca muda de conteúdo, então os apps guardam em cache para sempre.
const FIGURA_MAX = 8 * 1024 * 1024, FIGURA_LADO = 512; // 2.0.44: 512 (era 256) para aproximar no ajuste sem borrar
function reduzirFigura(img) {
  return new Promise((ok, falha) => {
    const p = spawn('ffmpeg', ['-v', 'error', '-i', 'pipe:0', '-vf', `scale='min(${FIGURA_LADO},iw)':'min(${FIGURA_LADO},ih)':force_original_aspect_ratio=decrease,format=rgba`,
      '-frames:v', '1', '-f', 'image2pipe', '-c:v', 'png', 'pipe:1']);
    const partes = [];
    const t = setTimeout(() => p.kill('SIGKILL'), 20000);
    p.stdout.on('data', (d) => partes.push(d));
    p.on('error', (e) => { clearTimeout(t); falha(e); });
    p.on('close', () => { clearTimeout(t); const b = Buffer.concat(partes); b.length > 8 ? ok(b) : falha(Object.assign(new Error('Não deu para ler essa imagem. Use PNG, JPEG, WebP ou GIF.'), { status: 400 })); });
    p.stdin.on('error', () => {});
    p.stdin.end(img);
  });
}

export function criarControle({ tvs, aoVivo, db, banco, dados = '.' }) {
  const PASTA_FIGURAS = path.join(dados, 'figuras');
  // 2.0.10: controle padrão de cada fonte, escolhido pelo usuário. Vale para as placas do Umbrel (chave = id da
  // placa) e para as fontes ligadas no próprio aparelho (chave "local:<nome da placa>"). Ganha da detecção.
  const padroes = (db.controlePadrao ||= {}); // fonte -> { aparelho, nome }
  const padraoDe = (fonte) => padroes[fonte]?.aparelho || null;
  const aparelhoPadrao = (fonte) => { const p = padraoDe(fonte); return p && !p.startsWith('super:') ? p : null; }; // só aparelho de verdade

  // 2.0.10: super controles — um controle só, montado pelo usuário, com botões de aparelhos diferentes (TV pelo
  // Android, receptor pelo infravermelho…) e etiquetas soltas. Mesmo formato do app Feixe: grade de 4 colunas;
  // botão { id, tipo:'botao', aparelho, tecla, rotulo, icone, cor, x, y, w, h } (x/w inteiros, y em meias linhas,
  // h 1–2); etiqueta { id, tipo:'etiqueta', texto, x, y } (posição livre, passo 0,05). O botão guarda só o
  // aparelho e a tecla: quem envia é o motor do controle, como num botão comum.
  const supers = (db.superControles ||= {});
  const COLUNAS = 4, NOME_SUPER = /^[^<>]{1,40}$/, TECLA_SUPER = /^[A-Z][A-Z0-9_]{0,19}$/;
  const erroS = (st, m) => Object.assign(new Error(m), { status: st });
  const passo = (v, min, max, p) => Math.min(max, Math.max(min, Number((Math.round((Number(v) || 0) / p) * p).toFixed(2))));
  function validarItens(itens) {
    if (itens == null) return [];
    if (!Array.isArray(itens) || itens.length > 200) throw erroS(400, 'Itens inválidos');
    const vistos = new Set();
    return itens.map((x) => {
      const id = String(x?.id || '');
      if (!/^[a-z0-9]{1,16}$/.test(id) || vistos.has(id)) throw erroS(400, 'Item inválido');
      vistos.add(id);
      if (x.tipo === 'etiqueta') {
        const texto = String(x.texto || '').trim().slice(0, 40);
        if (!texto || /[<>]/.test(texto)) throw erroS(400, 'Etiqueta inválida');
        return { id, tipo: 'etiqueta', texto, x: passo(x.x, 0, COLUNAS - 0.5, 0.05), y: passo(x.y, 0, 80, 0.05) };
      }
      if (x.tipo === 'trackpad') { // 2.0.13: trackpad como o do Apple Remote (setas e OK de um aparelho)
        const aparelho = String(x.aparelho || '');
        if (!/^[0-9a-f]{16}$/.test(aparelho)) throw erroS(400, 'Trackpad sem aparelho');
        const w = passo(x.w ?? 3, 2, COLUNAS, 1), h = passo(x.h ?? 3, 2, 6, 0.5);
        return { id, tipo: 'trackpad', aparelho, x: passo(x.x, 0, COLUNAS - w, 0.5), y: passo(x.y, 0, 80, 0.5), w, h };
      }
      if (x.tipo !== 'botao') throw erroS(400, 'Item inválido');
      const aparelho = String(x.aparelho || ''), tecla = String(x.tecla || '');
      if (!/^[0-9a-f]{16}$/.test(aparelho) || !TECLA_SUPER.test(tecla)) throw erroS(400, 'Botão sem aparelho ou tecla');
      const rotulo = String(x.rotulo || '').trim().slice(0, 24), icone = String(x.icone || '').trim().slice(0, 8);
      if (/[<>]/.test(rotulo + icone)) throw erroS(400, 'Nome de botão inválido');
      const cor = /^#[0-9a-f]{6}$/i.test(String(x.cor || '')) || x.cor === 'destaque' ? String(x.cor) : '';
      // 2.0.14: meias colunas — botões de ½ coluna e ½ linha, e posição de meia em meia coluna
      const w = passo(x.w ?? 1, 0.5, COLUNAS, 0.5), h = passo(x.h ?? 1, 0.5, 2, 0.5);
      const b = { id, tipo: 'botao', aparelho, tecla, rotulo, icone, cor, x: passo(x.x, 0, COLUNAS - w, 0.5), y: passo(x.y, 0, 80, 0.5), w, h };
      if (/^[0-9a-f]{16}$/.test(String(x.figura || ''))) b.figura = String(x.figura); // 2.0.42: figura por cima do botão
      if (b.figura && x.encaixe === 'inteira') b.encaixe = 'inteira'; // 2.0.43: figura inteira sobre a cor (sem cortar logos largos)
      // 2.0.44: figura ajustada à mão no ícone: a original e o ajuste (zoom e posição) para reabrir no mesmo ponto
      if (b.figura && /^[0-9a-f]{16}$/.test(String(x.figuraOrig || ''))) {
        const aj = x.ajuste || {}, n = (v, a, z) => (Number.isFinite(+v) ? Math.max(a, Math.min(z, +v)) : 0);
        b.figuraOrig = String(x.figuraOrig); b.ajuste = { z: n(aj.z, 0.01, 10) || 1, x: n(aj.x, -10, 10), y: n(aj.y, -10, 10) };
      }
      // 2.0.11: vários comandos num botão (em sequência, com espera antes de cada um, ou todos juntos).
      // aparelho/tecla repetem o primeiro, para os apps antigos.
      if (Array.isArray(x.comandos) && x.comandos.length >= 2) {
        if (x.comandos.length > 12) throw erroS(400, 'No máximo 12 comandos por botão');
        b.comandos = x.comandos.map((c, i) => {
          const ap = String(c?.aparelho || ''), te = String(c?.tecla || '');
          if (!/^[0-9a-f]{16}$/.test(ap) || !TECLA_SUPER.test(te)) throw erroS(400, 'Comando sem aparelho ou tecla');
          return { aparelho: ap, tecla: te, espera: i ? passo(c.espera ?? 0, 0, 30000, 100) : 0 };
        });
        b.modo = x.modo === 'junto' ? 'junto' : 'sequencia';
        b.aparelho = b.comandos[0].aparelho; b.tecla = b.comandos[0].tecla;
      }
      return b;
    });
  }
  const dormir = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const emAndamento = new Map(); // botão -> sequência que ainda está rodando (apertar de novo não começa outra)
  async function apertarBotao(sid, iid) {
    const b = supers[sid]?.itens?.find((i) => i.id === iid && i.tipo === 'botao');
    if (!b) throw erroS(404, 'Botão não encontrado');
    const lista = b.comandos?.length ? b.comandos : [{ aparelho: b.aparelho, tecla: b.tecla, espera: 0 }];
    const chave = sid + ':' + iid;
    if (emAndamento.has(chave)) return { ok: true, andando: true };
    const nome = (id) => tvs.controle.lista().find((a) => a.id === id)?.nome || 'aparelho';
    const um = (c) => Promise.resolve().then(() => tvs.controle.tecla(c.aparelho, c.tecla)).catch((e) => { throw erroS(e.status || 502, `${nome(c.aparelho)}: ${e.message}`); });
    if (b.modo === 'junto') {
      const r = await Promise.allSettled(lista.map(um));
      const falhou = r.find((x) => x.status === 'rejected');
      if (falhou) throw falhou.reason;
      return { ok: true };
    }
    // em sequência: o primeiro já responde; o resto segue no servidor
    const seq = (async () => {
      const erros = [];
      for (const [i, c] of lista.entries()) {
        if (i && c.espera) await dormir(c.espera);
        try { await um(c); } catch (e) { erros.push(e); if (i === 0) throw e; }
      }
      return erros;
    })().finally(() => emAndamento.delete(chave));
    emAndamento.set(chave, seq);
    seq.catch(() => {}); // um erro depois da resposta não derruba o servidor
    const primeira = await Promise.race([seq.then(() => null, (e) => e), dormir(lista[1].espera + 400).then(() => null)]);
    if (primeira) throw primeira;
    return { ok: true, comandos: lista.length };
  }
  const listaSupers = () => Object.entries(supers).map(([id, c]) => ({ id, ...c })).sort((a, b) => (a.ordem || 0) - (b.ordem || 0));
  function salvarSuper(id, b, novo) {
    const c = novo ? { colunas: COLUNAS, itens: [], ordem: Object.keys(supers).length, criadoEm: new Date().toISOString() } : supers[id];
    if (!c) throw erroS(404, 'Super controle não encontrado');
    if (novo || b.nome !== undefined) { const n = String(b.nome || '').trim(); if (!NOME_SUPER.test(n)) throw erroS(400, 'Dê um nome ao super controle'); c.nome = n; }
    if (b.itens !== undefined) c.itens = validarItens(b.itens);
    if (novo || b.fundo !== undefined) c.fundo = b.fundo === 'controle' ? 'controle' : 'plano'; // 2.0.11: montar sobre um plano ou o desenho de um controle
    if (b.ordem !== undefined) c.ordem = Number(b.ordem) || 0;
    // 2.0.42: botões extras do controle de um aparelho = um super controle preso a ele (anexo = id do aparelho). Os apps
    // mostram esses botões embaixo do controle do aparelho, e não na lista de super controles.
    if (novo && /^[0-9a-f]{16}$/.test(String(b.anexo || ''))) c.anexo = String(b.anexo);
    supers[id] = c; banco.gravar();
    return { id, ...c };
  }
  const lerCorpo = (req) => new Promise((ok) => { let t = ''; req.on('data', (d) => { t += d; if (t.length > 200000) req.destroy(); }); req.on('end', () => { try { ok(JSON.parse(t || '{}')); } catch { ok({}); } }); });

  async function noAr() {
    const l = await aoVivo.lista().catch(() => ({ fontes: [] }));
    return (l.fontes || []).map((f) => ({ placa: f.id, nome: f.nome, nomeOriginal: f.nomeOriginal, aparelho: aparelhoPadrao(f.id) || f.controle || null, padrao: padraoDe(f.id), assistindo: f.assistindo || 0 }));
  }

  // Qual aparelho está ligado no HDMI da placa: a TV cuja tela mais se parece com a imagem da placa agora.
  // Achou com folga: guarda na placa (vale para todos os apps). Senão fica o que já estava guardado.
  const deteccoes = new Map(); // placa -> { em, p }
  function detectar(placa) {
    if (aparelhoPadrao(placa)) return Promise.resolve({ aparelho: aparelhoPadrao(placa), detectado: false, padrao: true });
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
      // 2.0.29: a eliminação só preenche a placa sem aparelho, ou troca um que a imagem descartou. Um aparelho já
      // guardado que não dá para comparar (infravermelho, box desligada ou fora da rede) fica: quem escolheu foi o usuário.
      else if ((!atual || fora[atual] === 'mostra outra imagem') && !CAMERA.test(aqui?.nome || '') && !CAMERA.test(aqui?.nomeOriginal || '')) {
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
      json(res, 200, { ligado: true, endereco: '', ...tvs.controle.situacao(), noAr: await noAr(), padroes, supers: listaSupers() });
      return true;
    }
    // 2.0.11: apertar um botão de vários comandos; quem executa é o servidor (a sequência não depende do app aberto)
    const mb = p.match(/^\/api\/controle\/supers\/([0-9a-f]{16})\/botoes\/([a-z0-9]{1,16})$/);
    if (mb && req.method === 'POST') {
      try { json(res, 200, await apertarBotao(mb[1], mb[2])); }
      catch (e) { json(res, e.status || 500, { erro: e.message }); }
      return true;
    }
    if (p === '/api/controle/supers' && req.method === 'GET') { json(res, 200, { supers: listaSupers() }); return true; }
    // 2.0.42: figuras dos botões. POST com a imagem no corpo (até 8 MB) → { figura: id }; GET devolve o PNG reduzido.
    if (p === '/api/controle/figuras' && req.method === 'POST') {
      try {
        const partes = []; let n = 0;
        for await (const c of req) { n += c.length; if (n > FIGURA_MAX) throw erroS(413, 'Imagem grande demais (máximo 8 MB)'); partes.push(c); }
        if (!n) throw erroS(400, 'Envie uma imagem');
        const png = await reduzirFigura(Buffer.concat(partes));
        const id = crypto.createHash('sha256').update(png).digest('hex').slice(0, 16);
        fs.mkdirSync(PASTA_FIGURAS, { recursive: true });
        const arq = path.join(PASTA_FIGURAS, id + '.png');
        if (!fs.existsSync(arq)) fs.writeFileSync(arq, png);
        json(res, 200, { figura: id, bytes: png.length });
      } catch (e) { json(res, e.status || 500, { erro: e.message }); }
      return true;
    }
    const mf = p.match(/^\/api\/controle\/figuras\/([0-9a-f]{16})(?:\.png)?$/);
    if (mf && req.method === 'GET') {
      fs.readFile(path.join(PASTA_FIGURAS, mf[1] + '.png'), (e, b) => {
        if (e) return json(res, 404, { erro: 'Figura não encontrada' });
        res.writeHead(200, { 'content-type': 'image/png', 'content-length': b.length, 'cache-control': 'private, max-age=31536000, immutable', etag: `"${mf[1]}"` });
        res.end(b);
      });
      return true;
    }
    const ms = p.match(/^\/api\/controle\/supers(?:\/([0-9a-f]{16}))?$/);
    if (ms && ['POST', 'PATCH', 'DELETE'].includes(req.method) && (req.method === 'POST') === !ms[1]) {
      try {
        if (req.method === 'POST') {
          const b = await lerCorpo(req);
          // um anexo só por aparelho: pedir de novo devolve o que já existe
          const ja = b.anexo && listaSupers().find((x) => x.anexo === b.anexo);
          json(res, 200, ja || salvarSuper(crypto.randomBytes(8).toString('hex'), b, true));
        }
        else if (req.method === 'PATCH') json(res, 200, salvarSuper(ms[1], await lerCorpo(req), false));
        else { if (!supers[ms[1]]) throw erroS(404, 'Super controle não encontrado'); delete supers[ms[1]]; banco.gravar(); json(res, 200, { ok: true }); }
      } catch (e) { json(res, e.status || 500, { erro: e.message }); }
      return true;
    }
    // PUT /api/controle/padrao { fonte, nome, aparelho } (aparelho vazio: tira o padrão da fonte)
    if (p === '/api/controle/padrao' && req.method === 'PUT') {
      const b = await lerCorpo(req);
      const fonte = String(b.fonte || '').slice(0, 120), aparelho = String(b.aparelho || '');
      if (!/^(local:.{1,100}|[\w-]{1,40})$/.test(fonte)) { json(res, 400, { erro: 'Fonte inválida' }); return true; }
      const existe = aparelho.startsWith('super:') ? !!supers[aparelho.slice(6)] : tvs.controle.situacao().aparelhos.some((a) => a.id === aparelho);
      if (aparelho && !existe) { json(res, 404, { erro: 'Aparelho não encontrado' }); return true; }
      if (aparelho) padroes[fonte] = { aparelho, nome: String(b.nome || padroes[fonte]?.nome || '').slice(0, 80) }; else delete padroes[fonte];
      deteccoes.delete(fonte); banco.gravar();
      json(res, 200, { padroes });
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
