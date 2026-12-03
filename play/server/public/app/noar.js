// Calivix Play — "No Ar": a imagem e o som de uma placa de captura ligada no Umbrel, por WebRTC (o go2rtc do
// servidor transmite; o atraso fica em poucos décimos de segundo). Também tem o recorte das faixas pretas,
// usado pelos dois players do Ao vivo (Na Mão e No Ar).
// Usado pelo app (aovivo.js) e pela página noar.html (a box abre essa página dentro do app dela).
'use strict';

const NoAr = (() => {
  // espera os endereços deste aparelho (sem "trickle"): no máximo 1,5 s
  function esperarIce(pc, ms = 1500) {
    return new Promise((ok) => {
      if (pc.iceGatheringState === 'complete') return ok();
      const t = setTimeout(ok, ms);
      pc.addEventListener('icegatheringstatechange', () => { if (pc.iceGatheringState === 'complete') { clearTimeout(t); ok(); } });
    });
  }

  /**
   * Liga o <video> à placa `id` do Umbrel e reconecta sozinho se a conexão cair ou a imagem parar.
   * op: { token, aoEstado(texto|null), aoTocar(), aoBloqueio(), aoSair() }
   */
  function conectar(video, id, op = {}) {
    let pc = null, fechado = false, tentativas = 0, timerRe = null, vigia = null;
    const estado = (m) => op.aoEstado?.(m);

    function limpar() {
      clearTimeout(timerRe); clearInterval(vigia); vigia = null;
      if (pc) { const p = pc; pc = null; try { p.close(); } catch {} }
    }
    function reconectar(motivo) {
      if (fechado) return;
      limpar();
      tentativas++;
      const espera = Math.min(8000, 600 * tentativas);
      estado(motivo ? `${motivo}\nTentando de novo…` : 'Reconectando…');
      timerRe = setTimeout(ligar, espera);
    }

    async function ligar() {
      if (fechado) return;
      limpar();
      if (!tentativas) estado('Conectando ao Umbrel…');
      const p = pc = new RTCPeerConnection({ bundlePolicy: 'max-bundle' });
      p.addTransceiver('video', { direction: 'recvonly' });
      p.addTransceiver('audio', { direction: 'recvonly' });
      const fluxo = new MediaStream();
      p.ontrack = (e) => {
        fluxo.addTrack(e.track);
        if (video.srcObject !== fluxo) video.srcObject = fluxo;
        video.play().catch(() => op.aoBloqueio?.());
      };
      p.onconnectionstatechange = () => {
        if (p !== pc) return;
        const s = p.connectionState;
        if (s === 'failed') reconectar('A conexão com o Umbrel caiu.');
        else if (s === 'disconnected') { clearTimeout(timerRe); timerRe = setTimeout(() => { if (p === pc && p.connectionState !== 'connected') reconectar('A conexão com o Umbrel caiu.'); }, 4000); }
      };
      try {
        await p.setLocalDescription(await p.createOffer());
        await esperarIce(p);
        if (p !== pc) return;
        const r = await fetch(`/api/aovivo/${encodeURIComponent(id)}/webrtc`, {
          method: 'POST', credentials: 'same-origin',
          headers: { 'content-type': 'application/sdp', ...(op.token ? { authorization: 'Bearer ' + op.token } : {}) },
          body: p.localDescription.sdp,
        });
        if (!r.ok) {
          const j = await r.json().catch(() => ({}));
          throw Object.assign(new Error(j.erro || `O Umbrel respondeu ${r.status}`), { status: r.status });
        }
        const sdp = await r.text();
        if (p !== pc) return;
        await p.setRemoteDescription({ type: 'answer', sdp });
      } catch (e) {
        if (p !== pc) return;
        if (e.status === 401) { fechado = true; limpar(); estado('Entre de novo no Calivix Play.'); op.aoSair?.(); return; }
        return reconectar(e.status === 404 ? 'Essa placa não está ligada no Umbrel agora.' : (e.status ? e.message : 'Sem conexão com o Umbrel.'));
      }
      // vigia: a imagem tem que andar (o ffmpeg do servidor pode ter parado, ou a placa ficou ocupada)
      let ultimo = -1, parado = 0, nunca = 0;
      vigia = setInterval(async () => {
        if (p !== pc) return;
        let quadros = 0;
        try { (await p.getStats()).forEach((s) => { if (s.type === 'inbound-rtp' && s.kind === 'video') quadros = s.framesDecoded || 0; }); } catch { return; }
        if (quadros > 0 && quadros !== ultimo) {
          if (ultimo <= 0) { tentativas = 0; estado(null); op.aoTocar?.(); }
          ultimo = quadros; parado = 0; return;
        }
        if (ultimo > 0) { if (++parado >= 2) reconectar('A imagem parou.'); }
        else if (++nunca >= 8) reconectar('A placa não está mandando imagem (está sendo usada por outro app?).');
      }, 1500);
    }

    ligar();
    return {
      fechar() { fechado = true; limpar(); video.srcObject = null; },
      religar() { tentativas = 0; ligar(); },
    };
  }

  /**
   * Recorte das faixas pretas que a fonte manda (vídeo do YouTube num iPad etc.): mede alguns quadros por
   * segundo e mostra só a imagem de verdade, do maior tamanho que couber, sem distorcer. Mesmas regras da box:
   * faixas simétricas, proporção comum, quadros escuros não contam, o corte cresce devagar e diminui na hora.
   */
  const PROPORCOES = [16 / 9, 4 / 3, 21 / 9, 2.39, 1.85, 3 / 2, 16 / 10, 1, 9 / 16, 3 / 4];
  const comum = (w, h) => w > 0 && h > 0 && PROPORCOES.some((p) => Math.abs(w / h / p - 1) < 0.035);

  // op.aoCorte(fx, fy): em vez de recortar a imagem na página, só avisa a fração das faixas de cada lado
  // (a box recorta no OpenGL ao desenhar nas telas dela)
  function recorte(video, caixa, op = {}) {
    const cv = document.createElement('canvas');
    const cx2 = cv.getContext('2d', { willReadFrequently: true });
    let ligado = true, mx = 0, my = 0, medidas = [], timer = null, vw = 0, vh = 0;

    function medir() {
      const w0 = video.videoWidth, h0 = video.videoHeight;
      if (!w0 || !h0 || video.readyState < 2) return;
      if (w0 !== vw || h0 !== vh) { vw = w0; vh = h0; mx = my = 0; medidas = []; }
      const W = 160, H = Math.max(2, Math.round(160 * h0 / w0));
      cv.width = W; cv.height = H;
      try { cx2.drawImage(video, 0, 0, W, H); } catch { return; }
      let px;
      try { px = cx2.getImageData(0, 0, W, H).data; } catch { return; }
      const col = new Int32Array(W), lin = new Int32Array(H);
      let claros = 0;
      for (let y = 0; y < H; y++) for (let x = 0; x < W; x++) {
        const i = (y * W + x) * 4;
        if ((px[i] * 77 + px[i + 1] * 150 + px[i + 2] * 29) >> 8 > 36) { col[x]++; lin[y]++; claros++; }
      }
      if (claros < W * H / 50) return; // quase tudo escuro: não diz nada sobre as faixas
      const minL = Math.max(1, W / 100), minC = Math.max(1, H / 100);
      let topo = 0, base = H - 1, esq = 0, dir = W - 1;
      while (topo < H && lin[topo] < minL) topo++;
      while (base > topo && lin[base] < minL) base--;
      while (esq < W && col[esq] < minC) esq++;
      while (dir > esq && col[dir] < minC) dir--;
      let fx = Math.min(esq, W - 1 - dir) / W, fy = Math.min(topo, H - 1 - base) / H;
      if (fx < 1 / 60) fx = 0;
      if (fy < 1 / 60) fy = 0;
      fx = Math.min(fx, 1 / 3); fy = Math.min(fy, 1 / 3);
      if ((fx || fy) && !comum(w0 * (1 - 2 * fx), h0 * (1 - 2 * fy))) {
        if (fx && comum(w0 * (1 - 2 * fx), h0)) fy = 0;
        else if (fy && comum(w0, h0 * (1 - 2 * fy))) fx = 0;
        else return;
      }
      const agora = Date.now();
      medidas.push([agora, fx, fy]);
      medidas = medidas.filter((m) => agora - m[0] <= 4000);
      let mudou = false;
      if (fx < mx) { mx = fx; mudou = true; }
      if (fy < my) { my = fy; mudou = true; }
      if (agora - medidas[0][0] >= 3000) {
        const nx = Math.min(...medidas.map((m) => m[1])), ny = Math.min(...medidas.map((m) => m[2]));
        if (nx > mx + 0.002) { mx = nx; mudou = true; }
        if (ny > my + 0.002) { my = ny; mudou = true; }
      }
      if (mudou) aplicar();
    }

    let avisado = '';
    function aplicar() {
      if (op.aoCorte) {
        const fx = ligado ? mx : 0, fy = ligado ? my : 0, k = fx.toFixed(4) + ',' + fy.toFixed(4);
        if (k !== avisado) { avisado = k; op.aoCorte(fx, fy); }
        return;
      }
      const W = caixa.clientWidth, H = caixa.clientHeight, w0 = video.videoWidth, h0 = video.videoHeight;
      if (!W || !H || !w0 || !h0) { video.removeAttribute('style'); return; }
      const fx = ligado ? mx : 0, fy = ligado ? my : 0;
      const s = Math.min(W / (w0 * (1 - 2 * fx)), H / (h0 * (1 - 2 * fy)));
      Object.assign(video.style, { position: 'absolute', left: '50%', top: '50%', width: w0 * s + 'px', height: h0 * s + 'px', maxWidth: 'none', maxHeight: 'none', transform: 'translate(-50%,-50%)', objectFit: 'fill' });
    }

    const aoMudar = () => aplicar();
    window.addEventListener('resize', aoMudar);
    video.addEventListener('resize', aoMudar);
    video.addEventListener('loadedmetadata', aoMudar);
    timer = setInterval(() => { if (ligado) medir(); }, 250);
    return {
      ligar(v) { ligado = v; if (!v) { mx = my = 0; medidas = []; } aplicar(); },
      get ligado() { return ligado; },
      parar() { clearInterval(timer); window.removeEventListener('resize', aoMudar); video.removeEventListener('resize', aoMudar); video.removeAttribute('style'); },
    };
  }

  return { conectar, recorte };
})();
