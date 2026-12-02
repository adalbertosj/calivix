// Calivix Play — aba "Ao vivo": imagem e som de uma placa de captura USB ligada a este aparelho.
// A placa aparece para o sistema como uma câmera (UVC) e um microfone (UAC). Aqui ela é escolhida,
// as resoluções que ela entrega de verdade são detectadas (sem redimensionar no computador) e a
// imagem é mostrada em tela cheia, com o menor atraso possível (sem passar pelo servidor).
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

  const salvo = (k, d) => pref.get('aovivo.' + k, d);
  const salvar = (k, v) => pref.set('aovivo.' + k, v);
  const modosSalvos = (id) => { try { return JSON.parse(localStorage.getItem('play.aovivo.modos.' + id) || 'null'); } catch { return null; } };
  const salvarModos = (id, m) => { try { localStorage.setItem('play.aovivo.modos.' + id, JSON.stringify(m)); } catch {} };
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

  // ---------- aba ----------
  async function desenharAba(el) {
    if (!disponivel()) {
      el.innerHTML = `<div class="vazio"><p>A transmissão ao vivo de uma placa de captura ainda não funciona neste aparelho.</p><p class="fraco">Use o app do Calivix Play no Mac, no Windows ou no iPad com a placa ligada no USB. No navegador, a página precisa estar no endereço https da Tailnet.</p></div>`;
      return;
    }
    el.innerHTML = '<div class="vazio">Procurando placas de captura…</div>';
    try { await listar(); } catch {}
    if (!liberado) {
      el.innerHTML = `<div class="aovivo"><div class="caixaAo">
        <h2>Ao vivo</h2>
        <p>Ligue a placa de captura no USB deste ${h(SHELL?.plataforma === 'windows' ? 'computador' : 'aparelho')} para ver e ouvir a fonte ligada a ela (videogame, câmera, outro computador…).</p>
        <p class="fraco">O sistema vai pedir permissão para usar a câmera e o microfone: é assim que ele chama a placa de captura.</p>
        <button class="b p" id="liberar">Procurar placa de captura</button><p class="erro" id="erroAo"></p></div></div>`;
      $('#liberar', el).onclick = async () => {
        try { await liberar(); desenharAba(el); }
        catch (e) { $('#erroAo', el).textContent = e?.name === 'NotAllowedError' ? 'Sem permissão para usar a placa. No Mac: Ajustes do Sistema › Privacidade e Segurança › Câmera e Microfone › Calivix Play.' : (e?.name === 'NotFoundError' ? 'Nenhuma placa de captura ou câmera encontrada. Confira o cabo USB.' : String(e?.message || e)); }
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
      <h2>Ao vivo</h2>
      <label class="campo"><span>Placa de captura</span><select id="selPlaca">${dispositivos.video.map((d, i) => `<option value="${h(d.deviceId)}" ${d.deviceId === placa.deviceId ? 'selected' : ''}>${h(d.label || 'Câmera ' + (i + 1))}</option>`).join('')}</select></label>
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
          : e?.name === 'NotAllowedError' ? 'Sem permissão para usar a placa. No Mac: Ajustes do Sistema › Privacidade e Segurança › Câmera e Microfone › ligue o Calivix Play.'
          : 'Não deu para abrir a placa: ' + (e?.message || e);
      } finally { detectando = false; }
    };
    $('#selPlaca', el).onchange = () => {
      salvar('video', $('#selPlaca', el).value);
      const a = audioDa(dispositivos.video.find((d) => d.deviceId === $('#selPlaca', el).value));
      $('#selAudio', el).value = a ? a.deviceId : 'nenhum';
      preencherModos();
    };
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

  // ---------- tela ao vivo ----------
  const restricoesVideo = (id, m) => ({
    deviceId: { exact: id },
    ...(m ? { width: { exact: m.w }, height: { exact: m.h }, frameRate: { ideal: m.fps } } : { width: { ideal: 1920 }, height: { ideal: 1080 }, frameRate: { ideal: 60 } }),
  });
  const restricoesAudio = (id) => id && id !== 'nenhum'
    ? { deviceId: { exact: id }, echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: { ideal: 2 }, sampleRate: { ideal: 48000 }, latency: { ideal: 0 } }
    : false;

  async function abrir(cfg) {
    fechar();
    const el = document.createElement('div');
    el.id = 'player';
    el.innerHTML = `<video playsinline autoplay></video>
      <div class="barraTopo">
        <button class="icone" id="voltarAo" aria-label="Voltar"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 18l-6-6 6-6"/></svg></button>
        <div class="t">${h(cfg.nome)} <span class="fraco" id="modoAtual"></span></div>
        <button class="pilula" id="somAo">Som</button>
        <button class="pilula" id="resAo">Resolução</button>
        <button class="pilula" id="telaAo">Tela cheia</button>
      </div>
      <div class="estado" id="estado">Abrindo a placa de captura…</div>`;
    document.body.appendChild(el);
    const video = $('video', el);
    V = { el, video, cfg, stream: null, mudo: false };
    $('#voltarAo', el).onclick = () => { fechar(); desenhar(); };
    $('#telaAo', el).onclick = () => document.fullscreenElement ? document.exitFullscreen() : el.requestFullscreen?.();
    $('#somAo', el).onclick = () => { V.mudo = !V.mudo; video.muted = V.mudo; atualizarBotoes(); };
    $('#resAo', el).onclick = menuResolucao;
    video.ondblclick = () => $('#telaAo', el).click();
    let quieto;
    const acordar = () => { el.classList.remove('quieto'); clearTimeout(quieto); quieto = setTimeout(() => el.classList.add('quieto'), 3000); };
    el.addEventListener('mousemove', acordar); el.addEventListener('touchstart', acordar, { passive: true });
    acordar();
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
    if (!V) return;
    const temSom = !!V.stream?.getAudioTracks().length;
    const b = $('#somAo', V.el);
    b.hidden = !temSom;
    b.textContent = V.mudo ? 'Som: não' : 'Som: sim';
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

  function fechar() {
    if (!V) return;
    parar(V.stream);
    V.video.srcObject = null;
    V.el.remove();
    V = null;
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  }

  // placa ligada ou desligada com a aba aberta: atualiza a lista
  if (navigator.mediaDevices?.addEventListener) navigator.mediaDevices.addEventListener('devicechange', () => {
    if (typeof aba !== 'undefined' && aba === 'aovivo' && !V && !detectando) { const el = $('#lista'); if (el) desenharAba(el); }
  });
  document.addEventListener('keydown', (e) => {
    if (!V || /INPUT|SELECT|TEXTAREA/.test(document.activeElement?.tagName)) return;
    if (e.key === 'Escape' && !document.fullscreenElement && !$('.modal')) { fechar(); desenhar(); }
    else if (e.key === 'f') $('#telaAo', V.el)?.click();
    else if (e.key === 'm') $('#somAo', V.el)?.click();
  });

  return { disponivel, desenharAba, fechar, aberto: () => !!V };
})();
