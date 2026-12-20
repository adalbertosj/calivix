// Botões na tela (2.0.10), como os do YouTube: ao tocar ou clicar na imagem de uma placa (do Umbrel ou deste
// aparelho), aparecem botões semitransparentes com as teclas principais do controle escolhido para essa fonte.
// Somem sozinhos depois de alguns segundos sem mexer, ou com outro toque na imagem.
//   Android (TV, TV box): setas, OK, Voltar, Início e Menu.
//   Infravermelho (receptor): setas, OK, Canal + e −, Guia, Sair e "123" (mostra e esconde os números).
// 2.0.15 (op.barra): a barra de cima do player e os botões andam juntos — o mesmo toque mostra ou esconde os dois,
// o mouse mexendo mostra os dois e um relógio só esconde os dois (a barra some com a classe "quieto" no player).
// Sem controle pronto para a fonte, só a barra aparece.
// O aparelho é o mesmo do teclado físico e do painel do controle (Controle.alvo): o padrão da fonte, o detectado
// na placa ou o último usado.
const BotoesTela = (() => {
  const ESPERA = 4000;
  const REPETE = /^(UP|DOWN|LEFT|RIGHT|CH_UP|CH_DOWN)$/;
  const SVG = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
  const ICONES = {
    UP: SVG('<path d="M6 15l6-6 6 6"/>'), DOWN: SVG('<path d="M6 9l6 6 6-6"/>'),
    LEFT: SVG('<path d="M15 6l-6 6 6 6"/>'), RIGHT: SVG('<path d="M9 6l6 6-6 6"/>'),
    BACK: SVG('<path d="M9 14L4 9l5-5"/><path d="M4 9h10a6 6 0 010 12h-3"/>'), HOME: SVG('<path d="M4 11l8-7 8 7"/><path d="M6 10v10h12V10"/>'), MENU: SVG('<path d="M4 6h16M4 12h16M4 18h16"/>'),
  };
  const ROTULOS = { UP: 'Cima', DOWN: 'Baixo', LEFT: 'Esquerda', RIGHT: 'Direita', OK: 'OK', BACK: 'Voltar', HOME: 'Início', MENU: 'Menu', CH_UP: 'Canal +', CH_DOWN: 'Canal −', GUIDE: 'Guia', EXIT: 'Sair' };

  /**
   * el: o player (a imagem fica no elemento `video` dentro dele, ou o próprio el); op: { ignorar(alvo) → true para
   * não reagir àquele toque (barra de cima, painel…), aoToque() (box: mostra a barra nativa) }
   */
  function ligar(el, video, op = {}) {
    const camada = document.createElement('div');
    camada.className = 'btTela';
    camada.hidden = true;
    el.appendChild(camada);
    let timer = null, aparelho = null, numeros = false, aberto = false, rep = null;
    // uma tecla segura repete; para ao soltar, ao sair do botão e sempre que os botões somem ou são redesenhados
    const pararRep = () => { clearTimeout(rep); clearInterval(rep); rep = null; };

    const esconder = () => { pararRep(); const era = aberto || !camada.hidden; aberto = false; numeros = false; camada.hidden = true; camada.innerHTML = ''; clearTimeout(timer); if (era) op.aoEsconder?.(); };
    const sinc = !!op.barra;
    let visivel = true, escondidoEm = 0;
    const esconderTudo = () => { esconder(); if (sinc) { visivel = false; escondidoEm = Date.now(); el.classList.add('quieto'); } };
    const adiar = () => { clearTimeout(timer); timer = setTimeout(sinc ? esconderTudo : esconder, ESPERA); };
    const mostrarTudo = () => { if (sinc) { visivel = true; el.classList.remove('quieto'); adiar(); } mostrar(); };
    const b = (t, conteudo, cls = '') => `<button class="btB ${cls}" data-t="${t}" aria-label="${ROTULOS[t] || conteudo}">${conteudo}</button>`;
    const cruz = () => `<div class="btCruz">${b('UP', ICONES.UP, 'btCima')}${b('LEFT', ICONES.LEFT, 'btEsq')}${b('OK', 'OK', 'btOk')}${b('RIGHT', ICONES.RIGHT, 'btDir')}${b('DOWN', ICONES.DOWN, 'btBaixo')}</div>`;

    // a camada cobre só a imagem (com o painel do controle aberto, ela fica menor)
    function posicionar() {
      const r = el.getBoundingClientRect(), v = (video || el).getBoundingClientRect();
      // 2.0.31: com "Faixas: cortar" o vídeo fica maior que a tela (as faixas pretas sobram para fora); a camada
      // fica só na parte que aparece. Antes ela seguia o vídeo inteiro e os botões dos lados saíam da tela.
      const esq = Math.max(v.left, r.left), dir = Math.min(v.right, r.right), cima = Math.max(v.top, r.top), baixo = Math.min(v.bottom, r.bottom);
      Object.assign(camada.style, { left: esq - r.left + 'px', top: cima - r.top + 'px', width: Math.max(0, dir - esq) + 'px', height: Math.max(0, baixo - cima) + 'px' });
    }
    function desenhar() {
      pararRep();
      posicionar();
      const ir = !!aparelho.ir;
      const lado = ir
        ? `<div class="btColuna">${b('CH_UP', 'CH+', 'btTexto')}${b('CH_DOWN', 'CH−', 'btTexto')}</div>`
        : `<div class="btColuna">${b('BACK', ICONES.BACK)}${b('HOME', ICONES.HOME)}${b('MENU', ICONES.MENU)}</div>`;
      const baixo = ir ? `<div class="btLinha">${b('GUIDE', 'Guia', 'btTexto btLargo')}${b('EXIT', 'Sair', 'btTexto btLargo')}<button class="btB btTexto btLargo ${numeros ? 'on' : ''}" data-num aria-label="Números">123</button></div>` : '';
      const num = ir && numeros ? `<div class="btNumeros">${[1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => b('NUM_' + n, n, 'btTexto')).join('')}<span></span>${b('NUM_0', '0', 'btTexto')}<span></span></div>` : '';
      camada.innerHTML = `<div class="btNome">${h(aparelho.nome)}</div>${lado}${num}${cruz()}${baixo}`;
      camada.querySelectorAll('[data-t]').forEach((x) => {
        const parar = () => { pararRep(); x.classList.remove('apertado'); };
        x.onpointerdown = (e) => {
          e.preventDefault(); e.stopPropagation();
          x.classList.add('apertado'); adiar();
          const t = x.dataset.t;
          pararRep();
          Controle.teclar(t, aparelho);
          op.aoTeclar?.(); // 2.0.41: a box passa do Estável para o Ao vivo, que responde na hora
          if (REPETE.test(t)) rep = setTimeout(() => { rep = setInterval(() => { if (!x.isConnected) return pararRep(); adiar(); Controle.teclar(t, aparelho); }, 150); }, 450);
        };
        x.onpointerup = x.onpointerleave = x.onpointercancel = parar;
        x.onclick = (e) => e.stopPropagation();
      });
      const n = camada.querySelector('[data-num]');
      if (n) { n.onpointerdown = (e) => { e.preventDefault(); e.stopPropagation(); }; n.onclick = (e) => { e.stopPropagation(); numeros = !numeros; desenhar(); adiar(); }; }
    }

    // 2.0.12: um toque sempre alterna. Antes, o toque que escondia os botões passava também pela imagem e os
    // mostrava de novo, e um toque enquanto o aparelho era procurado cancelava o anterior (era preciso tocar
    // várias vezes). Agora há um ouvinte só, e os botões aparecem na hora com o último aparelho conhecido
    // (a confirmação chega por trás e redesenha se o aparelho mudou).
    let pedido = 0;
    async function mostrar() {
      aberto = true;
      const meu = ++pedido;
      if (aparelho) { camada.hidden = false; desenhar(); adiar(); }
      const a = await Controle.alvo().catch(() => null);
      if (meu !== pedido || !aberto) return;
      if (!a) { aparelho = null; esconder(); if (sinc && visivel) adiar(); op.semControle?.(); return; } // sem controle pronto para esta fonte
      const mudou = !aparelho || a.id !== aparelho.id || !!a.ir !== !!aparelho.ir;
      aparelho = a;
      if (camada.hidden || mudou) { camada.hidden = false; desenhar(); adiar(); }
    }
    const aoToque = (e) => {
      if (e.button > 0 || op.ignorar?.(e.target)) return;
      if (e.target !== camada && camada.contains(e.target) && e.target.closest('button')) return; // um botão da camada
      if (el.querySelector('.ctlCamada')) return; // o painel está no modo mouse: o toque é da TV
      op.aoToque?.();
      if (sinc) { if (visivel) { pedido++; esconderTudo(); } else mostrarTudo(); return; }
      if (aberto) { pedido++; esconder(); } else mostrar();
    };
    el.addEventListener('click', aoToque);
    if (sinc) {
      // o mouse mexendo mostra tudo (logo depois de um clique que escondeu, não: a mão ainda está no mouse)
      el.addEventListener('pointermove', (e) => {
        if (e.pointerType !== 'mouse') return;
        if (visivel) adiar(); else if (Date.now() - escondidoEm > 800) mostrarTudo();
      });
      // mexer na barra ou no painel mantém tudo na tela
      el.addEventListener('pointerdown', (e) => { if (visivel && op.ignorar?.(e.target)) adiar(); }, true);
    }
    window.addEventListener('resize', () => { if (aberto && aparelho && camada.isConnected) desenhar(); });
    // 2.0.22: a imagem muda de lugar sem a janela mudar (painel do controle abrindo ou fechando, corte das faixas):
    // a camada acompanha. Antes, ao fechar o painel, os botões ficavam onde a imagem estava com ele aberto.
    // 2.0.41: o painel abre e fecha com animação e nem sempre muda o estilo do vídeo ou o tamanho do player (no Mac os
    // botões ficavam onde a imagem estava com o painel aberto). Agora a camada também segue o tamanho do próprio vídeo,
    // as mudanças dentro do player (painel entrando e saindo) e o fim das animações, e confere de novo logo depois.
    if (video && video !== el) {
      let quadro = 0, depois = [];
      const ajustar = () => { cancelAnimationFrame(quadro); quadro = requestAnimationFrame(() => { if (camada.isConnected && !camada.hidden) posicionar(); }); };
      const seguir = () => { ajustar(); depois.forEach(clearTimeout); depois = [150, 400, 800].map((ms) => setTimeout(ajustar, ms)); };
      new MutationObserver(seguir).observe(video, { attributes: true, attributeFilter: ['style', 'class'] });
      new MutationObserver(seguir).observe(el, { attributes: true, attributeFilter: ['style', 'class'], childList: true });
      if (typeof ResizeObserver === 'function') { const ro = new ResizeObserver(seguir); ro.observe(el); ro.observe(video); }
      el.addEventListener('transitionend', seguir, true);
      window.addEventListener('resize', seguir);
    }
    return { esconder: sinc ? esconderTudo : esconder, mostrar: sinc ? mostrarTudo : mostrar, get aberto() { return aberto; } };
  }
  const h = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  return { ligar };
})();
