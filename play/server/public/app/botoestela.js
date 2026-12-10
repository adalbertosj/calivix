// Botões na tela (2.0.10), como os do YouTube: ao tocar ou clicar na imagem de uma placa (do Umbrel ou deste
// aparelho), aparecem botões semitransparentes com as teclas principais do controle escolhido para essa fonte.
// Somem sozinhos depois de alguns segundos sem mexer, ou com outro toque na imagem.
//   Android (TV, TV box): setas, OK, Voltar e Menu.
//   Infravermelho (receptor): setas, OK, Canal + e −, Guia, Sair e "123" (mostra e esconde os números).
// O aparelho é o mesmo do teclado físico e do painel do controle (Controle.alvo): o padrão da fonte, o detectado
// na placa ou o último usado.
const BotoesTela = (() => {
  const ESPERA = 4000;
  const REPETE = /^(UP|DOWN|LEFT|RIGHT|CH_UP|CH_DOWN)$/;
  const SVG = (d) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">${d}</svg>`;
  const ICONES = {
    UP: SVG('<path d="M6 15l6-6 6 6"/>'), DOWN: SVG('<path d="M6 9l6 6 6-6"/>'),
    LEFT: SVG('<path d="M15 6l-6 6 6 6"/>'), RIGHT: SVG('<path d="M9 6l6 6-6 6"/>'),
    BACK: SVG('<path d="M9 14L4 9l5-5"/><path d="M4 9h10a6 6 0 010 12h-3"/>'), MENU: SVG('<path d="M4 6h16M4 12h16M4 18h16"/>'),
  };
  const ROTULOS = { UP: 'Cima', DOWN: 'Baixo', LEFT: 'Esquerda', RIGHT: 'Direita', OK: 'OK', BACK: 'Voltar', MENU: 'Menu', CH_UP: 'Canal +', CH_DOWN: 'Canal −', GUIDE: 'Guia', EXIT: 'Sair' };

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
    const adiar = () => { clearTimeout(timer); timer = setTimeout(esconder, ESPERA); };
    const b = (t, conteudo, cls = '') => `<button class="btB ${cls}" data-t="${t}" aria-label="${ROTULOS[t] || conteudo}">${conteudo}</button>`;
    const cruz = () => `<div class="btCruz">${b('UP', ICONES.UP, 'btCima')}${b('LEFT', ICONES.LEFT, 'btEsq')}${b('OK', 'OK', 'btOk')}${b('RIGHT', ICONES.RIGHT, 'btDir')}${b('DOWN', ICONES.DOWN, 'btBaixo')}</div>`;

    function desenhar() {
      pararRep();
      // a camada cobre só a imagem (com o painel do controle aberto, ela fica menor)
      const r = el.getBoundingClientRect(), v = (video || el).getBoundingClientRect();
      Object.assign(camada.style, { left: v.left - r.left + 'px', top: v.top - r.top + 'px', width: v.width + 'px', height: v.height + 'px' });
      const ir = !!aparelho.ir;
      const lado = ir
        ? `<div class="btColuna">${b('CH_UP', 'CH+', 'btTexto')}${b('CH_DOWN', 'CH−', 'btTexto')}</div>`
        : `<div class="btColuna">${b('BACK', ICONES.BACK)}${b('MENU', ICONES.MENU)}</div>`;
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
          if (REPETE.test(t)) rep = setTimeout(() => { rep = setInterval(() => { if (!x.isConnected) return pararRep(); adiar(); Controle.teclar(t, aparelho); }, 150); }, 450);
        };
        x.onpointerup = x.onpointerleave = x.onpointercancel = parar;
        x.onclick = (e) => e.stopPropagation();
      });
      const n = camada.querySelector('[data-num]');
      if (n) { n.onpointerdown = (e) => { e.preventDefault(); e.stopPropagation(); }; n.onclick = (e) => { e.stopPropagation(); numeros = !numeros; desenhar(); adiar(); }; }
    }

    async function mostrar() {
      aberto = true;
      const a = await Controle.alvo().catch(() => null);
      if (!aberto) return;
      if (!a) { aberto = false; op.semControle?.(); op.aoEsconder?.(); return; } // sem controle pronto para esta fonte: nada a mostrar
      aparelho = a; camada.hidden = false; desenhar(); adiar();
    }
    // toque ou clique na imagem: mostra; outro toque (fora dos botões) esconde
    const aoToque = (e) => {
      if (e.button > 0 || op.ignorar?.(e.target) || camada.contains(e.target) && e.target !== camada) return;
      if (el.querySelector('.ctlCamada')) return; // o painel está no modo mouse: o toque é da TV
      op.aoToque?.();
      if (aberto) esconder(); else mostrar();
    };
    el.addEventListener('click', aoToque);
    camada.addEventListener('click', (e) => { if (e.target === camada || e.target.classList.contains('btColuna') || e.target.classList.contains('btLinha')) esconder(); });
    window.addEventListener('resize', () => { if (aberto && aparelho && camada.isConnected) desenhar(); });
    return { esconder, mostrar, get aberto() { return aberto; } };
  }
  const h = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  return { ligar };
})();
