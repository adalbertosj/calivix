// Calivix — "No Ar": a imagem e o som de uma placa de captura ligada no Umbrel, por WebRTC (o go2rtc do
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
   * op: { token, aoEstado(texto|null), aoTocar(), aoBloqueio(), aoSair(), adaptar, aoNivel(nivel) }
   * adaptar: para internet fraca (a box do carro, pela rede do celular). Mede a rede o tempo todo; se a fila
   * encher (ida e volta subindo, pacotes perdidos, imagem pulando quadros), passa para uma versão mais leve
   * da placa; com a rede folgada por um tempo, tenta voltar para a melhor. A troca é feita sem tela preta
   * (a imagem nova só entra quando já está chegando) e o último nível bom fica guardado para a próxima vez.
   */
  const RESERVA = 300, RESERVA_RAPIDO = 150, RESERVA_CASA = 200; // ms de imagem guardados no aparelho (com o controle aberto: menos)
  function conectar(video, id, op = {}) {
    let pc = null, antigo = null, fechado = false, tentativas = 0, timerRe = null, vigia = null, prox = null;
    const estado = (m) => op.aoEstado?.(m);
    const chave = 'noar.nivel3.' + id; // (2.0.10 e 2.0.21: degraus novos; todos começam de novo pelo melhor)
    let niveis = 1; // quantos níveis a placa tem (vem do servidor)
    // 2.0.24: o nível guardado só vale por 10 minutos. Antes a box guardava o degrau mais leve de vez e começava
    // toda vez em 2.200 kbps (imagem borrada) mesmo com a rede boa; agora cada sessão nova começa pela qualidade cheia.
    const nivelGuardado = () => { try { const g = JSON.parse(localStorage.getItem(chave) || 'null'); return g && Date.now() - g.em < 600000 ? Math.max(0, Number(g.nivel) || 0) : 0; } catch { return 0; } };
    let nivel = op.adaptar ? nivelGuardado() : 0;
    let rapido = false; // controle remoto aberto: reserva menor no aparelho, a imagem responde logo aos botões
    let fpsAlvo = 30; // quadros por segundo que a placa manda (vem do servidor)
    let bloqueioSubir = 0, esperaSubir = 60000; // depois de uma subida que não deu certo, espera mais para tentar de novo

    // 2.0.12: a reserva nunca é zero. Com o controle aberto o computador zerava a reserva e cada rajada de pacotes
    // virava um quadro pulado (imagem entrecortada no Mac; o iPhone ignora esse ajuste). Sem adaptar: o navegador
    // decide (null), e com o controle aberto, a reserva pequena.
    // 2.0.30: sem adaptar também guarda 200 ms. A placa entrega os quadros em rajadas (20 a 40 ms entre eles, não
    // 33); com a reserva quase zero que o navegador escolhia na rede de casa, cada quadro aparecia na hora em que
    // chegava e o movimento saía aos pequenos trancos.
    const alvoReserva = () => (rapido ? RESERVA_RAPIDO : op.adaptar ? RESERVA : RESERVA_CASA);
    function fecharPc(p) { try { p?.close(); } catch {} }
    function limpar() {
      clearTimeout(timerRe); clearInterval(vigia); vigia = null;
      if (pc) { const p = pc; pc = null; fecharPc(p); }
      if (antigo) { fecharPc(antigo); antigo = null; }
      if (prox) { prox.remove(); prox = null; }
    }
    function reconectar(motivo) {
      if (fechado) return;
      limpar();
      tentativas++;
      const espera = Math.min(8000, 600 * tentativas);
      estado(motivo ? `${motivo}\nTentando de novo…` : 'Reconectando…');
      timerRe = setTimeout(ligar, espera);
    }
    function guardar() { if (op.adaptar) try { localStorage.setItem(chave, JSON.stringify({ nivel, em: Date.now() })); } catch {} }

    async function niveisDaPlaca() {
      try {
        const j = await (await fetch('/api/aovivo', { credentials: 'same-origin', headers: op.token ? { authorization: 'Bearer ' + op.token } : {} })).json();
        const f = (j.fontes || []).find((x) => x.id === id);
        if (f?.niveis?.length) niveis = f.niveis.length;
        if (f?.modo?.fps) fpsAlvo = Number(f.modo.fps) || 30;
      } catch {}
      if (nivel >= niveis) nivel = niveis - 1;
    }

    // troca de nível com a conexão funcionando: a nova entra por baixo e só aparece quando já tem imagem
    // 2.0.21: duro = a rede está cheia ou a imagem parou. Aí a conexão antiga fecha antes de a nova abrir: as duas
    // juntas dobravam o tráfego numa rede de celular já cheia, e a nova nunca chegava (box com a imagem parada).
    function trocar(n, duro = false) {
      if (fechado || n === nivel || n < 0 || n >= niveis) return;
      if (n < nivel) { bloqueioSubir = Date.now() + 20000; } // se a subida engasgar logo, volta e espera mais
      else if (Date.now() < bloqueioSubir) { esperaSubir = Math.min(esperaSubir * 2, 240000); }
      nivel = n; guardar();
      op.aoNivel?.(nivel);
      ligar(!duro);
    }
    // medidas para o registro do servidor (dá para ver depois o que aconteceu na box)
    function enviarMedidas(m) {
      fetch(`/api/aovivo/${encodeURIComponent(id)}/medidas`, { method: 'POST', credentials: 'same-origin', headers: { 'content-type': 'application/json', ...(op.token ? { authorization: 'Bearer ' + op.token } : {}) }, body: JSON.stringify({ nivel, ...m }) }).catch(() => {});
    }

    async function ligar(semPreto = false) {
      if (fechado) return;
      if (semPreto && pc && video.srcObject) {
        clearTimeout(timerRe); clearInterval(vigia); vigia = null;
        if (antigo) fecharPc(antigo);
        antigo = pc; pc = null;
      } else limpar();
      if (!tentativas && !semPreto) estado('Conectando ao servidor…');
      const p = pc = new RTCPeerConnection({ bundlePolicy: 'max-bundle' });
      p.addTransceiver('video', { direction: 'recvonly' });
      p.addTransceiver('audio', { direction: 'recvonly' });
      const fluxo = new MediaStream();
      // com a rede do celular, um pouco mais de reserva no aparelho: os pacotes chegam em rajadas. Com o controle
      // aberto a reserva é menor, mas não zero: sem nenhuma, cada rajada vira um quadro pulado (imagem aos trancos)
      const reserva = () => { const v = alvoReserva(); if (v != null) for (const r of p.getReceivers()) try { r.jitterBufferTarget = v; } catch {} };
      p.ontrack = (e) => {
        fluxo.addTrack(e.track);
        reserva();
        if (antigo) {
          // a imagem antiga continua até a nova começar a chegar
          if (!prox) {
            prox = document.createElement('video');
            prox.muted = true; prox.playsInline = true;
            prox.style.cssText = 'position:fixed;width:2px;height:2px;opacity:0;pointer-events:none';
            document.body.appendChild(prox);
            const pronto = () => {
              if (p !== pc || !antigo) return;
              video.srcObject = fluxo;
              video.play().catch(() => op.aoBloqueio?.());
              fecharPc(antigo); antigo = null;
              prox.remove(); prox = null;
            };
            if ('requestVideoFrameCallback' in prox) prox.requestVideoFrameCallback(pronto);
            else prox.addEventListener('playing', pronto, { once: true });
          }
          prox.srcObject = fluxo;
          prox.play().catch(() => {});
          return;
        }
        if (video.srcObject !== fluxo) video.srcObject = fluxo;
        video.play().catch(() => op.aoBloqueio?.());
      };
      p.onconnectionstatechange = () => {
        if (p !== pc) return;
        const s = p.connectionState;
        if (s === 'failed') reconectar('A conexão com o servidor caiu.');
        else if (s === 'disconnected') { clearTimeout(timerRe); timerRe = setTimeout(() => { if (p === pc && p.connectionState !== 'connected') reconectar('A conexão com o servidor caiu.'); }, 4000); }
      };
      try {
        if (op.adaptar && niveis === 1) await niveisDaPlaca();
        await p.setLocalDescription(await p.createOffer());
        await esperarIce(p);
        if (p !== pc) return;
        const r = await fetch(`/api/aovivo/${encodeURIComponent(id)}/webrtc${nivel ? '?nivel=' + nivel : ''}`, {
          method: 'POST', credentials: 'same-origin',
          headers: { 'content-type': 'application/sdp', ...(op.token ? { authorization: 'Bearer ' + op.token } : {}) },
          body: p.localDescription.sdp,
        });
        if (!r.ok) {
          const j = await r.json().catch(() => ({}));
          throw Object.assign(new Error(j.erro || `O servidor respondeu ${r.status}`), { status: r.status });
        }
        const sdp = await r.text();
        if (p !== pc) return;
        await p.setRemoteDescription({ type: 'answer', sdp });
        reserva();
      } catch (e) {
        if (p !== pc) return;
        if (e.status === 401) { fechado = true; limpar(); estado('Entre de novo no Calivix.'); op.aoSair?.(); return; }
        return reconectar(e.status === 404 ? 'Essa placa não está ligada no servidor agora.' : (e.status ? e.message : 'Sem conexão com o servidor.'));
      }
      // vigia: a imagem tem que andar (o ffmpeg do servidor pode ter parado, ou a placa ficou ocupada);
      // e, com adaptar, a medida da rede
      let ultimo = -1, parado = 0, nunca = 0;
      let ant = null, ruins = 0, bons = 0, rttMin = Infinity, inicio = Date.now(), medidoEm = 0;
      vigia = setInterval(async () => {
        if (p !== pc) return;
        let quadros = 0, recebidos = 0, perdidos = 0, rtt = null, fps = 0, pulados = 0, decodif = 0, largura = 0, altura = 0, congel = 0, congelS = 0, reservaS = 0, reservaN = 0, somFalho = 0, somTotal = 0;
        try {
          const st = await p.getStats();
          let par = null;
          st.forEach((s) => {
            if (s.type === 'inbound-rtp' && s.kind === 'video') { quadros = s.framesDecoded || 0; recebidos = s.packetsReceived || 0; perdidos = s.packetsLost || 0; fps = s.framesPerSecond || 0; pulados = s.framesDropped || 0; decodif = s.totalDecodeTime || 0; largura = s.frameWidth || 0; altura = s.frameHeight || 0; congel = s.freezeCount || 0; congelS = s.totalFreezesDuration || 0; reservaS = s.jitterBufferDelay || 0; reservaN = s.jitterBufferEmittedCount || 0; }
            if (s.type === 'inbound-rtp' && s.kind === 'audio') { somFalho = s.concealedSamples || 0; somTotal = s.totalSamplesReceived || 0; }
            if (s.type === 'transport' && s.selectedCandidatePairId) par = s.selectedCandidatePairId;
          });
          // ida e volta pelo par de endereços em uso (as verificações do WebRTC passam pela mesma fila do vídeo)
          st.forEach((s) => { if (s.type === 'candidate-pair' && (par ? s.id === par : s.nominated && s.state === 'succeeded') && s.currentRoundTripTime != null) rtt = s.currentRoundTripTime; });
        } catch { return; }
        if (quadros > 0 && quadros !== ultimo) {
          if (ultimo <= 0) { tentativas = 0; estado(null); op.aoTocar?.(); op.aoNivel?.(nivel); }
          ultimo = quadros; parado = 0;
        } else if (ultimo > 0) {
          if (++parado >= 2) {
            if (op.adaptar) enviarMedidas({ rtt, motivo: 'imagem parou' });
            if (op.adaptar && nivel < niveis - 1) return trocar(nivel + 1, true);
            return reconectar('A imagem parou.');
          }
          return;
        } else {
          // 2.0.21: com adaptar, a imagem que não chega desce um nível (antes tentava de novo sempre no mesmo, pesado
          // demais para a rede do carro, e a box ficava sem imagem)
          if (op.adaptar && ++nunca >= 5 && nivel < niveis - 1) { enviarMedidas({ rtt, motivo: 'imagem não chegou' }); return trocar(nivel + 1, true); }
          if (!op.adaptar) ++nunca;
          if (nunca >= 8) reconectar('A placa não está mandando imagem (está sendo usada por outro app?).');
          return;
        }
        if (antigo) return;
        if (!op.adaptar) { // sem adaptar (computador, iPad): só manda as medidas, para dar para ver de onde vêm os trancos
          if (ant && Date.now() - medidoEm > 30000) {
            medidoEm = Date.now();
            const dr = recebidos - ant.recebidos, dp = Math.max(0, perdidos - ant.perdidos), dq = quadros - ant.quadros;
            fetch(`/api/aovivo/${encodeURIComponent(id)}/medidas`, { method: 'POST', credentials: 'same-origin', headers: { 'content-type': 'application/json', ...(op.token ? { authorization: 'Bearer ' + op.token } : {}) },
              body: JSON.stringify({ nivel, largura, altura, fps, fpsAlvo, rtt, perda: dr + dp > 0 ? dp / (dr + dp) : 0, msQuadro: dq > 0 ? ((decodif - ant.decodif) * 1000) / dq : 0, pulados: Math.max(0, pulados - ant.pulados),
                // 2.0.30: congelamentos da imagem, reserva média no aparelho e som remendado (para achar os trancos)
                congel: congel - ant.congel, congelMs: (congelS - ant.congelS) * 1000, reservaMs: reservaN > ant.reservaN ? ((reservaS - ant.reservaS) * 1000) / (reservaN - ant.reservaN) : null,
                somFalho: somTotal > ant.somTotal ? (somFalho - ant.somFalho) / (somTotal - ant.somTotal) : null, motivo: 'sem adaptar' + (rapido ? ' · controle aberto' : '') }) }).catch(() => {});
          }
          if (!ant || Date.now() - medidoEm < 2000) ant = { recebidos, perdidos, quadros, pulados, decodif, congel, congelS, reservaS, reservaN, somFalho, somTotal };
          return;
        }
        // medida da rede (a cada 1,5 s)
        if (rtt != null) rttMin = Math.min(rttMin, rtt);
        const novo = { recebidos, perdidos, quadros, pulados, decodif, em: Date.now() };
        if (ant && Date.now() - inicio > 4000) {
          const dr = novo.recebidos - ant.recebidos, dp = Math.max(0, novo.perdidos - ant.perdidos);
          const perda = dr + dp > 0 ? dp / (dr + dp) : 0;
          const filaCheia = rtt != null && rtt > Math.max(0.35, rttMin * 3 + 0.1);
          // aparelho sem fôlego para decodificar (box que decodifica o vídeo do WebRTC no processador): demora para
          // decodificar cada quadro, joga quadros fora ou mostra bem menos quadros do que a placa manda
          const dq = novo.quadros - ant.quadros, dPul = Math.max(0, novo.pulados - ant.pulados);
          const msQuadro = dq > 0 ? ((novo.decodif - ant.decodif) * 1000) / dq : 0;
          // (2.0.10: poucos quadros por segundo sozinho não conta mais: vinha da rede ou de mostrar a imagem, e
          // baixar a resolução por isso deixava a imagem pequena por 10 minutos sem ganhar quadros)
          // 2.0.17: o tempo de decodificar sozinho não conta mais. No Android (box) o decodificador de vídeo do
          // aparelho trabalha em fila, e o WebView mede a espera na fila (20 a 50 ms por quadro até em 360p), não o
          // fôlego dele: a box ia para 640×360 mostrando os 30 quadros por segundo sem jogar nenhum fora. Agora o
          // tempo alto só conta se os quadros mostrados também ficam abaixo dos que a placa manda.
          const fpsReal = dq > 0 && ant.em ? dq / ((novo.em - ant.em) / 1000) : 0;
          // 2.0.24: na box o tempo de decodificar fica sempre entre 20 e 30 ms (é a fila do decodificador), então um
          // tranco de rede de 3 s com poucos quadros já contava como "sem fôlego" e prendia a imagem leve por 10 min.
          // Agora só conta tempo bem alto (mais que 1,5 quadro) ou quadros jogados fora, e a espera é de 2 min.
          const semFolego = (dq > 0 && msQuadro > 1500 / fpsAlvo && fpsReal < fpsAlvo * 0.85) || (dq + dPul > 0 && dPul / (dq + dPul) > 0.08);
          if (semFolego) esperaSubir = Math.max(esperaSubir, 120000); // não volta logo para a imagem pesada
          const ruim = filaCheia || perda > 0.03 || semFolego;
          const folgado = (rtt == null || rtt < Math.max(0.15, rttMin * 1.6)) && perda < 0.005;
          ruins = ruim ? ruins + 1 : 0;
          // a cada 30 s (e quando piora), manda as medidas ao servidor, que as guarda no registro dele
          if (Date.now() - medidoEm > 30000 || (ruins === 1 && Date.now() - medidoEm > 5000)) {
            medidoEm = Date.now();
            fetch(`/api/aovivo/${encodeURIComponent(id)}/medidas`, { method: 'POST', credentials: 'same-origin', headers: { 'content-type': 'application/json', ...(op.token ? { authorization: 'Bearer ' + op.token } : {}) }, body: JSON.stringify({ nivel, largura, altura, fps, fpsAlvo, rtt, rttMin: Number.isFinite(rttMin) ? rttMin : null, perda, msQuadro, pulados: dPul, motivo: [filaCheia && 'fila', perda > 0.03 && 'perda', semFolego && 'decodificar'].filter(Boolean).join('+') }) }).catch(() => {});
          }
          bons = folgado ? bons + 1 : 0;
          if (ruins >= 2 && nivel < niveis - 1) { ant = null; return trocar(nivel + 1, filaCheia || perda > 0.03); }
          if (nivel > 0 && Date.now() > bloqueioSubir && bons * 1500 >= esperaSubir) { ant = null; return trocar(nivel - 1); }
        }
        ant = novo;
      }, 1500);
    }

    ligar();
    return {
      fechar() { fechado = true; limpar(); video.srcObject = null; },
      religar() { tentativas = 0; niveis = 1; esperaSubir = 60000; ligar(); },
      get nivelAtual() { return nivel; },
      /** Atraso baixo (controle remoto aberto): reserva menor no modo adaptar. */
      rapido(on) {
        rapido = !!on;
        const v = alvoReserva();
        for (const x of [pc, antigo]) if (x) for (const r of x.getReceivers()) try { r.jitterBufferTarget = v; } catch {}
      },
      /** Troca o nível na mão (diagnóstico). */
      nivel(n) { trocar(Number(n)); },
    };
  }

  /**
   * Recorte das faixas pretas que a fonte manda (vídeo do YouTube num iPad etc.): mede alguns quadros por
   * segundo e mostra só a imagem de verdade, do maior tamanho que couber, sem distorcer. Mesmas regras da box:
   * faixas simétricas, proporção comum, quadros escuros não contam, o corte cresce devagar e diminui na hora.
   */
  const PROPORCOES = [16 / 9, 4 / 3, 21 / 9, 2.39, 1.85, 3 / 2, 16 / 10, 1, 9 / 16, 3 / 4];
  const comum = (w, h) => w > 0 && h > 0 && PROPORCOES.some((p) => Math.abs(w / h / p - 1) < 0.035);
  // 2.0.22: faixa fina (menos de 6%) que deixa a imagem quase na proporção do quadro (16:10, 1.85 num quadro 16:9)
  // não é faixa: é a margem escura de um menu (a tela inicial da BTV tem 4% de cada lado e virava um zoom que ia e
  // voltava). Faixas de verdade mudam bem a proporção (4:3, 21:9) ou são grandes nos dois lados (vídeo num iPad).
  const aceita = (w0, h0, fx, fy) => {
    const w = w0 * (1 - 2 * fx), h = h0 * (1 - 2 * fy);
    if (!comum(w, h)) return false;
    return Math.max(fx, fy) >= 0.06 || Math.abs((w / h) / (w0 / h0) - 1) >= 0.12;
  };

  // op.aoCorte(fx, fy): em vez de recortar a imagem na página, só avisa a fração das faixas de cada lado
  // (a box recorta no OpenGL ao desenhar nas telas dela)
  function recorte(video, caixa, op = {}) {
    const cv = document.createElement('canvas');
    const cx2 = cv.getContext('2d', { willReadFrequently: true });
    let ligado = true, mx = 0, my = 0, medidas = [], timer = null, vw = 0, vh = 0;
    // 2.0.21: o corte crescia 3 s depois de a imagem aparecer, e uma borda fina da fonte virava um zoom espontâneo
    // logo no começo. Agora o primeiro corte é decidido em 1 s, com a imagem ainda escondida, e depois só faixas
    // de verdade (de mais de 3% de cada lado, como as de um filme) mudam o corte.
    let decidido = false, visto = false, primeiraEm = 0; // visto: a imagem já apareceu uma vez
    let provisorio = false; // 2.0.31: decidido só com quadros escuros: a primeira medida boa ainda decide

    function medir() {
      const w0 = video.videoWidth, h0 = video.videoHeight;
      if (!w0 || !h0 || video.readyState < 2 || (decidido && !provisorio)) return;
      // nova resolução (troca de nível): as faixas são frações da imagem, o corte continua o mesmo
      if (w0 !== vw || h0 !== vh) { vw = w0; vh = h0; medidas = []; }
      if (!primeiraEm) primeiraEm = Date.now();
      if (!decidido && Date.now() - primeiraEm > 1600) { decidido = visto = provisorio = true; aplicar(); } // só quadros escuros: mostra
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
      if ((fx || fy) && !aceita(w0, h0, fx, fy)) {
        if (fx && aceita(w0, h0, fx, 0)) fy = 0;
        else if (fy && aceita(w0, h0, 0, fy)) fx = 0;
        else return; // margem de menu ou cena escura: não diz nada sobre as faixas
      }
      const agora = Date.now();
      medidas.push([agora, fx, fy]);
      medidas = medidas.filter((m) => agora - m[0] <= 4000);
      if (!decidido || provisorio) {
        if (medidas.length < 4) return;
        provisorio = false;
        mx = Math.min(...medidas.map((m) => m[1])); my = Math.min(...medidas.map((m) => m[2]));
        decidido = visto = true;
        return aplicar();
      }
      // 2.0.31: o corte fica travado depois de decidido. Ele mudava a toda hora (a imagem aproximava e afastava):
      // qualquer coisa clara nas faixas (legenda, logo do canal, menu) diminuía o corte e logo depois ele crescia de
      // novo. Para medir de novo (a fonte mudou de formato), "Faixas" desligado e ligado.
      return;
    }

    let avisado = '';
    function aplicar() {
      if (op.aoCorte) {
        const fx = ligado ? mx : 0, fy = ligado ? my : 0, k = fx.toFixed(4) + ',' + fy.toFixed(4);
        if (k !== avisado) { avisado = k; op.aoCorte(fx, fy); }
        return;
      }
      // com o painel do controle remoto aberto, a imagem inteira cabe no espaço que sobra (ao lado ou em cima dele)
      let W = caixa.clientWidth, H = caixa.clientHeight, x0 = 0;
      const painel = caixa.querySelector(':scope > .controle');
      const ladoE = painel?.querySelector(':scope > .ctlLadoE'), ladoD = painel?.querySelector(':scope > .ctlLadoD');
      if (painel?.classList.contains('lados') && ladoE && ladoD) { x0 = ladoE.offsetWidth; W = ladoD.offsetLeft - x0; } // controle dos dois lados da imagem
      else if (painel) { if (painel.offsetTop > 0) H = painel.offsetTop; else W = painel.offsetLeft; }
      const w0 = video.videoWidth, h0 = video.videoHeight;
      if (!W || !H || !w0 || !h0) { video.removeAttribute('style'); if (!visto && ligado) video.style.opacity = '0'; return; }
      const fx = ligado ? mx : 0, fy = ligado ? my : 0;
      const s = Math.min(W / (w0 * (1 - 2 * fx)), H / (h0 * (1 - 2 * fy)));
      Object.assign(video.style, { position: 'absolute', left: x0 + W / 2 + 'px', top: H / 2 + 'px', width: w0 * s + 'px', height: h0 * s + 'px', maxWidth: 'none', maxHeight: 'none', transform: 'translate(-50%,-50%)', objectFit: 'fill', opacity: visto || !ligado ? '' : '0' });
    }

    // Ao girar o iPhone/iPad, o "resize" chega antes de a tela terminar de se rearrumar (e o painel do controle
    // muda de baixo para o lado): mede de novo quando a caixa ou o painel mudam de tamanho e mais um pouco depois.
    const aoMudar = () => aplicar();
    let tGiro = [];
    const aoGirar = () => { aplicar(); tGiro.forEach(clearTimeout); tGiro = [150, 400, 900].map((ms) => setTimeout(aplicar, ms)); };
    const obs = typeof ResizeObserver === 'function' ? new ResizeObserver(() => requestAnimationFrame(aplicar)) : null;
    obs?.observe(caixa);
    window.addEventListener('resize', aoGirar);
    window.addEventListener('orientationchange', aoGirar);
    window.visualViewport?.addEventListener('resize', aoGirar);
    video.addEventListener('resize', aoMudar);
    video.addEventListener('loadedmetadata', aoMudar);
    timer = setInterval(() => { if (ligado) medir(); }, 250);
    return {
      ligar(v) { ligado = v; medidas = []; if (!v) mx = my = 0; else { decidido = provisorio = false; primeiraEm = 0; } aplicar(); }, // ligado de novo: decide logo, sem esconder
      /** O espaço da imagem mudou (painel do controle aberto ou fechado). */
      ajustar() {
        const painel = caixa.querySelector(':scope > .controle');
        if (painel && obs) obs.observe(painel);
        requestAnimationFrame(aplicar); setTimeout(aplicar, 300);
      },
      get ligado() { return ligado; },
      parar() { clearInterval(timer); obs?.disconnect(); tGiro.forEach(clearTimeout); window.removeEventListener('resize', aoGirar); window.removeEventListener('orientationchange', aoGirar); window.visualViewport?.removeEventListener('resize', aoGirar); video.removeEventListener('resize', aoMudar); video.removeAttribute('style'); },
    };
  }

  return { conectar, recorte };
})();
