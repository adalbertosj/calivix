// Calivix — aba "Ao vivo", em duas partes:
//  • Na Mão: imagem e som de uma placa de captura USB ligada a ESTE aparelho. A placa aparece para o sistema
//    como uma câmera (UVC) e um microfone (UAC). As resoluções que ela entrega de verdade são detectadas e a
//    imagem vai direto para a tela, com o menor atraso possível (sem passar pelo servidor). Os nomes dados às
//    placas ficam só neste aparelho.
//  • No Ar: as placas ligadas no Umbrel, transmitidas pelo servidor (noar.js). A lista, os nomes e a qualidade
//    são os mesmos em todos os aparelhos.
'use strict';

const AoVivo = (() => {
  // iPhone não aceita placa de captura (só o iPad, com USB-C)
  const disponivel = () => !/iPhone|iPod/.test(navigator.userAgent) && !!(navigator.mediaDevices && navigator.mediaDevices.getUserMedia && window.isSecureContext);
  // nomes comuns de placas de captura (para escolher sozinho, em vez da câmera do computador)
  const PARECE_PLACA = /captur|capture|cam ?link|hdmi|usb video|uvc|elgato|avermedia|live gamer|ezcap|macrosilicon|ms210|ms2130|guermok|hagibis|razer ripsaw|magewell|video ?grabber|av to usb|usb3\.?0 video/i;
  const PARECE_CAMERA = /facetime|isight|webcam integrada|integrated|built-?in|continuity|iphone|ipad|desk view|frontal|traseira|front camera|back camera|ultra ?wide|ultra-angular|grande-angular|teleobjetiva|telephoto|truedepth|lidar/i;
  const RESOLUCOES = [[3840, 2160], [2560, 1440], [1920, 1200], [1920, 1080], [1680, 1050], [1600, 1200], [1440, 900], [1366, 768], [1280, 1024], [1280, 960], [1280, 800], [1280, 720], [1024, 768], [800, 600], [720, 576], [720, 480], [640, 480]];
  const QUADROS = [60, 59.94, 50, 30, 29.97, 25, 24];

  let dispositivos = { video: [], audio: [] };
  let liberado = false;      // o sistema já deixou ver os nomes das placas
  let detectando = false;
  let V = null;              // tela ao vivo aberta

  let sub = null; // 'mao' | 'ar' (lido das preferências ao abrir a aba)
  const salvo = (k, d) => pref.get('aovivo.' + k, d);
  const salvar = (k, v) => pref.set('aovivo.' + k, v);
  const modosSalvos = (id) => { try { return JSON.parse(localStorage.getItem('play.aovivo.modos.' + id) || 'null'); } catch { return null; } };
  const salvarModos = (id, m) => { try { localStorage.setItem('play.aovivo.modos.' + id, JSON.stringify(m)); } catch {} };
  // nomes que você deu às placas ligadas neste aparelho (por id do sistema e, de reserva, pelo nome de fábrica)
  const nomesLocais = () => pref.get('aovivo.nomes', {});
  const nomeLocal = (d, i = 0) => { const n = nomesLocais(); return n[d.deviceId] || (d.label && n['rotulo:' + d.label]) || d.label || 'Câmera ' + (i + 1); };
  function renomearLocal(d) {
    renomear(d.label || 'Placa de captura', nomeLocal(d), 'O nome fica só neste aparelho.', (nome) => {
      const n = nomesLocais();
      delete n[d.deviceId]; if (d.label) delete n['rotulo:' + d.label];
      if (nome && nome !== d.label) { n[d.deviceId] = nome; if (d.label) n['rotulo:' + d.label] = nome; }
      pref.set('aovivo.nomes', n);
      const el = $('#lista'); if (el) desenharAba(el);
    });
  }
  // janela de dar nome (vazio = volta ao nome de fábrica)
  // origem: o aplicativo que compartilha a câmera (o nome de lá não muda)
  function renomear(original, atual, nota, salvarNome, origem) {
    janela(`<h2>${origem ? 'Nome da câmera' : 'Nome da placa'}</h2>
      <label class="campo"><span>Nome</span><input id="nomeAo" maxlength="60" value="${h(atual)}" placeholder="${h(original)}"></label>
      <p class="fraco" style="font-size:13px">${h(nota)} ${origem ? `Em ${h(origem)}, ela continua como “${h(original)}”.` : `Nome de fábrica: ${h(original)}.`}</p>
      <div class="acoes"><button class="b" data-orig>${origem ? 'Usar o original' : 'Usar o de fábrica'}</button><button class="b" data-fechar>Cancelar</button><button class="b p" data-ok>Salvar</button></div>`, (cx, fecharJ) => {
      const inp = cx.querySelector('#nomeAo');
      inp.focus(); inp.select();
      const ok = (v) => { fecharJ(); salvarNome(v.trim()); };
      cx.querySelector('[data-fechar]').onclick = fecharJ;
      cx.querySelector('[data-orig]').onclick = () => ok('');
      cx.querySelector('[data-ok]').onclick = () => ok(inp.value);
      inp.onkeydown = (e) => { if (e.key === 'Enter') ok(inp.value); };
    });
  }
  const nomeModo = (m) => `${m.w}×${m.h}${m.fps ? ` · ${Math.round(m.fps * 100) / 100} fps` : ''}`;
  const parar = (s) => s && s.getTracks().forEach((t) => t.stop());

  async function listar() {
    const todos = await navigator.mediaDevices.enumerateDevices();
    dispositivos.video = todos.filter((d) => d.kind === 'videoinput');
    dispositivos.audio = todos.filter((d) => d.kind === 'audioinput' && d.deviceId !== 'default' && d.deviceId !== 'communications');
    liberado = dispositivos.video.some((d) => d.label);
  }

  // pede ao sistema para usar câmera e microfone (só assim os nomes das placas aparecem)
  async function liberar() {
    let s;
    try { s = await navigator.mediaDevices.getUserMedia({ video: true, audio: true }); }
    catch { s = await navigator.mediaDevices.getUserMedia({ video: true }); }
    parar(s);
    await listar();
  }

  function placaPadrao() {
    const v = dispositivos.video;
    return v.find((d) => d.deviceId === salvo('video')) || v.find((d) => PARECE_PLACA.test(d.label)) || v.find((d) => !PARECE_CAMERA.test(d.label)) || v[0];
  }
  // o som da mesma placa: mesmo groupId (mesmo aparelho USB) ou nome parecido
  function audioDa(placa) {
    const a = dispositivos.audio;
    if (!placa) return null;
    const s = salvo('audio:' + placa.deviceId, null);
    if (s === 'nenhum') return null;
    return a.find((d) => d.deviceId === s) || a.find((d) => d.groupId && d.groupId === placa.groupId)
      || a.find((d) => placa.label && d.label && d.label.split(/[\s(]/)[0] === placa.label.split(/[\s(]/)[0] && PARECE_PLACA.test(d.label))
      || a.find((d) => PARECE_PLACA.test(d.label)) || null;
  }

  // Descobre os modos que a placa entrega sem o computador redimensionar (resizeMode "none").
  async function detectarModos(placa, aoAndar) {
    const guardado = modosSalvos(placa.deviceId);
    if (guardado?.length) return guardado;
    const s = await navigator.mediaDevices.getUserMedia({ video: { deviceId: { exact: placa.deviceId } } });
    const t = s.getVideoTracks()[0];
    const modos = [];
    try {
      const cap = t.getCapabilities ? t.getCapabilities() : {};
      const maxW = cap.width?.max || 3840, maxH = cap.height?.max || 2160, maxF = cap.frameRate?.max || 60;
      const nativo = !cap.resizeMode || cap.resizeMode.includes('none');
      const candidatas = RESOLUCOES.filter(([w, hh]) => w <= maxW && hh <= maxH);
      let n = 0;
      for (const [w, hh] of candidatas) {
        aoAndar?.(++n / candidatas.length);
        for (const fps of QUADROS.filter((f) => f <= maxF + 0.5)) {
          try {
            await t.applyConstraints({ width: { exact: w }, height: { exact: hh }, frameRate: { exact: fps }, ...(nativo ? { resizeMode: 'none' } : {}) });
            const st = t.getSettings();
            if (st.width !== w || st.height !== hh) continue;
            const real = Math.round((st.frameRate || fps) * 100) / 100;
            if (!modos.some((m) => m.w === w && m.h === hh && Math.abs(m.fps - real) < 0.5)) modos.push({ w, h: hh, fps: real });
          } catch {}
        }
      }
      // sem resultado (algumas placas não aceitam "exact"): fica a resolução máxima informada
      if (!modos.length && cap.width?.max) modos.push({ w: cap.width.max, h: cap.height.max, fps: Math.round(maxF) });
    } finally { parar(s); }
    modos.sort((a, b) => b.w * b.h - a.w * a.h || b.fps - a.fps);
    if (modos.length) salvarModos(placa.deviceId, modos);
    return modos;
  }

  // ---------- aba (com as duas partes) ----------
  function desenharAba(el) {
    if (!sub) sub = pref.get('aovivo.sub', null) || (disponivel() ? 'mao' : 'ar');
    el.innerHTML = `<div class="subabas">
        <button class="sub ${sub === 'mao' ? 'on' : ''}" data-sub="mao"><b>Na Mão</b><small>placa ligada neste aparelho</small></button>
        <button class="sub ${sub === 'ar' ? 'on' : ''}" data-sub="ar"><b>No Ar</b><small>placas e câmeras do servidor</small></button>
      </div><div id="subAo"></div>`;
    el.querySelectorAll('[data-sub]').forEach((b) => b.onclick = () => { sub = b.dataset.sub; pref.set('aovivo.sub', sub); desenharAba(el); });
    const alvo = $('#subAo', el);
    pararLista();
    if (sub === 'ar') desenharNoAr(alvo); else desenharNaMao(alvo);
  }

  async function desenharNaMao(el) {
    if (!disponivel()) {
      el.innerHTML = /iPhone|iPod/.test(navigator.userAgent)
        ? `<div class="vazio"><p>O iPhone não aceita placa de captura.</p><p class="fraco">Para ver uma placa ligada no servidor, use <b>No Ar</b>.</p></div>`
        : `<div class="vazio"><p>Este navegador não deixa usar uma placa de captura aqui.</p><p class="fraco">Use o app do Calivix no Mac, no Windows ou no iPad com a placa ligada no USB (no navegador, a página precisa estar no endereço https da Tailnet). Para ver uma placa ligada no servidor, use <b>No Ar</b>.</p></div>`;
      return;
    }
    el.innerHTML = '<div class="vazio">Procurando placas de captura…</div>';
    try { await listar(); } catch {}
    if (!liberado) {
      el.innerHTML = `<div class="aovivo"><div class="caixaAo">
        <h2>Na Mão</h2>
        <p>Ligue a placa de captura no USB deste ${h(SHELL?.plataforma === 'windows' ? 'computador' : 'aparelho')} para ver e ouvir a fonte ligada a ela (videogame, câmera, outro computador…).</p>
        <p class="fraco">O sistema vai pedir permissão para usar a câmera e o microfone: é assim que ele chama a placa de captura.</p>
        <button class="b p" id="liberar">Procurar placa de captura</button><p class="erro" id="erroAo"></p></div></div>`;
      $('#liberar', el).onclick = async () => {
        try { await liberar(); desenharNaMao(el); }
        catch (e) { $('#erroAo', el).textContent = e?.name === 'NotAllowedError' ? 'Sem permissão para usar a placa. No Mac: Ajustes do Sistema › Privacidade e Segurança › Câmera e Microfone › Calivix.' : (e?.name === 'NotFoundError' ? 'Nenhuma placa de captura ou câmera encontrada. Confira o cabo USB.' : String(e?.message || e)); }
      };
      return;
    }
    if (!dispositivos.video.length) {
      el.innerHTML = '<div class="vazio"><p>Nenhuma placa de captura encontrada.</p><p class="fraco">Ligue a placa no USB: ela aparece aqui sozinha.</p></div>';
      return;
    }
    const placa = placaPadrao();
    const audio = audioDa(placa);
    el.innerHTML = `<div class="aovivo"><div class="caixaAo">
      <h2>Na Mão</h2>
      <label class="campo"><span>Placa de captura</span><div class="linha" style="flex-wrap:nowrap"><select id="selPlaca" style="flex:1">${dispositivos.video.map((d, i) => `<option value="${h(d.deviceId)}" ${d.deviceId === placa.deviceId ? 'selected' : ''}>${h(nomeLocal(d, i))}</option>`).join('')}</select><button class="b" id="renomearAo">Renomear</button></div></label>
      <div class="linha" style="flex-wrap:nowrap"><label class="campo" style="flex:2"><span>Resolução</span><select id="selModo" disabled><option>Detectando…</option></select></label>
      <label class="campo" style="flex:1"><span>Quadros por segundo</span><select id="selFps" disabled><option>—</option></select></label></div>
      <label class="campo"><span>Som</span><select id="selAudio"><option value="nenhum">Sem som</option>${dispositivos.audio.map((d, i) => `<option value="${h(d.deviceId)}" ${audio && d.deviceId === audio.deviceId ? 'selected' : ''}>${h(d.label || 'Entrada ' + (i + 1))}</option>`).join('')}</select></label>
      <div class="linha" style="margin-top:16px"><button class="b p" id="assistirAo" disabled>Assistir</button><button class="b" id="redetectar">Detectar resoluções de novo</button></div>
      <p class="fraco" id="infoAo"></p></div></div>`;
    const selModo = $('#selModo', el), selFps = $('#selFps', el);
    let modos = [];
    const resolucoes = () => [...new Map(modos.map((m) => [m.w + 'x' + m.h, m])).values()];
    // quadros por segundo da resolução escolhida (59,94 e 60 contam como o mesmo, ficando o maior)
    const quadrosDe = (w, hh) => {
      const lista = modos.filter((m) => m.w === w && m.h === hh).sort((a, b) => b.fps - a.fps);
      return lista.filter((m, i) => !lista.slice(0, i).some((o) => Math.abs(o.fps - m.fps) < 0.6 || Math.round(o.fps) === Math.round(m.fps)));
    };
    const modoEscolhido = () => {
      const [w, hh] = (selModo.value || '').split('x').map(Number);
      return quadrosDe(w, hh).find((m) => String(m.fps) === selFps.value) || quadrosDe(w, hh)[0] || null;
    };
    const preencherFps = (prefFps) => {
      const [w, hh] = (selModo.value || '').split('x').map(Number);
      const q = quadrosDe(w, hh);
      selFps.innerHTML = q.map((m) => `<option value="${m.fps}" ${prefFps && Math.abs(prefFps - m.fps) < 0.6 ? 'selected' : ''}>${Math.round(m.fps * 100) / 100}</option>`).join('') || '<option>—</option>';
      selFps.disabled = q.length < 2;
    };
    const lembrar = () => { const m = modoEscolhido(); if (m) salvar('modo:' + $('#selPlaca', el).value, m); };
    const preencherModos = async (forcar) => {
      const id = $('#selPlaca', el).value;
      const p = dispositivos.video.find((d) => d.deviceId === id);
      if (forcar) salvarModos(id, []);
      selModo.disabled = selFps.disabled = true; $('#assistirAo', el).disabled = true;
      selModo.innerHTML = '<option>Detectando resoluções…</option>';
      try {
        detectando = true;
        modos = await detectarModos(p, (f) => { selModo.innerHTML = `<option>Detectando resoluções… ${Math.round(f * 100)}%</option>`; });
        const pref0 = salvo('modo:' + id, null);
        // sem escolha guardada: a maior resolução, no maior número de quadros
        selModo.innerHTML = resolucoes().map((m) => `<option value="${m.w}x${m.h}" ${pref0 && pref0.w === m.w && pref0.h === m.h ? 'selected' : ''}>${m.w}×${m.h}</option>`).join('') || '<option value="">Automática</option>';
        preencherFps(pref0?.fps);
        selModo.disabled = !modos.length; $('#assistirAo', el).disabled = false;
        const nRes = resolucoes().length;
        $('#infoAo', el).textContent = modos.length ? `Esta placa entrega ${nRes} ${nRes === 1 ? 'resolução' : 'resoluções'}, até ${Math.round(Math.max(...modos.map((m) => m.fps)))} quadros por segundo.` : 'A placa não informou as resoluções: será usada a automática.';
      } catch (e) {
        selModo.innerHTML = '<option>—</option>';
        $('#infoAo', el).textContent = e?.name === 'NotReadableError' ? 'A placa está sendo usada por outro programa (OBS, Zoom…). Feche-o e tente de novo.'
          : e?.name === 'NotAllowedError' ? 'Sem permissão para usar a placa. No Mac: Ajustes do Sistema › Privacidade e Segurança › Câmera e Microfone › ligue o Calivix.'
          : 'Não deu para abrir a placa: ' + (e?.message || e);
      } finally { detectando = false; }
    };
    $('#selPlaca', el).onchange = () => {
      salvar('video', $('#selPlaca', el).value);
      const a = audioDa(dispositivos.video.find((d) => d.deviceId === $('#selPlaca', el).value));
      $('#selAudio', el).value = a ? a.deviceId : 'nenhum';
      preencherModos();
    };
    $('#renomearAo', el).onclick = () => renomearLocal(dispositivos.video.find((d) => d.deviceId === $('#selPlaca', el).value));
    $('#selAudio', el).onchange = () => salvar('audio:' + $('#selPlaca', el).value, $('#selAudio', el).value);
    selModo.onchange = () => { preencherFps(); lembrar(); };
    selFps.onchange = lembrar;
    $('#redetectar', el).onclick = () => preencherModos(true);
    $('#assistirAo', el).onclick = () => {
      lembrar();
      const opcoes = resolucoes().flatMap((r) => quadrosDe(r.w, r.h));
      abrir({ id: $('#selPlaca', el).value, nome: $('#selPlaca option:checked', el).textContent, audio: $('#selAudio', el).value, modo: modoEscolhido(), modos: opcoes });
    };
    preencherModos();
  }

  // ---------- No Ar: placas do Umbrel ----------
  let timerLista = null, ultimaLista = '';
  function pararLista() { clearTimeout(timerLista); timerLista = null; ultimaLista = ''; }
  const descricaoFonte = (f) => {
    const p = [];
    if (f.origem) p.push(f.origem);
    if (f.modo) p.push(`${f.modo.saidaAltura}p · ${Math.round(f.modo.fps)} fps`);
    const q = (NA.qualidades || []).find((x) => x.id === f.ajustes.qualidade);
    if (q) p.push(f.origem && q.id === 'maxima' ? 'Original' : q.nome.replace(/ \(.*\)/, ''));
    p.push(f.temSom ? (f.ajustes.som ? 'com som' : 'som desligado') : 'sem som');
    if (f.assistindo) p.push(f.assistindo === 1 ? '1 assistindo' : f.assistindo + ' assistindo');
    return p.join(' · ');
  };
  let NA = { fontes: [] }; // última lista do servidor
  const CHAVE_LISTA = 'calivix.noar.lista';
  const escolhidas = () => { try { const v = JSON.parse(localStorage.getItem(CHAVE_LISTA) || '[]'); return Array.isArray(v) ? v : []; } catch { return []; } };
  const guardarEscolhidas = (v) => { try { localStorage.setItem(CHAVE_LISTA, JSON.stringify([...new Set(v)])); } catch {} };

  const EM_USO = 'Em uso por outro aplicativo do servidor. Se ele compartilhar câmeras, peça acesso em Adicionar.';
  // janela "Adicionar": as placas e câmeras que ainda não estão na lista, os aplicativos deste servidor que compartilham
  // câmeras (formato aberto: docs/cameras-compartilhadas.md), outro servidor e câmeras de rede
  function adicionarAr(el) {
    let apps = null, ultimo = '';
    const plural = (n) => (n === 1 ? '1 câmera' : n + ' câmeras');
    const montar = (cx) => {
      const minhas = escolhidas();
      const fora = (NA.fontes || []).filter((f) => !minhas.includes(f.id));
      const conexoes = NA.conexoes || [], rede = NA.rede || [];
      const novos = (apps || []).filter((a) => !conexoes.some((c) => c.id === a.id));
      const titulo = (a) => h(a.app) + (a.servidor ? ` <span class="fraco">· ${h(a.servidor)}</span>` : '');
      const estado = (c) => (c.estado === 'pendente' ? `Aprove o pedido em ${h(c.app)}. Confira o código <b>${h(c.codigo || '')}</b>.` : c.erro ? h(c.erro) : plural(c.cameras) + ' no No Ar');
      const html = `<div class="fontesAr" style="padding:0">${fora.map((f) => `<div class="caixaAo fonteAr${f.ocupada ? ' presa' : ''}" style="width:100%;box-sizing:border-box${f.ocupada ? ';opacity:.6' : ''}">
          <div class="nomeAr"><h2>${h(f.nome)}</h2></div>
          <p class="fraco">${f.ocupada ? EM_USO.replace(' em Adicionar', ' abaixo') : h(descricaoFonte(f))}</p>
          ${f.ocupada ? '' : `<div class="linha"><button class="b p" data-ad="${h(f.id)}">Adicionar</button></div>`}
        </div>`).join('') || `<p class="fraco">${(NA.fontes || []).length ? 'Todas as placas e câmeras já estão na sua lista.' : 'Nenhuma placa ou câmera ligada no servidor.'}</p>`}
        ${conexoes.length || novos.length ? '<h3 style="margin:8px 0 0">Câmeras de outros aplicativos</h3>' : ''}
        ${conexoes.map((c) => `<div class="caixaAo fonteAr" style="width:100%;box-sizing:border-box"><div class="nomeAr"><h2>${titulo(c)}</h2></div><p class="fraco">${estado(c)}</p>
          <div class="linha">${['ligada', 'pendente'].includes(c.estado) ? '' : `<button class="b p" data-pedir="${h(c.id)}">Pedir de novo</button>`}<button class="b" data-sair="${h(c.id)}">${c.estado === 'ligada' ? 'Desconectar' : c.estado === 'pendente' ? 'Cancelar pedido' : 'Remover'}</button></div></div>`).join('')}
        ${novos.map((a) => `<div class="caixaAo fonteAr" style="width:100%;box-sizing:border-box"><div class="nomeAr"><h2>${titulo(a)}</h2></div><p class="fraco">Compartilha câmeras. Quem administra ${h(a.app)} precisa aprovar.</p>
          <div class="linha"><button class="b p" data-pedir="${h(a.id)}">Pedir acesso</button></div></div>`).join('')}
        ${rede.length ? `<h3 style="margin:8px 0 0">Câmeras de rede</h3>${rede.map((r) => `<div class="caixaAo fonteAr" style="width:100%;box-sizing:border-box"><div class="nomeAr"><h2>${h(r.nome)}</h2></div><p class="fraco">${h(r.endereco)}</p><div class="linha"><button class="b" data-tirarrede="${h(r.id)}">Remover do servidor</button></div></div>`).join('')}` : ''}
        ${apps ? '' : '<p class="fraco">Procurando câmeras compartilhadas neste servidor…</p>'}</div>`;
      if (html === ultimo) return; // não troca o botão que a pessoa está tocando
      ultimo = html;
      cx.querySelector('#placasAd').innerHTML = html;
      const fazer = (b, f) => { b.onclick = async () => { b.disabled = true; try { await f(); await reler(); } catch (e) { aviso(e.message); b.disabled = false; } if (cx.isConnected) montar(cx); }; };
      cx.querySelectorAll('[data-ad]').forEach((b) => b.onclick = () => { guardarEscolhidas([...escolhidas(), b.dataset.ad]); ultimaLista = ''; desenharNoAr(el, true); montar(cx); });
      cx.querySelectorAll('[data-pedir]').forEach((b) => fazer(b, () => api('/api/aovivo/conexoes', 'POST', { id: b.dataset.pedir })));
      cx.querySelectorAll('[data-sair]').forEach((b) => fazer(b, () => api('/api/aovivo/conexoes/' + b.dataset.sair, 'DELETE')));
      cx.querySelectorAll('[data-tirarrede]').forEach((b) => fazer(b, () => api('/api/aovivo/rede/' + b.dataset.tirarrede, 'DELETE')));
    };
    const reler = async () => { const j = await api('/api/aovivo'); if (j?.fontes) NA = j; };
    janela(`<h2>Adicionar placa ou câmera</h2>
      <div id="placasAd"></div>
      <div class="acoes" style="flex-wrap:wrap"><button class="b" data-servidor>Outro servidor…</button><button class="b" data-rede>Câmera de rede…</button><button class="b p" data-fechar>Pronto</button></div>`, (cx, fecharJ) => {
      montar(cx);
      cx.querySelector('[data-fechar]').onclick = () => { fecharJ(); ultimaLista = ''; desenharNoAr(el, true); };
      cx.querySelector('[data-servidor]').onclick = () => { fecharJ(); outroServidorAr(el); };
      cx.querySelector('[data-rede]').onclick = () => { fecharJ(); cameraRedeAr(el); };
      api('/api/aovivo/procurar', 'POST', {}).then((r) => { apps = r.aplicativos || []; }, () => { apps = []; }).then(() => { if (cx.isConnected) montar(cx); });
      // a janela acompanha as placas que ficam livres ou presas e os pedidos aprovados enquanto está aberta
      const vigia = setInterval(async () => {
        if (!cx.isConnected) return clearInterval(vigia);
        try { await reler(); if (cx.isConnected) montar(cx); } catch {}
      }, 3000);
    });
  }

  // câmeras compartilhadas por aplicativos de outro servidor: basta o endereço; o acesso é aprovado por lá
  function outroServidorAr(el) {
    janela(`<h2>Câmeras de outro servidor</h2>
      <p class="fraco" style="font-size:13px">Escreva o endereço do servidor. O Calivix procura os aplicativos que compartilham câmeras nele.</p>
      <div class="campo"><span>Endereço</span><input id="srvEnd" placeholder="192.168.0.10" autocapitalize="off" autocorrect="off" spellcheck="false"></div>
      <div id="srvAchou"></div>
      <div class="acoes"><button class="b" data-fechar>Voltar</button><button class="b p" data-ok>Procurar</button></div>`, (cx, fecharJ) => {
      cx.querySelector('[data-fechar]').onclick = () => { fecharJ(); adicionarAr(el); };
      const ok = cx.querySelector('[data-ok]'), caixa = cx.querySelector('#srvAchou'), campo = cx.querySelector('#srvEnd');
      campo.onkeydown = (e) => { if (e.key === 'Enter' && !ok.disabled) ok.click(); };
      ok.onclick = async () => {
        if (!campo.value.trim()) return campo.focus();
        ok.disabled = true; ok.textContent = 'Procurando…'; caixa.innerHTML = '';
        try {
          const { aplicativos } = await api('/api/aovivo/procurar', 'POST', { endereco: campo.value });
          caixa.innerHTML = aplicativos.map((a) => `<div class="caixaAo fonteAr" style="width:100%;box-sizing:border-box;margin-top:10px"><div class="nomeAr"><h2>${h(a.app)}${a.servidor ? ` <span class="fraco">· ${h(a.servidor)}</span>` : ''}</h2></div>
            ${a.estado === 'ligada' ? '<p class="fraco">Já conectado.</p>' : `<div class="linha"><button class="b p" data-pedir="${h(a.id)}">Pedir acesso</button></div>`}</div>`).join('')
            || '<p class="fraco">Nenhum aplicativo desse servidor está compartilhando câmeras. Veja se o compartilhamento está ligado nele.</p>';
          caixa.querySelectorAll('[data-pedir]').forEach((b) => b.onclick = async () => {
            b.disabled = true;
            try { await api('/api/aovivo/conexoes', 'POST', { id: b.dataset.pedir }); const j = await api('/api/aovivo'); if (j?.fontes) NA = j; fecharJ(); adicionarAr(el); } catch (e) { aviso(e.message); b.disabled = false; }
          });
        } catch (e) { aviso(e.message); }
        ok.disabled = false; ok.textContent = 'Procurar';
      };
    });
  }

  // câmera de rede de qualquer marca (ONVIF pelo endereço dela, ou o endereço RTSP completo)
  function cameraRedeAr(el) {
    janela(`<h2>Câmera de rede</h2>
      <p class="fraco" style="font-size:13px">Para câmeras com ONVIF, basta o endereço dela. Nas outras, use o endereço RTSP completo, que está no manual.</p>
      <div class="campo"><span>Endereço</span><input id="redeEnd" placeholder="192.168.0.20 ou rtsp://…" autocapitalize="off" autocorrect="off" spellcheck="false"></div>
      <div class="campo"><span>Usuário</span><input id="redeUsu" autocapitalize="off" autocorrect="off" autocomplete="off" spellcheck="false"></div>
      <div class="campo"><span>Senha</span><input id="redeSen" type="password" autocomplete="new-password"></div>
      <div class="campo"><span>Nome</span><input id="redeNome" maxlength="60" placeholder="Entrada"></div>
      <div class="acoes"><button class="b" data-fechar>Voltar</button><button class="b p" data-ok>Adicionar</button></div>`, (cx, fecharJ) => {
      cx.querySelector('[data-fechar]').onclick = () => { fecharJ(); adicionarAr(el); };
      const ok = cx.querySelector('[data-ok]'), v = (q) => cx.querySelector(q).value;
      ok.onclick = async () => {
        if (!v('#redeEnd').trim()) return cx.querySelector('#redeEnd').focus();
        ok.disabled = true; ok.textContent = 'Testando a câmera…';
        try {
          const r = await api('/api/aovivo/rede', 'POST', { endereco: v('#redeEnd'), usuario: v('#redeUsu'), senha: v('#redeSen'), nome: v('#redeNome') });
          guardarEscolhidas([...escolhidas(), r.nova]); fecharJ(); ultimaLista = ''; desenharNoAr(el, true);
        } catch (e) { aviso(e.message); ok.disabled = false; ok.textContent = 'Adicionar'; }
      };
    });
  }

  async function desenharNoAr(el, silencioso) {
    if (!silencioso) el.innerHTML = '<div class="vazio">Procurando placas e câmeras…</div>';
    let j;
    try { j = await api('/api/aovivo'); }
    catch (e) { if (!silencioso) el.innerHTML = `<div class="vazio"><p>Não deu para falar com o servidor.</p><p class="fraco">${h(e.message)}</p></div>`; return agendar(el); }
    if (!document.body.contains(el) || sub !== 'ar') return;
    NA = j;
    const assinatura = JSON.stringify(j);
    if (silencioso && assinatura === ultimaLista) return agendar(el);
    if (silencioso && $('.modal')) return agendar(el); // não mexe na tela com uma janela aberta
    ultimaLista = assinatura;
    if (!j.disponivel) el.innerHTML = `<div class="vazio"><p>A transmissão pelo servidor não está funcionando.</p><p class="fraco">${h(j.motivo || '')}</p></div>`;
    else if (!j.fontes.length) el.innerHTML = `<div class="vazio"><p>Nenhuma placa ou câmera no servidor.</p><p class="fraco">Ligue a placa numa porta USB do servidor: ela aparece aqui sozinha, para todos os seus aparelhos.</p><button class="b p" data-adicionar>Adicionar câmera…</button></div>`;
    else {
      // 2.0.24: cada aparelho tem a sua lista de placas. No começo ela vem vazia; o botão "Adicionar placa" mostra as
      // placas do Umbrel e só deixa adicionar as que nenhum outro app está usando. Assim a lista não pisca mais com
      // placas presas que somem depois de alguns segundos.
      const minhas = escolhidas();
      const naLista = j.fontes.filter((f) => minhas.includes(f.id));
      const fora = j.fontes.filter((f) => !minhas.includes(f.id));
      const cartao = (f) => `<div class="caixaAo fonteAr${f.ocupada ? ' presa' : ''}">
        <div class="nomeAr"><span class="ponto ${f.assistindo ? 'on' : ''}"></span><h2>${h(f.nome)}</h2></div>
        <p class="fraco">${f.ocupada ? EM_USO : h(descricaoFonte(f))}</p>
        <div class="linha">${f.ocupada ? '' : `<button class="b p" data-ver="${h(f.id)}">Assistir</button>`}<button class="b" data-nome="${h(f.id)}">Renomear</button>${f.ocupada ? '' : `<button class="b" data-qual="${h(f.id)}">Qualidade</button>`}${j.grupos ? `<button class="b" data-grupo="${h(f.id)}">Grupo</button>` : ''}<button class="b" data-tirar="${h(f.id)}" title="Tirar da lista deste aparelho">Tirar</button></div>
      </div>`;
      // 2.0.65: em grupos, na ordem deles; no fim, as que não estão em nenhum
      const grupos = (j.grupos || []).map((g) => ({ ...g, fontes: naLista.filter((f) => f.grupo === g.id) })).filter((g) => g.fontes.length);
      const soltas = naLista.filter((f) => !grupos.some((g) => g.id === f.grupo));
      // 2.0.66: cada grupo num painel, com uma das cores da marca (rosa, âmbar, ciano, na ordem da tela)
      const quantas = (n) => `<span class="fraco">${n} ${n === 1 ? 'transmissão' : 'transmissões'}</span>`;
      const CORES = ['#f43f5e', '#f59e0b', '#22d3ee'];
      const secoes = grupos.map((g, i) => `<section class="grupoAr" style="--cor:${CORES[i % 3]};--cor2:${CORES[(i + 1) % 3]}"><div class="tituloGrupo"><div><h3>${h(g.nome)}</h3>${quantas(g.fontes.length)}</div><button class="b" data-editargrupo="${h(g.id)}" aria-label="Editar o grupo ${h(g.nome)}">Editar</button></div>${g.fontes.map(cartao).join('')}</section>`).join('')
        + (grupos.length && soltas.length ? `<section class="grupoAr solto"><div class="tituloGrupo"><div><h3>Sem grupo</h3>${quantas(soltas.length)}</div></div>${soltas.map(cartao).join('')}</section>` : soltas.map(cartao).join(''));
      el.innerHTML = `<div class="fontesAr">${secoes || `<div class="vazio" style="padding:30px 20px"><p>Nada na sua lista ainda.</p><p class="fraco">Toque em Adicionar para escolher entre as placas ligadas no servidor, câmeras de outros aplicativos e câmeras de rede.</p></div>`}
        <button class="b${naLista.length ? '' : ' p'}" data-adicionar>＋ Adicionar placa ou câmera${fora.length ? ` <span class="fraco">(${fora.length})</span>` : ''}</button>
        ${j.grupos && naLista.length > 1 ? '<button class="b" data-novogrupo>Novo grupo…</button>' : ''}
        <p class="fraco" style="text-align:center;font-size:13px">A lista é só deste aparelho. Os nomes, os grupos e a qualidade valem para todos os seus aparelhos.</p></div>`;
      el.querySelectorAll('[data-tirar]').forEach((b) => b.onclick = () => { guardarEscolhidas(escolhidas().filter((x) => x !== b.dataset.tirar)); ultimaLista = ''; desenharNoAr(el, true); });
    }
    const reler = () => { ultimaLista = ''; desenharNoAr(el, true); };
    el.querySelectorAll('[data-grupo]').forEach((b) => b.onclick = () => escolherGrupoAr(NA.fontes.find((f) => f.id === b.dataset.grupo), reler));
    el.querySelectorAll('[data-editargrupo]').forEach((b) => b.onclick = () => grupoAr(NA.grupos.find((g) => g.id === b.dataset.editargrupo), [], reler));
    const ng = $('[data-novogrupo]', el);
    if (ng) ng.onclick = () => grupoAr(null, [], reler);
    const ad = $('[data-adicionar]', el);
    if (ad) ad.onclick = () => adicionarAr(el);
    const achar = (id) => NA.fontes.find((f) => f.id === id);
    el.querySelectorAll('[data-ver]').forEach((b) => b.onclick = () => abrirNoAr(achar(b.dataset.ver)));
    el.querySelectorAll('[data-nome]').forEach((b) => b.onclick = () => renomearAr(achar(b.dataset.nome), () => desenharNoAr(el, true)));
    el.querySelectorAll('[data-qual]').forEach((b) => b.onclick = () => qualidadeAr(achar(b.dataset.qual), () => desenharNoAr(el, true)));
    agendar(el);
  }
  function agendar(el) {
    clearTimeout(timerLista);
    timerLista = setTimeout(() => { if (sub === 'ar' && !V && document.body.contains(el)) desenharNoAr(el, true); }, 5000);
  }

  function renomearAr(f, depois) {
    if (!f) return;
    renomear(f.nomeOriginal, f.nome, 'O nome vale para todos os seus aparelhos.', async (nome) => {
      try { await api('/api/aovivo/' + f.id, 'PATCH', { nome }); ultimaLista = ''; depois?.(); }
      catch (e) { aviso(e.message); }
    }, f.origem === 'Câmera de rede' ? '' : f.origem);
  }

  // ---------- grupos (2.0.65): guardados no servidor, iguais em todos os aparelhos ----------
  function escolherGrupoAr(f, depois) {
    if (!f) return;
    const op = (id, nome) => `<button class="chip ${(f.grupo || '') === id ? 'on' : ''}" data-g="${h(id)}">${h(nome)}</button>`;
    janela(`<h2>Grupo · ${h(f.nome)}</h2><div>${op('', 'Sem grupo')}${NA.grupos.map((g) => op(g.id, g.nome)).join('')}</div>
      <div class="acoes"><button class="b" data-fechar>Cancelar</button><button class="b" data-novo>Novo grupo…</button></div>`, (cx, fecharJ) => {
      cx.querySelector('[data-fechar]').onclick = fecharJ;
      cx.querySelector('[data-novo]').onclick = () => { fecharJ(); grupoAr(null, [f.id], depois); };
      cx.querySelectorAll('[data-g]').forEach((b) => b.onclick = async () => {
        try { await api('/api/aovivo/' + f.id, 'PATCH', { grupo: b.dataset.g }); fecharJ(); depois(); } catch (e) { aviso(e.message); }
      });
    });
  }

  // criar (g = null) ou editar um grupo: nome, transmissões, posição
  function grupoAr(g, marcadas, depois) {
    const minhas = escolhidas(), fontes = NA.fontes.filter((f) => minhas.includes(f.id));
    const on = new Set(g ? fontes.filter((f) => f.grupo === g.id).map((f) => f.id) : marcadas);
    const visiveis = NA.grupos.filter((x) => fontes.some((f) => f.grupo === x.id));
    const ordem = visiveis.map((x) => x.id), onde = g ? ordem.indexOf(g.id) : -1;
    const nomeDe = (id) => NA.grupos.find((x) => x.id === id)?.nome;
    janela(`<h2>${g ? 'Editar grupo' : 'Novo grupo'}</h2>
      <label class="campo"><span>Nome</span><input id="grupoNome" maxlength="40" value="${h(g?.nome || '')}" placeholder="Casa"></label>
      <div class="campo"><span>Transmissões</span><div>${fontes.map((f) => `<button class="chip ${on.has(f.id) ? 'on' : ''}" aria-pressed="${on.has(f.id)}" data-f="${h(f.id)}">${h(f.nome)}${f.grupo && f.grupo !== g?.id && nomeDe(f.grupo) ? ` <span class="fraco">(${h(nomeDe(f.grupo))})</span>` : ''}</button>`).join('')}</div></div>
      ${g && ordem.length > 1 ? `<div class="campo"><span>Posição na tela</span><div><button class="b" data-mover="-1" ${onde === 0 ? 'disabled' : ''}>Subir</button> <button class="b" data-mover="1" ${onde === ordem.length - 1 ? 'disabled' : ''}>Descer</button></div></div>` : ''}
      <div class="acoes">${g ? '<button class="b" data-desfazer>Desfazer grupo</button>' : ''}<button class="b" data-fechar>Cancelar</button><button class="b p" data-ok>Salvar</button></div>`, (cx, fecharJ) => {
      const inp = cx.querySelector('#grupoNome'), rota = '/api/aovivo/grupos' + (g ? '/' + g.id : '');
      const fazer = async (metodo, b) => { try { await api(rota, metodo, b); fecharJ(); depois(); } catch (e) { aviso(e.message); } };
      if (!g) inp.focus();
      cx.querySelector('[data-fechar]').onclick = fecharJ;
      cx.querySelectorAll('[data-f]').forEach((b) => b.onclick = () => {
        const id = b.dataset.f;
        if (!on.delete(id)) on.add(id);
        b.classList.toggle('on', on.has(id)); b.setAttribute('aria-pressed', on.has(id));
      });
      cx.querySelectorAll('[data-mover]').forEach((b) => b.onclick = () => {
        // troca com o grupo vizinho desta tela; os que não aparecem aqui ficam onde estão
        const todos = NA.grupos.map((x) => x.id), a = todos.indexOf(g.id), v = todos.indexOf(ordem[onde + Number(b.dataset.mover)]);
        [todos[a], todos[v]] = [todos[v], todos[a]];
        fazer('PATCH', { ordem: todos });
      });
      const des = cx.querySelector('[data-desfazer]');
      if (des) des.onclick = () => fazer('DELETE');
      const salvarG = () => {
        if (!inp.value.trim()) return inp.focus();
        if (!on.size && !g) return aviso('Escolha pelo menos uma transmissão para o grupo');
        fazer(g ? 'PATCH' : 'POST', { nome: inp.value, por: [...on], tirar: fontes.filter((f) => !on.has(f.id)).map((f) => f.id) });
      };
      cx.querySelector('[data-ok]').onclick = salvarG;
      inp.onkeydown = (e) => { if (e.key === 'Enter') salvarG(); };
    });
  }

  function qualidadeAr(f, depois) {
    if (!f) return;
    const aj = { ...f.ajustes };
    const quadros = [30, ...(f.maxF >= 50 ? [60] : [])];
    const montar = (cx) => {
      cx.querySelector('#qualAr').innerHTML = (NA.qualidades || []).map((q) => `<button class="chip ${q.id === aj.qualidade ? 'on' : ''}" data-q="${q.id}">${f.origem && q.id === 'maxima' ? 'Original (sem perda)' : h(q.nome)}</button>`).join('');
      cx.querySelector('#fpsAr').innerHTML = quadros.map((n) => `<button class="chip ${n === aj.fps ? 'on' : ''}" data-f="${n}">${n}</button>`).join('');
      cx.querySelector('#somAr').innerHTML = f.temSom ? [true, false].map((v) => `<button class="chip ${v === aj.som ? 'on' : ''}" data-s="${v}">${v ? 'Ligado' : 'Desligado'}</button>`).join('') : '<span class="fraco">Esta placa não tem som.</span>';
      cx.querySelectorAll('[data-q]').forEach((b) => b.onclick = () => { aj.qualidade = b.dataset.q; montar(cx); });
      cx.querySelectorAll('[data-f]').forEach((b) => b.onclick = () => { aj.fps = Number(b.dataset.f); montar(cx); });
      cx.querySelectorAll('[data-s]').forEach((b) => b.onclick = () => { aj.som = b.dataset.s === 'true'; montar(cx); });
    };
    janela(`<h2>Qualidade · ${h(f.nome)}</h2>
      <div class="campo"><span>Imagem</span><div id="qualAr"></div></div>
      <div class="campo"><span>Quadros por segundo</span><div id="fpsAr"></div></div>
      <div class="campo"><span>Som</span><div id="somAr"></div></div>
      <p class="fraco" style="font-size:13px">Vale para todos os seus aparelhos. Quem estiver assistindo reconecta sozinho. Longe de casa (internet do celular), a Leve ou a Média travam menos.</p>
      <div class="acoes"><button class="b" data-fechar>Cancelar</button><button class="b p" data-ok>Salvar</button></div>`, (cx, fecharJ) => {
      montar(cx);
      cx.querySelector('[data-fechar]').onclick = fecharJ;
      cx.querySelector('[data-ok]').onclick = async () => {
        fecharJ();
        try { const r = await api('/api/aovivo/' + f.id, 'PATCH', aj); Object.assign(f, r); ultimaLista = ''; depois?.(r); }
        catch (e) { aviso(e.message); }
      };
    });
  }

  function abrirNoAr(f) {
    if (!f) return;
    fechar();
    if (typeof pararPlayer === 'function') pararPlayer();
    const el = document.createElement('div');
    el.id = 'player';
    el.innerHTML = `<video playsinline autoplay></video>
      <div class="barraTopo">
        <button class="icone" id="voltarAo" aria-label="Voltar">${Icones.svg('voltar')}</button>
        <div class="t"><span id="nomeAr">${h(f.nome)}</span> <span class="fraco" id="modoAtual">· No Ar</span></div>
        <button class="pilula" id="ctlAo" title="Controle remoto do aparelho ligado nesta placa">${Icones.pilula('controle', 'Controle')}</button>
        <button class="pilula" id="somAo">${Icones.pilula('som', 'Som')}</button>
        <button class="pilula" id="qualAo">${Icones.pilula('ajustes', 'Qualidade')}</button>
        <button class="pilula" id="miniAo" title="Miniatura: a imagem continua numa janelinha enquanto você usa o app ou outros apps">${Icones.pilula('miniatura', 'Miniatura')}</button>
        <button class="pilula" id="telaAo">${Icones.pilula('telaCheia', 'Tela cheia')}</button>
      </div>
      <div class="estado" id="estado">Conectando ao servidor…</div>`;
    document.body.appendChild(el);
    const video = $('video', el);
    // toca logo, ainda no toque do botão: assim o iPhone/iPad deixa sair o som quando a imagem chegar
    video.play().catch(() => {});
    V = { el, video, cfg: { id: f.id, nome: f.nome }, stream: null, mudo: !!salvo('mudoAr', false), corte: null, fonte: f }; // 2.0.31: sem recorte das faixas (a imagem nunca muda de zoom sozinha)
    video.muted = V.mudo;
    V.mini = miniatura(el, video);
    const est = (m) => { let e = $('#estado', el); if (!m) { e?.remove(); return; } if (!e) { e = document.createElement('div'); e.className = 'estado'; e.id = 'estado'; el.appendChild(e); } e.textContent = m; };
    const botaoSom = () => { const b = $('#somAo', el); b.hidden = !(f.temSom && f.ajustes.som); Icones.rotular(b, V.mudo ? 'semSom' : 'som', V.mudo ? 'Sem som' : 'Som'); };
    const modo = () => { const w = video.videoWidth, hh = video.videoHeight; $('#modoAtual', el).textContent = w ? `· No Ar · ${w}×${hh}${f.modo ? ' · ' + Math.round(f.modo.fps) + ' fps' : ''}` : '· No Ar'; };
    botaoSom();
    video.addEventListener('resize', modo);
    V.conexao = NoAr.conectar(video, f.id, {
      aoEstado: est,
      aoTocar: modo,
      // o sistema não deixou tocar com som sem um toque: toca mudo e pede um toque
      aoBloqueio: () => { video.muted = true; video.play().catch(() => {}); if (!V.mudo) est('Toque na tela para ouvir'); const t = () => { video.muted = V.mudo; est(null); el.removeEventListener('pointerdown', t); }; el.addEventListener('pointerdown', t); },
      aoSair: () => { fechar(); telaEntrada(); },
    });
    $('#voltarAo', el).onclick = () => { if (V?.mini?.voltar()) desenhar(); else { fechar(); desenhar(); } };
    $('#telaAo', el).onclick = () => document.fullscreenElement ? document.exitFullscreen() : (el.requestFullscreen?.() || video.webkitEnterFullscreen?.());
    $('#somAo', el).onclick = () => { V.mudo = !V.mudo; video.muted = V.mudo; salvar('mudoAr', V.mudo); botaoSom(); };
    $('#qualAo', el).onclick = () => qualidadeAr(f, (r) => { Object.assign(f, r); botaoSom(); V?.conexao?.religar(); });
    // controle remoto: a imagem já vem sem reserva no navegador (atraso baixo); rapido() vale para quem adapta
    const controle = () => Controle.abrir(el, { placa: f.id, nomeFonte: f.nome, aoMudar: (on) => { $('#ctlAo', el)?.classList.toggle('on', on); V?.conexao?.rapido?.(on); V?.corte?.ajustar(); } });
    Controle.atalhos(f.id, f.id, el); // teclado do computador/iPad vai para a TV (botão Ativado), mesmo com o painel fechado
    V.botoes = BotoesTela.ligar(el, video, { barra: true, ignorar: (t) => !!t.closest('.barraTopo, .controle, .estado, .ctlMenu') }); // botões sobre a imagem
    $('#ctlAo', el).onclick = controle;
    if (pref.get('aovivo.controleAberto', false)) controle(); // estava aberto da última vez
    video.ondblclick = () => $('#telaAo', el).click();
    V.botoes.mostrar(); // barra de cima e botões na tela aparecem e somem juntos (2.0.15)
  }

  // ---------- tela ao vivo (Na Mão) ----------
  const restricoesVideo = (id, m) => ({
    deviceId: { exact: id },
    ...(m ? { width: { exact: m.w }, height: { exact: m.h }, frameRate: { ideal: m.fps } } : { width: { ideal: 1920 }, height: { ideal: 1080 }, frameRate: { ideal: 60 } }),
  });
  const restricoesAudio = (id) => id && id !== 'nenhum'
    ? { deviceId: { exact: id }, echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: { ideal: 2 }, sampleRate: { ideal: 48000 }, latency: { ideal: 0 } }
    : false;

  async function abrir(cfg) {
    fechar();
    if (typeof pararPlayer === 'function') pararPlayer();
    const el = document.createElement('div');
    el.id = 'player';
    el.innerHTML = `<video playsinline autoplay></video>
      <div class="barraTopo">
        <button class="icone" id="voltarAo" aria-label="Voltar">${Icones.svg('voltar')}</button>
        <div class="t">${h(cfg.nome)} <span class="fraco" id="modoAtual"></span></div>
        <button class="pilula" id="ctlAo" title="Controle remoto do aparelho ligado nesta placa">${Icones.pilula('controle', 'Controle')}</button>
        <button class="pilula" id="somAo">${Icones.pilula('som', 'Som')}</button>
        <button class="pilula" id="resAo">${Icones.pilula('ajustes', 'Resolução')}</button>
        <button class="pilula" id="miniAo" title="Miniatura: a imagem continua numa janelinha enquanto você usa o app ou outros apps">${Icones.pilula('miniatura', 'Miniatura')}</button>
        <button class="pilula" id="telaAo">${Icones.pilula('telaCheia', 'Tela cheia')}</button>
      </div>
      <div class="estado" id="estado">Abrindo a placa de captura…</div>`;
    document.body.appendChild(el);
    const video = $('video', el);
    V = { el, video, cfg, stream: null, mudo: false, corte: null };
    V.mini = miniatura(el, video);
    $('#voltarAo', el).onclick = () => { if (V?.mini?.voltar()) desenhar(); else { fechar(); desenhar(); } };
    $('#telaAo', el).onclick = () => document.fullscreenElement ? document.exitFullscreen() : (el.requestFullscreen?.() || video.webkitEnterFullscreen?.()); // iPhone: player do iOS (vai para a miniatura ao sair do app)
    $('#somAo', el).onclick = () => { V.mudo = !V.mudo; video.muted = V.mudo; atualizarBotoes(); };
    $('#resAo', el).onclick = menuResolucao;
    // controle remoto (2.0.10): a placa deste aparelho também tem o controle padrão dela ("local:<nome>")
    const controle = () => Controle.abrir(el, { fonte: 'local:' + cfg.nome, nomeFonte: cfg.nome, aoMudar: (on) => { $('#ctlAo', el)?.classList.toggle('on', on); V?.corte?.ajustar(); } });
    $('#ctlAo', el).onclick = controle;
    Controle.atalhos(null, 'local:' + cfg.nome, el); // teclado físico vai para o aparelho desta placa
    V.botoes = BotoesTela.ligar(el, video, { barra: true, ignorar: (t) => !!t.closest('.barraTopo, .controle, .estado, .ctlMenu') });
    if (pref.get('aovivo.controleAberto', false)) controle();
    video.ondblclick = () => $('#telaAo', el).click();
    V.botoes.mostrar(); // barra de cima e botões na tela aparecem e somem juntos (2.0.15)
    await ligar();
  }

  async function ligar() {
    if (!V) return;
    const { cfg, video } = V;
    parar(V.stream); V.stream = null;
    const est = (m) => { let e = $('#estado', V.el); if (!e) { e = document.createElement('div'); e.className = 'estado'; e.id = 'estado'; V.el.appendChild(e); } e.textContent = m; };
    try {
      let s;
      try { s = await navigator.mediaDevices.getUserMedia({ video: restricoesVideo(cfg.id, cfg.modo), audio: restricoesAudio(cfg.audio) }); }
      catch (e) {
        if (e?.name !== 'OverconstrainedError' || !cfg.modo) throw e;
        cfg.modo = null; // o modo guardado não existe mais nesta placa: abre no automático
        s = await navigator.mediaDevices.getUserMedia({ video: restricoesVideo(cfg.id, null), audio: restricoesAudio(cfg.audio) });
      }
      if (!V) return parar(s);
      V.stream = s;
      video.srcObject = s;
      video.muted = V.mudo;
      await video.play().catch(() => {});
      $('#estado', V.el)?.remove();
      const t = s.getVideoTracks()[0];
      t.addEventListener('ended', () => est('A placa de captura foi desconectada. Ligue-a de novo e toque em Voltar.'));
      const st = t.getSettings();
      $('#modoAtual', V.el).textContent = `· ${st.width}×${st.height}${st.frameRate ? ' · ' + Math.round(st.frameRate) + ' fps' : ''}`;
      // sem sinal na entrada HDMI: muitas placas mandam tela preta ou azul; nada a fazer aqui
      atualizarBotoes();
    } catch (e) {
      est(e?.name === 'NotReadableError' ? 'A placa está sendo usada por outro programa (OBS, Zoom…). Feche-o e volte aqui.'
        : e?.name === 'NotFoundError' || e?.name === 'OverconstrainedError' ? 'A placa de captura não foi encontrada. Confira o cabo USB.'
        : e?.name === 'NotAllowedError' ? 'Sem permissão para usar a placa de captura.' : 'Não deu para abrir a placa: ' + (e?.message || e));
    }
  }



  function atualizarBotoes() {
    if (!V || !V.stream) return;
    const temSom = !!V.stream?.getAudioTracks().length;
    const b = $('#somAo', V.el);
    b.hidden = !temSom;
    Icones.rotular(b, V.mudo ? 'semSom' : 'som', V.mudo ? 'Sem som' : 'Som');
  }

  function menuResolucao() {
    if (!V) return;
    const modos = V.cfg.modos || [];
    const atual = V.cfg.modo;
    janela(`<h2>Resolução</h2>
      ${modos.map((m, i) => `<button class="opcao" data-i="${i}">${atual && atual.w === m.w && atual.h === m.h && Math.abs(atual.fps - m.fps) < 0.5 ? '✓ ' : ''}${nomeModo(m)}</button>`).join('') || '<p class="fraco">Esta placa não informou as resoluções: usando a automática.</p>'}
      <div class="acoes"><button class="b" data-fechar>Fechar</button></div>`, (cx, fecharJ) => {
      cx.querySelector('[data-fechar]').onclick = fecharJ;
      cx.querySelectorAll('[data-i]').forEach((b) => b.onclick = async () => {
        const m = modos[+b.dataset.i];
        fecharJ();
        V.cfg.modo = m; salvar('modo:' + V.cfg.id, m);
        // troca rápida na mesma conexão; se a placa não aceitar, reabre
        const t = V.stream?.getVideoTracks()[0];
        try {
          await t.applyConstraints({ width: { exact: m.w }, height: { exact: m.h }, frameRate: { ideal: m.fps } });
          const st = t.getSettings();
          $('#modoAtual', V.el).textContent = `· ${st.width}×${st.height}${st.frameRate ? ' · ' + Math.round(st.frameRate) + ' fps' : ''}`;
        } catch { await ligar(); }
      });
    });
  }

  // miniatura (picture-in-picture); fechada no X com o player escondido, fecha o Ao vivo de vez
  function miniatura(el, video) {
    return Miniatura.preparar(el, video, $('#miniAo', el), { fechar: () => { if (V?.el === el) fechar(); }, aviso });
  }

  function fechar() {
    if (!V) return;
    Controle.atalhos(null);
    if (V.el.querySelector('.controle')) { pref.set('aovivo.controleAberto', true); Controle.fechar(); }
    else if (V.el.querySelector('#ctlAo')) pref.set('aovivo.controleAberto', false);
    Miniatura.sair(V.video);
    V.corte?.parar();
    V.conexao?.fechar();
    parar(V.stream);
    V.video.srcObject = null;
    V.el.remove();
    V = null;
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  }

  // placa ligada ou desligada com a aba aberta: atualiza a lista
  if (navigator.mediaDevices?.addEventListener) navigator.mediaDevices.addEventListener('devicechange', () => {
    if (typeof aba !== 'undefined' && aba === 'aovivo' && sub === 'mao' && !V && !detectando) { const el = $('#subAo'); if (el) desenharNaMao(el); }
  });
  document.addEventListener('keydown', (e) => {
    if (!V || V.el.classList.contains('escondido') || /INPUT|SELECT|TEXTAREA/.test(document.activeElement?.tagName)) return;
    if (e.key === 'Escape' && !document.fullscreenElement && !$('.modal')) { fechar(); desenhar(); }
    else if (e.key === 'f') $('#telaAo', V.el)?.click();
    else if (e.key === 'm') $('#somAo', V.el)?.click();
  });

  return { disponivel, desenharAba, fechar, aberto: () => !!V };
})();
