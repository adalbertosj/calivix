// Calivix — controle remoto (Calivix Remote) no player do No Ar: os botões de um controle de TV e os
// atalhos de apps, para o aparelho ligado no HDMI da placa (ou outro escolhido na aba Aparelhos). Quem fala com
// as TVs é o servidor do Calivix (pelo servidor do Play): funciona de casa e de fora, pela Tailnet.
'use strict';

const Controle = (() => {
  const ICONES = {
    power: '<path d="M12 3v8"/><path d="M6.3 6.8a8 8 0 1 0 11.4 0"/>',
    up: '<path d="M6 15l6-6 6 6"/>', down: '<path d="M6 9l6 6 6-6"/>', left: '<path d="M15 6l-6 6 6 6"/>', right: '<path d="M9 6l6 6-6 6"/>',
    back: '<path d="M9 14L4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/>',
    home: '<path d="M3 11l9-7 9 7"/><path d="M5 10v10h14V10"/>',
    menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
    mute: '<path d="M4 9v6h4l5 4V5L8 9z"/><path d="M17 9l4 6M21 9l-4 6"/>',
    volUp: '<path d="M4 9v6h4l5 4V5L8 9z"/><path d="M17 12h5M19.5 9.5v5"/>',
    volDown: '<path d="M4 9v6h4l5 4V5L8 9z"/><path d="M17 12h5"/>',
    play: '<path d="M6 5v14l7-7z"/><path d="M16 5v14M20 5v14"/>',
    rew: '<path d="M11 6l-7 6 7 6zM20 6l-7 6 7 6z"/>', ff: '<path d="M13 6l7 6-7 6zM4 6l7 6-7 6z"/>',
    input: '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8 21h8M12 17v4"/>',
    settings: '<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/>',
    fechar: '<path d="M6 6l12 12M18 6L6 18"/>',
    toque: '<rect x="5" y="3" width="14" height="18" rx="3"/><path d="M12 8v4"/>',
    seta: '<path d="M5 3l14 8-6 2-3 6z"/>',
    grade: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
    teclado: '<rect x="2" y="6" width="20" height="12" rx="2"/><path d="M6 10h.01M10 10h.01M14 10h.01M18 10h.01M7 14h10"/>',
    // Apple TV: apps abertos (duas janelas), Central de Controle (dois botões deslizantes), próximo e anterior
    apps: '<rect x="8" y="4" width="13" height="12" rx="2"/><path d="M16 20H5a2 2 0 0 1-2-2V9"/>',
    central: '<rect x="3" y="4" width="18" height="7" rx="3.5"/><circle cx="7" cy="7.5" r="1.3"/><rect x="3" y="13" width="18" height="7" rx="3.5"/><circle cx="17" cy="16.5" r="1.3"/>',
    ant: '<path d="M18 6l-9 6 9 6zM6 6v12"/>', prox: '<path d="M6 6l9 6-9 6zM18 6v12"/>',
    // 2.0.47: mais ícones para os botões editados à mão (os mesmos nomes no Calivix Remote)
    tocar: '<path d="M7 5v14l11-7z"/>', pausa: '<path d="M8 5v14M16 5v14"/>', parar: '<rect x="6" y="6" width="12" height="12" rx="1.5"/>',
    info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/>', lista: '<path d="M9 6h11M9 12h11M9 18h11M4 6h.01M4 12h.01M4 18h.01"/>',
    guia: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>', tv: '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8 21h8"/>',
    estrela: '<path d="M12 3l2.8 5.7 6.2.9-4.5 4.4 1 6.2L12 17.3 6.5 20.2l1-6.2L3 9.6l6.2-.9z"/>',
    coracao: '<path d="M12 20s-7-4.4-7-10a4 4 0 0 1 7-2.6A4 4 0 0 1 19 10c0 5.6-7 10-7 10z"/>',
  };
  // os ícones que se pode pôr num botão do controle infravermelho (Editar)
  const ICONES_TECLA = ['power', 'up', 'down', 'left', 'right', 'back', 'home', 'menu', 'mute', 'volUp', 'volDown', 'tocar', 'pausa', 'play', 'parar',
    'rew', 'ff', 'input', 'settings', 'info', 'lista', 'guia', 'tv', 'estrela', 'coracao', 'fechar'];
  const ic = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICONES[n]}</svg>`;
  // teclas que repetem enquanto o dedo fica no botão
  const REPETE = new Set(['UP', 'DOWN', 'LEFT', 'RIGHT', 'VOL_UP', 'VOL_DOWN', 'CH_UP', 'CH_DOWN', 'REWIND', 'FORWARD']);
  // Teclado do computador / do iPad (com o botão Ativado ligado, mesmo com o painel fechado): as letras viram
  // texto no campo da TV; estas teclas viram botões do controle. Com Option/Alt: as do controle que não têm tecla.
  const TECLAS_FISICAS = { ArrowUp: 'UP', ArrowDown: 'DOWN', ArrowLeft: 'LEFT', ArrowRight: 'RIGHT', Enter: 'OK', Tab: 'BACK', Escape: 'BACK', Backspace: 'DEL',
    Home: 'HOME', PageUp: 'CH_UP', PageDown: 'CH_DOWN', AudioVolumeUp: 'VOL_UP', AudioVolumeDown: 'VOL_DOWN', AudioVolumeMute: 'MUTE',
    MediaPlayPause: 'PLAY_PAUSE', MediaTrackNext: 'NEXT', MediaTrackPrevious: 'PREV', ContextMenu: 'MENU' };
  // Infravermelho (receptor de TV a cabo…): não há texto, então as letras e os números viram atalhos das teclas.
  // Os mesmos no Calivix Remote do iPad.
  const TECLAS_IR_FISICAS = { ArrowUp: 'UP', ArrowDown: 'DOWN', ArrowLeft: 'LEFT', ArrowRight: 'RIGHT', Enter: 'OK', Escape: 'BACK', Backspace: 'BACK',
    PageUp: 'CH_UP', PageDown: 'CH_DOWN', Tab: 'BACK', ContextMenu: 'MENU', AudioVolumeUp: 'VOL_UP', AudioVolumeDown: 'VOL_DOWN', AudioVolumeMute: 'MUTE',
    MediaPlayPause: 'PLAY_PAUSE', F1: 'RED', F2: 'GREEN', F3: 'YELLOW', F4: 'BLUE',
    '+': 'VOL_UP', '=': 'VOL_UP', '-': 'VOL_DOWN', m: 'MUTE', ']': 'CH_UP', '[': 'CH_DOWN', g: 'GUIDE', i: 'INFO', n: 'MENU',
    s: 'EXIT', x: 'EXIT', l: 'LAST', p: 'POWER', ' ': 'PLAY_PAUSE', ',': 'REWIND', '.': 'FORWARD', r: 'RED', v: 'GREEN', a: 'YELLOW', z: 'BLUE',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => [String(n), 'NUM_' + n])) };
  const TECLAS_ALT = { KeyH: 'HOME', KeyM: 'MUTE', KeyB: 'BACK', KeyN: 'MENU', ArrowUp: 'VOL_UP', ArrowDown: 'VOL_DOWN', Space: 'PLAY_PAUSE', ArrowLeft: 'REWIND', ArrowRight: 'FORWARD' };

  let C = null; // painel aberto: { el, placa, sit, atual, aba, timer, ... }
  // Teclado físico: vale com o painel aberto ou, com ele fechado, enquanto o player do No Ar estiver aberto (placa).
  // (a preferência é lida na hora de usar: o pref do app só existe depois que app.js carrega)
  const T = { _ativo: null, placa: null, sit: null, quando: 0, buf: '', timer: null, fila: Promise.resolve() };
  const ativo = () => (T._ativo ??= pref.get('controle.teclado', true));
  const visiveis = (sit) => (sit?.aparelhos || []).filter((a) => !a.oculto);

  // ---------- disposição do controle ----------
  // Três desenhos, todos disponíveis em todos os sistemas: Botões (direcional redondo e botões), Toque (a superfície
  // de deslizar) e Videogame (direcional no meio; deitado no celular, metade de cada lado da imagem).
  // Sem escolha do usuário: Mac/Windows e a box = Botões; iPhone/Android = Toque; iPad = Toque, e Botões quando
  // um teclado físico está ligado nele.
  const DISPOSICOES = { classico: 'Botões', toque: 'Toque', jogo: 'Videogame' };
  const SISTEMA = (() => {
    const ua = navigator.userAgent;
    if (/controle\.html/.test(location.pathname)) return 'box';
    if (/iPhone|iPod/.test(ua)) return 'iphone';
    if (/iPad/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'ipad';
    if (/Android/.test(ua)) return 'android';
    return 'computador';
  })();
  let tecladoFisico = false; // iPad: apareceu uma tecla fora dos campos de texto (só um teclado físico faz isso)
  const automatica = () => (SISTEMA === 'ipad' ? (tecladoFisico ? 'classico' : 'toque') : SISTEMA === 'iphone' || SISTEMA === 'android' ? 'toque' : 'classico');
  const disposicao = () => { const d = pref.get('controle.layout', null); return DISPOSICOES[d] ? d : automatica(); };
  // celular deitado: o Videogame fica metade de cada lado da imagem
  const LADOS = typeof matchMedia === 'function' ? matchMedia('(pointer:coarse) and (max-height:500px) and (min-aspect-ratio:1/1)') : null;
  LADOS?.addEventListener?.('change', () => { if (C && disposicao() === 'jogo') desenhar(); });
  if (SISTEMA !== 'computador') document.addEventListener('keydown', (e) => {
    if (tecladoFisico || /input|select|textarea/i.test(e.target.tagName) || e.target.isContentEditable) return;
    // box e app Android (controle.html): o controle da TV também manda setas e OK; só uma letra prova o teclado
    if (SISTEMA === 'box' && !/^[a-z]$/i.test(e.key) && e.key !== 'Tab') return;
    tecladoFisico = true;
    if (C && C.aba === 'controle') desenhar(); // iPad: vira Botões; e as etiquetas das teclas aparecem
  }, true);

  // Etiquetas do teclado: embaixo de cada botão, a tecla do teclado físico que o aciona (como no Feixe). Só com um
  // teclado físico (computador, ou depois da primeira tecla no iPad/iPhone/Android) e com o Teclado ativado.
  // Os mesmos mapas de TECLAS_FISICAS/TECLAS_ALT (TV) e TECLAS_IR_FISICAS (infravermelho).
  // ?teclado=1: o app Android avisa que há um teclado físico (completo) ligado no aparelho
  const temTeclado = () => SISTEMA === 'computador' || tecladoFisico || new URLSearchParams(location.search).get('teclado') === '1';
  const OPT = /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent) ? '⌥' : 'Alt+';
  const SETAS = { UP: '↑', DOWN: '↓', LEFT: '←', RIGHT: '→', OK: '↵' };
  const ETIQ_TV = { ...SETAS, BACK: 'Tab', DEL: '⌫', HOME: 'Home', CH_UP: 'PgUp', CH_DOWN: 'PgDn', MENU: OPT + 'N',
    VOL_UP: OPT + '↑', VOL_DOWN: OPT + '↓', MUTE: OPT + 'M', PLAY_PAUSE: OPT + 'Espaço', REWIND: OPT + '←', FORWARD: OPT + '→' };
  const ETIQ_IR = { ...SETAS, BACK: 'Tab', CH_UP: ']', CH_DOWN: '[', VOL_UP: '+', VOL_DOWN: '−', MUTE: 'M', GUIDE: 'G', INFO: 'I', MENU: 'N',
    EXIT: 'S', LAST: 'L', POWER: 'P', PLAY_PAUSE: 'Espaço', REWIND: ',', FORWARD: '.', RED: 'R', GREEN: 'V', YELLOW: 'A', BLUE: 'Z',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  function etiquetas(el, ir) {
    el.querySelectorAll('.ctlKbd').forEach((k) => { k.parentElement?.classList.remove('comKbd'); k.remove(); });
    if (!ativo() || !temTeclado()) return;
    const mapa = ir ? ETIQ_IR : ETIQ_TV;
    el.querySelectorAll('.ctlCorpo [data-t]').forEach((b) => {
      const k = mapa[b.dataset.t];
      if (!k) return;
      const s = document.createElement('span'); s.className = 'ctlKbd'; s.textContent = k; s.setAttribute('aria-hidden', 'true');
      b.appendChild(s); b.classList.add('comKbd');
    });
  }

  const vibrar = () => { try { navigator.vibrate?.(8); } catch {} };
  const atual = () => C?.sit?.aparelhos?.find((a) => a.id === C.atual) || null;
  const pronto = (a) => !!a && (a.metodo === 'adb' || !!a.pareadoEm);

  // Escolhe o aparelho: o ligado à placa, senão o último usado, senão o primeiro pareado.
  function escolher() {
    C.atual = escolhido(C.sit, C.placa, C.atual, C.fonte);
  }
  function escolhido(sit, placa, agora, fonte = placa) {
    const l = visiveis(sit);
    const padrao = fonte && sit.padroes?.[fonte]?.aparelho; // o controle padrão que o usuário deu a esta fonte
    const daPlaca = placa && (sit.noAr || []).find((x) => x.placa === placa)?.aparelho;
    const ultimo = pref.get('controle.aparelho', null);
    const ok = (id) => id && l.some((a) => a.id === id);
    return ok(agora) ? agora : ok(padrao) ? padrao : ok(daPlaca) ? daPlaca : peloNome(sit, placa) || (ok(ultimo) ? ultimo : (l.find((a) => a.pareadoEm || a.metodo === 'adb') || l[0])?.id || null);
  }
  // 2.0.54: placa e aparelho com o mesmo nome (o usuário dá o nome às placas): é ele, até a imagem dizer outra coisa
  function peloNome(sit, placa) {
    const p = placa && (sit?.noAr || []).find((x) => x.placa === placa);
    if (!p?.nome || p.aparelho) return null;
    const n = (s) => String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').trim().toLowerCase();
    const l = visiveis(sit).filter((a) => pronto(a) && n(a.nome) === n(p.nome));
    return l.length === 1 ? l[0].id : null;
  }
  // O aparelho da placa aberta é conhecido (padrão, detectado ou de mesmo nome)? O último usado é só um palpite.
  function conhecido(sit, placa, fonte) {
    const ok = (id) => !!id && visiveis(sit).some((a) => a.id === id);
    return ok(sit?.padroes?.[fonte]?.aparelho) || ok((sit?.noAr || []).find((x) => x.placa === placa)?.aparelho) || !!peloNome(sit, placa);
  }

  // 2.0.29: escolher um aparelho que a imagem não tem como achar (infravermelho ou sem ADB) com uma placa aberta
  // guarda ele na placa: ao fechar e abrir de novo o controle (e nos outros apps), ele continua escolhido.
  function ligarNaPlaca(id) {
    const a = C?.sit?.aparelhos?.find((x) => x.id === id);
    const n = C?.placa && (C.sit.noAr || []).find((x) => x.placa === C.placa);
    if (!a || !n || n.aparelho === id || n.padrao || a.metodo === 'adb' || a.tvId) return;
    n.aparelho = id;
    api('/api/aovivo/' + C.placa, 'PATCH', { controle: id }).catch(() => {});
  }

  // Descobre sozinho o aparelho ligado na placa aberta: o servidor compara a imagem da placa com a tela de cada
  // TV e guarda o resultado na placa (vale para todos os apps). Uma vez por minuto por placa, em segundo plano.
  const detectados = new Map(); // placa -> quando
  async function detectar(placa) {
    if (!placa || Date.now() - (detectados.get(placa) || 0) < 60000) return;
    detectados.set(placa, Date.now());
    let r;
    try { r = await api('/api/controle/detectar/' + encodeURIComponent(placa), 'POST'); } catch { return; }
    if (!r?.aparelho) return;
    if (T.placa === placa) { T.sit = null; buscarAlvo(); } // o teclado e o mouse escolhem de novo
    if (!C || C.placa !== placa || !C.sit) return;
    const n = (C.sit.noAr ||= []).find((x) => x.placa === placa);
    if (n) n.aparelho = r.aparelho;
    if (!C.manual && C.atual !== r.aparelho && visiveis(C.sit).some((a) => a.id === r.aparelho)) { C.atual = r.aparelho; desenhar(); }
  }

  async function carregar() {
    try { C.sit = await api('/api/controle'); C.erro = null; }
    catch (e) { C.erro = e.message; C.sit = C.sit || null; }
    if (!C) return;
    if (C.sit?.ligado) escolher();
    if (C.sit?.ligado && C.primeira) {
      // na abertura: o padrão da fonte manda (pode ser um super controle); sem padrão, volta o último super controle usado
      C.primeira = false;
      const pd = C.fonte && C.sit.padroes?.[C.fonte]?.aparelho;
      C.super = pd ? (pd.startsWith('super:') ? pd.slice(6) : null) : pref.get('controle.super', null);
    }
    desenhar();
  }

  // fonte/nomeFonte: a fonte de vídeo aberta (placa do Umbrel = o id dela; placa deste aparelho = "local:<nome>"),
  // para o controle padrão dela.
  function abrir(player, { placa = null, fonte = placa, nomeFonte = '', aoMudar } = {}) {
    if (C) return fechar();
    const el = document.createElement('aside');
    el.className = 'controle';
    player.appendChild(el);
    player.classList.add('comControle');
    C = { el, player, placa, fonte, nomeFonte, aoMudar, aba: 'controle', sit: null, atual: null, primeira: true };
    el.innerHTML = '<div class="ctlCarregando fraco">Abrindo o controle…</div>';
    carregar();
    detectar(placa);
    C.timer = setInterval(atualizarEstado, 5000);
    aoMudar?.(true);
  }
  function fechar() {
    if (!C) return;
    if (R.alvo && modoToque() === 'mouse') rato({ fim: true }, { id: R.alvo });
    clearInterval(C.timer);
    tirarCamada();
    C.el.remove(); C.player.classList.remove('comControle', 'ctlLados');
    const f = C.aoMudar; C = null; f?.(false);
    buscarAlvo(); // com o painel fechado, o mouse continua valendo sobre a imagem
  }
  const aberto = () => !!C;

  async function atualizarEstado() {
    if (!C?.sit?.ligado || !C.atual || C.aba !== 'controle' || document.hidden) return;
    try {
      const a = await api('/api/controle/' + C.atual);
      const i = C.sit.aparelhos.findIndex((x) => x.id === a.id);
      if (i >= 0) { C.sit.aparelhos[i] = a; desenharEstado(); }
    } catch {}
  }

  // Tudo o que vai para a TV passa por uma fila só: as teclas e o texto chegam na ordem em que foram dados.
  const naFila = (fn) => (T.fila = T.fila.catch(() => {}).then(fn));
  function enviar(tecla, acao, a = atual()) {
    if (!a) return;
    vibrar();
    return naFila(async () => {
      try { await api(`/api/controle/${a.id}/tecla`, 'POST', { tecla, ...(acao ? { acao } : {}) }); marcar(true); }
      catch (e) { marcar(false, e.message); }
    });
  }
  function digitar(texto, a = atual()) {
    if (!a || !texto) return;
    return naFila(async () => {
      try { await api(`/api/controle/${a.id}/texto`, 'POST', { texto }); marcar(true); }
      catch (e) { marcar(false, e.message); }
    });
  }

  // ---------- teclado físico ----------
  async function alvoTeclado() {
    if (C?.sit?.ligado) return atual();
    if (!T.sit || Date.now() - T.quando > 30000) { try { T.sit = await api('/api/controle'); T.quando = Date.now(); } catch { return null; } }
    const id = escolhido(T.sit, T.placa, null, T.fonte);
    return visiveis(T.sit).find((a) => a.id === id && pronto(a)) || null;
  }
  // o aparelho que vai receber o teclado, sem esperar o servidor (null se ainda não sabe)
  function alvoJa() {
    if (C?.sit?.ligado) return C.super ? null : atual();
    if (!T.sit) return null;
    const id = escolhido(T.sit, T.placa, null, T.fonte);
    return visiveis(T.sit).find((a) => a.id === id && pronto(a)) || null;
  }
  function soltarTexto() {
    clearTimeout(T.timer); T.timer = null;
    const s = T.buf; T.buf = '';
    if (s) alvoTeclado().then((a) => digitar(s, a));
  }
  // 2.0.27: acentos fora de uma caixa de texto. O navegador entrega a tecla morta só como "Dead" e a letra seguinte
  // sem o acento (a composição do sistema só acontece num campo de texto); então o app compõe: ´ + e = é, ~ + a = ã…
  // Layouts: Brasileiro Pro / EUA Internacional (' ´, " ¨, ` `, ~ ~, ^ ^; ' + c = ç), ABNT2 (´ ` ~ ^ ¨) e o Option do Mac.
  const MORTAS_EUA = { Quote: ['\u0301', "'"], 'Shift+Quote': ['\u0308', '"'], Backquote: ['\u0300', '`'], 'Shift+Backquote': ['\u0303', '~'], 'Shift+Digit6': ['\u0302', '^'] };
  const MORTAS_ABNT = { BracketLeft: ['\u0301', '´'], 'Shift+BracketLeft': ['\u0300', '`'], Quote: ['\u0303', '~'], 'Shift+Quote': ['\u0302', '^'], 'Shift+Digit6': ['\u0308', '¨'] };
  const MORTAS_OPTION = { 'Alt+KeyE': ['\u0301', '´'], 'Alt+Backquote': ['\u0300', '`'], 'Alt+KeyI': ['\u0302', 'ˆ'], 'Alt+KeyN': ['\u0303', '˜'], 'Alt+KeyU': ['\u0308', '¨'] };
  let abnt = false; // o teclado ABNT2 tem a tecla Ç no lugar do ponto e vírgula
  try { navigator.keyboard?.getLayoutMap?.().then((m) => { abnt = m.get('Semicolon') === 'ç'; }).catch(() => {}); } catch {}
  let morta = null; // [acento combinante, como fica sozinho, ' + c vira ç]
  function teclaMorta(e) {
    const k = (e.altKey ? 'Alt+' : '') + (e.shiftKey ? 'Shift+' : '') + e.code;
    const m = MORTAS_OPTION[k] || (abnt ? MORTAS_ABNT : MORTAS_EUA)[k];
    return m ? [...m, !abnt && !e.altKey && e.code === 'Quote' && !e.shiftKey] : null;
  }
  function comporMorta(ch) {
    const [acento, sozinho, cedilha] = morta; morta = null;
    if (ch === ' ') return sozinho;
    if (cedilha && (ch === 'c' || ch === 'C')) return ch === 'c' ? 'ç' : 'Ç';
    const junto = (ch + acento).normalize('NFC');
    return junto.length === 1 ? junto : sozinho + ch; // sem a letra acentuada: o acento e a letra, como no Mac
  }
  function aoTeclar(e) {
    if (!ativo() || !(C || T.fonte) || e.metaKey || e.ctrlKey || e.isComposing) return;
    if (/input|select|textarea/i.test(e.target.tagName) || e.target.isContentEditable || document.querySelector('.modal')) return;
    // com a transmissão aberta, o Esc é sempre do app (fecha a transmissão); o Voltar do aparelho é o Tab
    if (e.key === 'Escape' && T.fonte) return;
    let tecla = null, texto = null;
    const ja = alvoJa();
    if (ja?.ir && !e.altKey) {
      tecla = TECLAS_IR_FISICAS[e.key] || TECLAS_IR_FISICAS[e.key.toLowerCase()] || null;
      if (!tecla) return;
      e.preventDefault(); e.stopImmediatePropagation();
      if (C?.sit?.ligado && C.ensinando && atual()?.id === ja.id) return ensinar(tecla); // ensinando: a tecla do teclado ensina a do controle
      return enviar(tecla, null, ja);
    }
    if (e.key === 'Dead') {
      const m = teclaMorta(e);
      if (m) { e.preventDefault(); e.stopImmediatePropagation(); morta = morta ? null : m; } // duas mortas seguidas: desiste
      return;
    }
    if (e.key === 'Shift' || e.key === 'Alt' || e.key === 'CapsLock') return; // o Shift de "Ã" não desfaz o acento
    if (e.altKey && TECLAS_ALT[e.code]) tecla = TECLAS_ALT[e.code];
    else if (!e.altKey && TECLAS_FISICAS[e.key]) tecla = TECLAS_FISICAS[e.key];
    else if (e.key.length === 1) texto = morta ? comporMorta(e.key) : e.key;
    morta = null;
    if (!tecla && !texto) return;
    e.preventDefault(); e.stopImmediatePropagation();
    if (texto) { T.buf += texto; clearTimeout(T.timer); T.timer = setTimeout(soltarTexto, 60); return; }
    soltarTexto();
    alvoTeclado().then((a) => a && enviar(tecla, null, a));
  }
  document.addEventListener('keydown', aoTeclar, true);
  /** O player do No Ar avisa qual placa está aberta (null ao fechar): o teclado vale mesmo com o painel fechado. */
  function atalhos(placa, fonte = placa, player = null) {
    T.placa = placa; T.fonte = fonte; T.sit = null; T.player = player; detectar(placa);
    if (!player) tirarCamada();
    // já busca a lista: o primeiro toque no teclado precisa saber se o aparelho é infravermelho
    buscarAlvo();
  }
  function buscarAlvo() {
    const fonte = T.fonte;
    if (!fonte) return;
    api('/api/controle').then((s) => { if (T.fonte === fonte) { T.sit = s; T.quando = Date.now(); if (!C) camada(); } }).catch(() => {});
  }
  function alternarTeclado() {
    T._ativo = !ativo(); pref.set('controle.teclado', T._ativo);
    const b = C?.el.querySelector('[data-teclado]');
    if (b) { b.classList.toggle('on', ativo()); b.textContent = ativo() ? 'Ativado' : 'Desativado'; }
    if (C?.el.querySelector('.ctlCorpo [data-t]')) etiquetas(C.el, !!atual()?.ir);
    aviso(ativo() ? 'Teclado ativado: o que você digitar vai para a TV, mesmo com o controle fechado.' : 'Teclado desativado: as teclas voltam a valer só para o app.');
  }
  function abrirApp(app) {
    const a = atual(); if (!a) return;
    vibrar();
    return naFila(async () => {
      try { await api(`/api/controle/${a.id}/app`, 'POST', { app }); marcar(true); }
      catch (e) { marcar(false, e.message); }
    });
  }
  function marcar(ok, msg) {
    const s = C?.el.querySelector('.ctlSit');
    if (!s) return;
    if (ok) { if (s.dataset.erro) { s.dataset.erro = ''; desenharEstado(); } return; }
    s.dataset.erro = '1'; s.textContent = msg; s.classList.add('ruim');
    if (/pareie|não foi pareado/i.test(msg)) carregar();
  }

  // ---------- desenho ----------
  function desenhar() {
    if (!C) return;
    const el = C.el;
    const sup = C.sit?.ligado && C.aba === 'controle' && C.super && (C.sit.supers || []).find((x) => x.id === C.super);
    if (C.super && C.sit && !sup && (C.sit.supers || []).every((x) => x.id !== C.super)) C.super = null;
    const noControle = !sup && C.sit?.ligado && C.aba === 'controle' && pronto(atual());
    const receptor = !!(noControle && atual().ir);
    const lados = !!(noControle && !receptor && !atual().apple && disposicao() === 'jogo' && LADOS?.matches && SISTEMA !== 'box');
    const botaoDisp = `<button class="icone ctlDispB" data-disp aria-label="Disposição do controle" title="Disposição e visual do controle: ${DISPOSICOES[disposicao()]}">${ic('grade')}</button>`;
    const topo = `<div class="ctlTopo">
        <div class="ctlAbas"><button class="aba ${C.aba === 'controle' ? 'on' : ''}" data-aba="controle">Controle</button><button class="aba ${C.aba === 'aparelhos' ? 'on' : ''}" data-aba="aparelhos">Aparelhos</button></div>
        <button class="ctlAtivado ${ativo() ? 'on' : ''}" data-teclado title="Teclado do computador ou do iPad: com Ativado, as setas, o Enter e o que você digitar vão para a TV, mesmo com o controle fechado">${ativo() ? 'Ativado' : 'Desativado'}</button>
        ${noControle || sup ? botaoDisp : ''}
        <button class="icone" data-fechar aria-label="Fechar o controle">${ic('fechar')}</button></div>`;
    let corpo;
    if (!C.sit) corpo = `<div class="vazio"><p>Não deu para abrir o controle.</p><p class="fraco">${h(C.erro || '')}</p><button class="b" data-tentar>Tentar de novo</button></div>`;
    else if (!C.sit.ligado) corpo = telaLigar();
    else if (sup) corpo = SuperControle.tela(ctxSuper(sup));
    else if (!noControle) corpo = telaAparelhos();
    else corpo = (receptor ? telaReceptor(atual()) : telaControle(lados)) + (lados ? '' : extrasHtml(atual()));
    const eraLados = el.classList.contains('lados');
    el.classList.toggle('lados', lados);
    C.player.classList.toggle('ctlLados', lados);
    el.innerHTML = lados ? corpo.replace('<!--topo-->', `<div class="ctlTopo ctlTopoLados">${botaoDisp}<button class="ctlAtivado ${ativo() ? 'on' : ''}" data-teclado title="Teclado físico: com Ativado, as teclas vão para a TV">Teclado</button><button class="icone" data-fechar aria-label="Fechar o controle">${ic('fechar')}</button></div>`)
      : topo + `<div class="ctlCorpo ${sup ? 'disp-super' : receptor ? 'disp-receptor' : noControle ? 'disp-' + disposicao() : ''}">${corpo}</div>`;
    el.querySelectorAll('[data-aba]').forEach((b) => b.onclick = () => { C.aba = b.dataset.aba; desenhar(); });
    el.querySelector('[data-fechar]').onclick = fechar;
    el.querySelector('[data-teclado]').onclick = alternarTeclado;
    el.querySelector('[data-disp]')?.addEventListener('click', (e) => menuDisposicao(e.currentTarget));
    el.querySelector('[data-tentar]')?.addEventListener('click', carregar);
    if (C.sit && !C.sit.ligado) ligarTelaLigar();
    else if (sup) SuperControle.ligar(el, ctxSuper(sup));
    else if (C.sit && !noControle) ligarAparelhos();
    else if (C.sit) { ligarControle(); ligarExtras(); }
    el.querySelector('[data-atalhos]')?.addEventListener('click', mostrarAtalhos);
    if (noControle) etiquetas(el, receptor);
    camada(); // o mouse do aparelho sobre a imagem da TV
    if (eraLados !== lados) C.aoMudar?.(true); // a imagem muda de lugar
  }
  // ---------- super controle (supercontrole.js) ----------
  // os super controles da lista (os anexos são os botões extras do controle de um aparelho)
  const livres = () => (C.sit?.supers || []).filter((x) => !x.anexo);
  const anexoDe = (a) => a && (C.sit?.supers || []).find((x) => x.anexo === a.id);
  // 2.0.42: botões extras embaixo do controle de um aparelho (teclas a mais, atalhos de vários comandos, figuras)
  function extrasHtml(a) {
    const sup = anexoDe(a);
    if (!sup) return `<button class="ctlExtrasB" data-extras-criar title="Acrescentar botões a este controle: teclas a mais, atalhos de canal com vários comandos e figuras">＋ Botões</button>`;
    if (!sup.itens.length && !C.montandoExtras) return `<button class="ctlExtrasB" data-extras-editar>＋ Botões</button>`;
    return `<div class="ctlExtras">${SuperControle.tela(ctxSuper(sup))}</div>`;
  }
  function ligarExtras() {
    const a = atual();
    C.el.querySelector('[data-extras-criar]')?.addEventListener('click', async () => {
      try { const n = await api('/api/controle/supers', 'POST', { nome: a.nome.slice(0, 40), anexo: a.id, itens: [] }); (C.sit.supers ||= []).push(n); C.montandoExtras = true; desenhar(); }
      catch (e) { aviso(e.message); }
    });
    C.el.querySelector('[data-extras-editar]')?.addEventListener('click', () => { C.montandoExtras = true; desenhar(); });
    const sup = anexoDe(a);
    if (sup && C.el.querySelector('.ctlExtras')) SuperControle.ligar(C.el, ctxSuper(sup));
  }
  function ctxSuper(sup) {
    const porId = (id) => (C.sit.aparelhos || []).find((a) => a.id === id) || null;
    return {
      el: C.el, sup, montando: !!(sup.anexo ? C.montandoExtras : C.montando),
      aparelho: porId,
      aparelhos: () => visiveis(C.sit),
      teclas: () => C.sit.teclas || [],
      aviso: (m) => aviso(m),
      redesenhar: desenhar,
      montar: (sim) => { if (sup.anexo) C.montandoExtras = sim; else C.montando = sim; desenhar(); },
      enviar: (b) => {
        const a = porId(b.aparelho);
        // ensinando as teclas do receptor: o botão a mais ensina a tecla dele
        if (sup.anexo && a?.ir && C.ensinando && a.id === sup.anexo) return ensinar(b.tecla);
        if (!a) return aviso('Esse botão é de um aparelho que não existe mais. Toque em Montar para trocar.');
        if (a.ir && !(a.aprendidas || []).includes(b.tecla)) return aviso(`A tecla “${SuperControle.nomeTecla(b.tecla)}” ainda não foi ensinada a ${a.nome}: ensine no controle dele (aba Aparelhos › Controlar › Ensinar teclas).`, 7000);
        enviar(b.tecla, null, a);
      },
      // botão de vários comandos (2.0.11): o servidor executa a sequência
      apertar: (b) => {
        if (sup.anexo && C.ensinando) return aviso('Este botão é um atalho de vários comandos: ele usa as teclas já ensinadas. Para ensinar, toque nas teclas de um comando só.', 6000);
        for (const c of b.comandos) {
          const a = porId(c.aparelho);
          if (!a) return aviso('Um dos comandos é de um aparelho que não existe mais. Toque em Montar para trocar.');
          if (a.ir && !(a.aprendidas || []).includes(c.tecla)) return aviso(`A tecla “${SuperControle.nomeTecla(c.tecla)}” ainda não foi ensinada a ${a.nome}.`, 7000);
        }
        vibrar();
        api(`/api/controle/supers/${sup.id}/botoes/${b.id}`, 'POST').then(() => marcar(true)).catch((e) => aviso(e.message, 6000));
      },
      salvar: async (mud) => {
        try {
          const n = await api('/api/controle/supers/' + sup.id, 'PATCH', mud);
          const i = C.sit.supers.findIndex((x) => x.id === n.id); if (i >= 0) C.sit.supers[i] = n;
        } catch (e) { aviso(e.message, 6000); await carregar(); return false; }
        desenhar();
      },
      apagar: async () => {
        if (sup.anexo) {
          try { await api('/api/controle/supers/' + sup.id, 'DELETE'); C.sit.supers = C.sit.supers.filter((x) => x.id !== sup.id); C.montandoExtras = false; desenhar(); } catch (e) { aviso(e.message); }
          return;
        }
        try { await api('/api/controle/supers/' + sup.id, 'DELETE'); C.sit.supers = C.sit.supers.filter((x) => x.id !== sup.id); C.super = null; C.montando = false; pref.set('controle.super', null); C.aba = 'aparelhos'; desenhar(); }
        catch (e) { aviso(e.message); }
      },
    };
  }

  function menuDisposicao(botao) {
    document.querySelector('.ctlMenu')?.remove();
    const escolha = pref.get('controle.layout', null);
    const m = document.createElement('div');
    m.className = 'ctlMenu';
    // infravermelho e super controle têm uma disposição só: aí o menu mostra apenas o visual
    const temDisp = !C.super && !atual()?.ir;
    m.innerHTML = `${temDisp ? `<div class="fraco">Disposição do controle</div>
      <button data-d="" class="${!escolha ? 'on' : ''}">Automática <span class="fraco">(${DISPOSICOES[automatica()]})</span></button>
      ${Object.entries(DISPOSICOES).map(([k, n]) => `<button data-d="${k}" class="${escolha === k ? 'on' : ''}">${n}</button>`).join('')}` : ''}
      <div class="fraco">Visual dos botões</div>
      ${Object.entries(Vidro.VISUAIS).map(([k, n]) => `<button data-v="${k}" class="${Vidro.atual() === k ? 'on' : ''}">${n}</button>`).join('')}`;
    C.el.appendChild(m);
    const r = botao.getBoundingClientRect(), base = C.el.getBoundingClientRect();
    m.style.top = (r.bottom - base.top + C.el.scrollTop + 4) + 'px';
    m.style.left = Math.max(6, Math.min(r.left - base.left, C.el.clientWidth - 200)) + 'px';
    const sair = (e) => { if (!m.contains(e.target)) { m.remove(); document.removeEventListener('pointerdown', sair, true); } };
    setTimeout(() => document.addEventListener('pointerdown', sair, true));
    // o visual muda na hora e o menu continua aberto, para comparar
    m.querySelectorAll('[data-v]').forEach((b) => b.onclick = () => { Vidro.aplicar(b.dataset.v); m.querySelectorAll('[data-v]').forEach((x) => x.classList.toggle('on', x === b)); });
    m.querySelectorAll('[data-d]').forEach((b) => b.onclick = () => {
      pref.set('controle.layout', b.dataset.d || null);
      m.remove(); document.removeEventListener('pointerdown', sair, true);
      desenhar();
    });
  }

  function telaLigar() {
    return `<div class="ctlLigar">
      <h3>Ligar ao Calivix</h3>
      <p class="fraco">O controle remoto usa o Calivix do seu servidor, que já conhece as suas TVs. Digite a senha do Calivix uma vez: a ligação vale para todos os aparelhos do Calivix.</p>
      <label class="campo"><span>Senha do Calivix</span><input type="password" id="ctlSenha" autocomplete="off"></label>
      <details><summary class="fraco">Endereço do Calivix</summary><input id="ctlUrl" value="${h(C.sit.endereco || '')}"></details>
      <div class="erro" id="ctlErro"></div>
      <button class="b p" id="ctlLigar">Ligar</button></div>`;
  }
  function ligarTelaLigar() {
    const el = C.el;
    const ir = async () => {
      const b = el.querySelector('#ctlLigar'); b.disabled = true;
      try { C.sit = await api('/api/controle/ligar', 'POST', { senha: el.querySelector('#ctlSenha').value, url: el.querySelector('#ctlUrl').value }); escolher(); desenhar(); }
      catch (e) { el.querySelector('#ctlErro').textContent = e.message; b.disabled = false; }
    };
    el.querySelector('#ctlLigar').onclick = ir;
    el.querySelector('#ctlSenha').onkeydown = (e) => { if (e.key === 'Enter') ir(); };
    el.querySelector('#ctlSenha').focus();
  }

  const situacao = (a) => {
    if (!a) return '';
    if (a.ir) { const n = (a.aprendidas || []).length; return [a.conectado ? 'Emissor conectado' : 'Infravermelho', n ? `${n} ${n === 1 ? 'tecla ensinada' : 'teclas ensinadas'}` : 'nenhuma tecla ensinada'].join(' · '); }
    if ((a.metodo === 'v2' || a.apple) && !a.pareadoEm) return 'Não pareado';
    const e = a.estado || {};
    const p = [];
    if (e.ligada === false) p.push('Em espera'); else if (a.conectado) p.push('Conectado');
    if (e.volume != null) p.push(e.mudo ? 'Mudo' : `Volume ${e.volume}${e.volumeMax ? '/' + e.volumeMax : ''}`);
    if (a.metodo === 'adb') p.push('pelo ADB');
    return p.join(' · ') || 'Pronto';
  };
  function desenharEstado() {
    const s = C?.el.querySelector('.ctlSit');
    if (s && !s.dataset.erro) { s.textContent = situacao(atual()); s.classList.remove('ruim'); }
  }

  const btn = (tecla, icone, rotulo, extra = '') => `<button class="ctlB ${extra}" data-t="${tecla}" aria-label="${h(rotulo)}" title="${h(rotulo)}">${icone ? ic(icone) : h(rotulo)}</button>`;
  const dpad = () => `<div class="ctlDpad">${btn('UP', 'up', 'Cima', 'cima')}${btn('LEFT', 'left', 'Esquerda', 'esq')}<button class="ctlB ok" data-t="OK" aria-label="OK" title="OK">OK</button>${btn('RIGHT', 'right', 'Direita', 'dir')}${btn('DOWN', 'down', 'Baixo', 'baixo')}</div>`;
  const tx = (tecla, texto, rotulo) => `<button class="ctlB" data-t="${tecla}" aria-label="${h(rotulo)}" title="${h(rotulo)}">${texto}</button>`;
  // Botão Mouse (Botões e Videogame): liga o mouse do aparelho sobre a imagem da TV
  const botaoMouse = (a) => (a.mouse ? `<button class="ctlB ctlRatoB ${(SISTEMA === 'computador' ? imagemLigada() : mouseLigado()) ? 'on' : ''}" data-rato aria-label="Mouse" title="Mouse: o mouse ou o trackpad deste aparelho sobre a imagem vira a seta do mouse na TV (clique, botão direito e rolagem)">${ic('seta')}<span>Mouse</span></button>` : '');
  const botaoTeclado = (a, sozinho) => (a.texto ? `<button class="ctlB ctlTeclar ${C.digitando ? 'on' : ''}" data-digitar aria-label="Teclado" title="Teclado: digitar nos campos de texto da TV">${ic('teclado')}${sozinho ? '' : ''}</button>` : '');
  // Os atalhos quebram em linhas; com muitos (a Apple TV manda todos os instalados), só os primeiros, e o resto a um toque
  const APPS_A_MOSTRA = 8;
  const listaApps = (a) => {
    const l = a.apps || [], sobra = l.length > APPS_A_MOSTRA + 1 ? l.length - APPS_A_MOSTRA : 0;
    const b = (x) => `<button class="ctlApp" data-app="${h(x.pacote)}">${h(x.nome)}</button>`;
    return l.length ? `<div class="ctlApps">${(sobra && !C.maisApps ? l.slice(0, APPS_A_MOSTRA) : l).map(b).join('')}${sobra ? `<button class="ctlApp ctlMaisApps" data-mais-apps aria-expanded="${!!C.maisApps}">${C.maisApps ? 'Mostrar menos' : `Mais ${sobra} apps`}</button>` : ''}</div>` : '';
  };
  const DICA = '<p class="fraco ctlDica">Teclado (com Ativado): setas, Enter (OK), Tab (voltar), Backspace (apagar), Home (início) e as letras vão para a TV. Com Option/Alt: H início, M mudo, ↑ ↓ volume, espaço play/pausa, B voltar, N menu.</p>';
  function telaControle(lados) {
    const a = atual();
    if (a.apple) return telaApple(a);
    const outros = visiveis(C.sit).length > 1;
    const cabeca = `<div class="ctlAparelho">
        <button class="ctlNome" data-trocar ${outros ? '' : 'disabled'}><b>${h(a.nome)}</b>${outros ? ' <span class="fraco">▾</span>' : ''}</button>
        <div class="ctlSit fraco">${h(situacao(a))}</div>
        ${botaoTeclado(a)}
        ${btn('POWER', 'power', 'Liga/desliga', 'ctlPower')}
      </div>
      <div class="ctlTexto" ${C.digitando ? '' : 'hidden'}><input id="ctlTexto" placeholder="Digite: o texto vai para a TV" autocomplete="off" autocorrect="off" autocapitalize="none" spellcheck="false" enterkeyhint="send"></div>`;
    const d = disposicao();
    if (d === 'classico') return cabeca + `<div class="ctlP1">
        <div class="ctlP1Dpad">${dpad()}</div>
        <div class="ctlGrade">
          ${btn('BACK', 'back', 'Voltar')}${btn('HOME', 'home', 'Início')}${btn('MENU', 'menu', 'Menu')}
          ${btn('VOL_DOWN', 'volDown', 'Volume −')}${btn('MUTE', 'mute', 'Mudo')}${btn('VOL_UP', 'volUp', 'Volume +')}
          ${tx('CH_DOWN', 'CH−', 'Canal −')}${btn('PLAY_PAUSE', 'play', 'Play/pausa')}${tx('CH_UP', 'CH+', 'Canal +')}
          ${btn('REWIND', 'rew', 'Voltar o vídeo')}${btn('INPUT', 'input', 'Entrada (HDMI)')}${btn('FORWARD', 'ff', 'Avançar o vídeo')}
          ${btn('SETTINGS', 'settings', 'Configurações', a.mouse ? '' : 'largo3')}${a.mouse ? botaoMouse(a).replace('ctlRatoB', 'ctlRatoB largo2') : ''}
        </div></div>${listaApps(a)}${DICA}`;
    if (d === 'jogo' && lados) return `<div class="ctlLadoE"><!--topo-->
        <div class="ctlP3Dpad">${dpad()}</div>
        <div class="ctlTrio">${btn('BACK', 'back', 'Voltar')}${btn('HOME', 'home', 'Início')}${btn('MENU', 'menu', 'Menu')}</div>
      </div>
      <div class="ctlLadoD">${cabeca}
        <div class="ctlGrade">
          ${btn('VOL_UP', 'volUp', 'Volume +')}${tx('CH_UP', 'CH+', 'Canal +')}${btn('PLAY_PAUSE', 'play', 'Play/pausa')}
          ${btn('MUTE', 'mute', 'Mudo')}${btn('REWIND', 'rew', 'Voltar o vídeo')}${btn('FORWARD', 'ff', 'Avançar o vídeo')}
          ${btn('VOL_DOWN', 'volDown', 'Volume −')}${tx('CH_DOWN', 'CH−', 'Canal −')}${btn('INPUT', 'input', 'Entrada (HDMI)')}
          ${btn('SETTINGS', 'settings', 'Configurações', a.mouse ? '' : 'largo3')}${a.mouse ? botaoMouse(a).replace('ctlRatoB', 'ctlRatoB largo2') : ''}
        </div>${listaApps(a)}</div>`;
    if (d === 'jogo') return cabeca + `<div class="ctlP3">
        <div class="ctlCol">${btn('BACK', 'back', 'Voltar')}${btn('HOME', 'home', 'Início')}${btn('MENU', 'menu', 'Menu')}</div>
        <div class="ctlP3Dpad">${dpad()}</div>
        <div class="ctlCol">${btn('VOL_UP', 'volUp', 'Volume +')}${btn('MUTE', 'mute', 'Mudo')}${btn('VOL_DOWN', 'volDown', 'Volume −')}</div>
      </div>
      <div class="ctlLinhaB">${tx('CH_DOWN', 'CH−', 'Canal −')}${tx('CH_UP', 'CH+', 'Canal +')}${btn('REWIND', 'rew', 'Voltar o vídeo')}${btn('PLAY_PAUSE', 'play', 'Play/pausa')}${btn('FORWARD', 'ff', 'Avançar o vídeo')}</div>
      <div class="ctlLinhaB">${btn('INPUT', 'input', 'Entrada (HDMI)')}${btn('SETTINGS', 'settings', 'Configurações')}${botaoMouse(a)}</div>
      ${listaApps(a)}${DICA}`;
    // Toque
    const mouse = mouseLigado();
    return cabeca + `<div class="ctlMeio">
        <div class="ctlToque ${mouse ? 'mouse' : ''}" data-toque>
          ${a.mouse ? `<div class="ctlModo"><button class="${mouse ? '' : 'on'}" data-modo="setas">${ic('toque')}Setas</button><button class="${mouse ? 'on' : ''}" data-modo="mouse">${ic('seta')}Mouse</button></div>` : ''}
          <div class="ctlToqueDica">${mouse ? 'Deslize: move a seta<br>Toque: clique · dois dedos: rolar<br>Segure e arraste: arrastar' : 'Deslize: move a seleção<br>Toque: OK'}</div>
        </div>
        <div class="ctlVol">${btn('VOL_UP', 'volUp', 'Volume +')}${btn('MUTE', 'mute', 'Mudo')}${btn('VOL_DOWN', 'volDown', 'Volume −')}</div>
        <div class="ctlNav">${btn('BACK', 'back', 'Voltar')}${btn('HOME', 'home', 'Início')}${btn('MENU', 'menu', 'Menu')}${btn('PLAY_PAUSE', 'play', 'Play/pausa')}</div>
      </div>
      <div class="ctlMais">${btn('REWIND', 'rew', 'Voltar o vídeo')}${btn('FORWARD', 'ff', 'Avançar o vídeo')}${tx('CH_DOWN', 'CH−', 'Canal −')}${tx('CH_UP', 'CH+', 'Canal +')}${btn('INPUT', 'input', 'Entrada (HDMI)')}${btn('SETTINGS', 'settings', 'Configurações')}</div>
      ${listaApps(a)}${DICA}`;
  }

  // ---------- Apple TV ----------
  // A cara do Siri Remote: em cima a superfície (deslizar = setas, toque = OK) ou, na disposição Botões ou Videogame, o
  // anel de setas; embaixo as duas colunas do controle original e, depois, o que ele faz com gestos (apps abertos, Central de Controle).
  function telaApple(a) {
    const outros = visiveis(C.sit).length > 1, toque = disposicao() === 'toque';
    return `<div class="ctlAparelho">
        <button class="ctlNome" data-trocar ${outros ? '' : 'disabled'}><b>${h(a.nome)}</b>${outros ? ' <span class="fraco">▾</span>' : ''}</button>
        <div class="ctlSit fraco">${h(situacao(a))}</div>
        ${botaoTeclado(a)}
        ${btn('POWER', 'power', 'Ligar ou pôr em repouso', 'ctlPower')}
      </div>
      <div class="ctlTexto" ${C.digitando ? '' : 'hidden'}><input id="ctlTexto" placeholder="Digite: o texto vai para o campo aberto na Apple TV" autocomplete="off" autocorrect="off" autocapitalize="none" spellcheck="false" enterkeyhint="send"></div>
      <div class="ctlApple">
        ${toque ? '<div class="ctlToque" data-toque><div class="ctlToqueDica">Deslize: move a seleção<br>Toque: OK</div></div>' : `<div class="ctlAppleAnel">${dpad()}</div>`}
        <div class="ctlAppleCol">
          ${btn('BACK', 'left', 'Voltar')}${btn('HOME', 'tv', 'Início')}
          ${btn('PLAY_PAUSE', 'play', 'Tocar/pausar')}${btn('VOL_UP', 'volUp', 'Volume +')}
          ${btn('APPS', 'apps', 'Apps abertos')}${btn('VOL_DOWN', 'volDown', 'Volume −')}
        </div>
      </div>
      <div class="ctlLinhaB">${btn('PREV', 'ant', 'Anterior')}${btn('REWIND', 'rew', 'Voltar 10 segundos')}${btn('FORWARD', 'ff', 'Avançar 10 segundos')}${btn('NEXT', 'prox', 'Próximo')}${btn('CONTROL_CENTER', 'central', 'Central de Controle')}</div>
      ${listaApps(a)}
      <p class="fraco ctlDica">Teclado (com Ativado): setas, Enter (OK), Tab (voltar) e Home (início). As letras vão para o campo de texto aberto na Apple TV. Com Option/Alt: H início, ↑ ↓ volume, espaço tocar/pausar.</p>`;
  }

  // ---------- receptor por infravermelho (Broadlink) ----------
  // Os botões de um controle de receptor de TV a cabo. Cada tecla é ensinada uma vez: com "Ensinar teclas" ligado,
  // toca-se no botão daqui e aperta-se a mesma tecla no controle original, apontado para o Broadlink.
  // As que ainda não foram ensinadas aparecem tracejadas. Sem nenhuma ensinada, abre já no modo de ensinar.
  function telaReceptor(a) {
    const ap = new Set(a.aprendidas || []);
    if (C.ensinando === undefined) C.ensinando = !ap.size;
    const marca = (t) => (ap.has(t) ? '' : ' falta') + (C.aprendendo === t ? ' aprendendo' : '');
    // 2.0.47: um botão pode ter nome ou ícone próprio (Editar); o ícone vale mais que o nome
    const rot = a.rotulos || {};
    const dentro = (t, padrao) => (rot[t]?.icone && ICONES[rot[t].icone] ? ic(rot[t].icone) : rot[t]?.texto ? h(rot[t].texto) : padrao);
    const tecla = (t, conteudo, rotulo, extra) => { const r = rot[t]?.texto || rotulo;
      return `<button class="ctlB ${extra}${marca(t)}${rot[t] ? ' editado' : ''}" data-t="${t}" aria-label="${h(r)}" title="${h(r)}">${dentro(t, conteudo)}</button>`; };
    const b = (t, icone, rotulo, extra = '') => tecla(t, icone ? ic(icone) : h(rotulo), rotulo, extra);
    const x = (t, texto, rotulo, extra = '') => tecla(t, texto, rotulo, extra);
    const outros = visiveis(C.sit).length > 1;
    const rotuloAprendendo = C.aprendendo && (ROTULOS_IR[C.aprendendo] || C.aprendendo);
    const prontos = a.codigosProntos && !C.aprendendo ? `<button class="ctlB ctlEnsinarB ctlProntosB" data-prontos>Usar os códigos da ${h(a.codigosProntos)} nas teclas que faltam</button>` : '';
    const dica = C.ensinando ? `<div class="ctlEnsino">
        ${C.aprendendo ? `<b>Aperte agora a tecla “${h(rotuloAprendendo)}” no controle original</b>, apontado para o emissor infravermelho e bem perto dele (até 25 segundos).`
          : 'Toque numa tecla aqui, aponte o controle original para o emissor infravermelho, bem perto, e aperte a mesma tecla nele. As tracejadas ainda não foram ensinadas; tocar numa já ensinada ensina de novo.'}
        ${prontos}
      </div>` : C.editando ? `<div class="ctlEnsino">Toque num botão para trocar o nome ou o ícone, ou para esquecer o que foi ensinado nele.${prontos}</div>` : '';
    const dp = `<div class="ctlDpad">${b('UP', 'up', 'Cima', 'cima')}${b('LEFT', 'left', 'Esquerda', 'esq')}${x('OK', 'OK', 'OK', 'ok')}${b('RIGHT', 'right', 'Direita', 'dir')}${b('DOWN', 'down', 'Baixo', 'baixo')}</div>`;
    return `<div class="ctlAparelho">
        <button class="ctlNome" data-trocar ${outros ? '' : 'disabled'}><b>${h(a.nome)}</b>${outros ? ' <span class="fraco">▾</span>' : ''}</button>
        <div class="ctlSit fraco">${h(situacao(a))}</div>
        <span class="ctlModos">${C.editando ? '' : `<button class="ctlB ctlEnsinarB ${C.ensinando ? 'on' : ''}" data-ensinar title="Ensinar as teclas do controle original">${C.ensinando ? 'Concluir' : 'Ensinar teclas'}</button>`}
        ${C.ensinando ? '' : `<button class="ctlB ctlEnsinarB ${C.editando ? 'on' : ''}" data-editar title="Trocar o nome ou o ícone de um botão, ou esquecer uma tecla ensinada">${C.editando ? 'Concluir' : 'Editar'}</button>`}</span>
        ${b('POWER', 'power', 'Liga/desliga', 'ctlPower')}
      </div>${dica}
      ${a.layout === 'tv-lg' || a.layout === 'tv' ? corpoTvLg(b, x, dp) : `<div class="ctlP1">
        <div class="ctlP1Dpad">${dp}</div>
        <div class="ctlGrade">
          ${b('BACK', 'back', 'Voltar')}${b('MENU', 'menu', 'Menu')}${x('GUIDE', 'Guia', 'Guia de programação')}
          ${b('VOL_DOWN', 'volDown', 'Volume −')}${b('MUTE', 'mute', 'Mudo')}${b('VOL_UP', 'volUp', 'Volume +')}
          ${x('CH_DOWN', 'CH−', 'Canal −')}${x('INFO', 'Info', 'Informações')}${x('CH_UP', 'CH+', 'Canal +')}
        </div></div>
      <div class="ctlGrade ctlNumeros">
        ${[1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => x('NUM_' + n, n, 'Número ' + n)).join('')}
        ${x('LAST', '↺', 'Canal anterior')}${x('NUM_0', '0', 'Número 0')}${x('EXIT', 'Sair', 'Sair')}
      </div>
      <div class="ctlCores">${x('RED', '', 'Vermelho', 'cor vermelho')}${x('GREEN', '', 'Verde', 'cor verde')}${x('YELLOW', '', 'Amarelo', 'cor amarelo')}${x('BLUE', '', 'Azul', 'cor azul')}</div>
      <div class="ctlGrade">${b('REWIND', 'rew', 'Voltar o vídeo')}${b('PLAY_PAUSE', 'play', 'Play/pausa')}${b('FORWARD', 'ff', 'Avançar o vídeo')}</div>`}
      <button class="ctlAtalhosB" data-atalhos title="Teclas do teclado do computador ou do iPad para este controle">⌨︎ Atalhos do teclado</button>`;
  }
  // 2.0.45: o controle da TV LG (OLED CX e as da mesma linha), na ordem do controle original: entradas e números em
  // cima, volume e canais dos lados do Início, setas com Voltar/Ajustes/Sair/Guia, cores, Netflix/Prime e mídia.
  function corpoTvLg(b, x, dp) {
    return `<div class="ctlGrade ctlLgApps">${x('INPUT', 'Entradas', 'Entradas (HDMI)')}${b('SETTINGS', 'settings', 'Configurações')}</div>
      <div class="ctlGrade">
        ${[1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => x('NUM_' + n, n, 'Número ' + n)).join('')}
        ${x('LIST', 'Lista', 'Lista de canais')}${x('NUM_0', '0', 'Número 0')}${x('GUIDE', 'Guia', 'Guia de programação')}
      </div>
      <div class="ctlGrade ctlLgMeio">
        ${b('VOL_UP', 'volUp', 'Volume +')}${b('HOME', 'home', 'Início')}${x('CH_UP', 'CH+', 'Canal +')}
        ${b('VOL_DOWN', 'volDown', 'Volume −')}${b('MUTE', 'mute', 'Mudo')}${x('CH_DOWN', 'CH−', 'Canal −')}
      </div>
      <div class="ctlP1">
        <div class="ctlP1Dpad">${dp}</div>
        <div class="ctlGrade">
          ${b('BACK', 'back', 'Voltar')}${x('EXIT', 'Sair', 'Sair')}
        </div></div>
      <div class="ctlCores">${x('RED', '', 'Vermelho', 'cor vermelho')}${x('GREEN', '', 'Verde', 'cor verde')}${x('YELLOW', '', 'Amarelo', 'cor amarelo')}${x('BLUE', '', 'Azul', 'cor azul')}</div>
      <div class="ctlGrade ctlLgApps">${x('NETFLIX', 'Netflix', 'Netflix', 'ctlNetflix')}${x('PRIME', 'Prime Video', 'Prime Video', 'ctlPrime')}</div>
      <div class="ctlGrade ctlLgMidia">${b('REWIND', 'rew', 'Voltar o vídeo')}${x('PLAY', '▶︎', 'Play')}${x('PAUSE', '❚❚', 'Pausa')}${x('STOP', '■', 'Parar')}${b('FORWARD', 'ff', 'Avançar o vídeo')}</div>`;
  }
  // Ajuda dos atalhos do teclado físico para o infravermelho (o mesmo mapa de TECLAS_IR_FISICAS; também no Remote do iPad)
  const AJUDA_ATALHOS_IR = [['Setas, Enter', 'Setas, OK'], ['Tab ou Apagar', 'Voltar'], ['0 a 9', 'Números'], ['] e [ (ou Page Up e Page Down)', 'Canal + e −'],
    ['+ ou =, − e M', 'Volume +, Volume − e Mudo'], ['G', 'Guia'], ['I', 'Info'], ['N', 'Menu'], ['S ou X', 'Sair'], ['L', 'Canal anterior'], ['P', 'Liga/desliga'],
    ['Espaço', 'Tocar/pausar'], [', e .', 'Voltar e avançar o vídeo'], ['R, V, A e Z (ou F1 a F4)', 'Vermelho, Verde, Amarelo e Azul']];
  function mostrarAtalhos() {
    if (!C) return;
    C.el.querySelector('.ctlAtalhos')?.remove();
    const d = document.createElement('div');
    d.className = 'ctlAtalhos';
    d.innerHTML = `<div class="ctlAtalhosCx"><div class="ctlAtalhosTopo"><b>Atalhos do teclado</b><button class="icone" data-x aria-label="Fechar">${ic('fechar')}</button></div>
      <p class="fraco">Com o botão <b>Ativado</b> ligado, estas teclas do teclado do computador ou do iPad vão para o aparelho infravermelho, mesmo com o controle fechado.</p>
      <table>${AJUDA_ATALHOS_IR.map(([k, v]) => `<tr><td><kbd>${h(k)}</kbd></td><td>${h(v)}</td></tr>`).join('')}</table></div>`;
    d.onclick = (e) => { if (e.target === d || e.target.closest('[data-x]')) d.remove(); };
    C.el.appendChild(d);
  }
  // 2.0.45: modelos de controle de um aparelho infravermelho (os botões que aparecem)
  const MODELOS_IR = [['receptor', 'Receptor de TV a cabo'], ['tv-lg', 'TV LG (OLED, NanoCell, UHD)'], ['tv', 'TV de outra marca']];
  const ROTULOS_IR = { UP: 'Cima', DOWN: 'Baixo', LEFT: 'Esquerda', RIGHT: 'Direita', OK: 'OK', POWER: 'Liga/desliga', BACK: 'Voltar', MENU: 'Menu',
    GUIDE: 'Guia', VOL_DOWN: 'Volume −', VOL_UP: 'Volume +', MUTE: 'Mudo', CH_DOWN: 'Canal −', CH_UP: 'Canal +', INFO: 'Info', LAST: 'Canal anterior',
    EXIT: 'Sair', HOME: 'Início', SETTINGS: 'Configurações', INPUT: 'Entradas', LIST: 'Lista de canais', NETFLIX: 'Netflix', PRIME: 'Prime Video',
    PLAY: 'Play', PAUSE: 'Pausa', STOP: 'Parar', RED: 'Vermelho', GREEN: 'Verde', YELLOW: 'Amarelo', BLUE: 'Azul', REWIND: 'Voltar o vídeo', PLAY_PAUSE: 'Play/pausa', FORWARD: 'Avançar o vídeo',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  function trocarAparelho(n) {
    const i = C?.sit.aparelhos.findIndex((x) => x.id === n.id);
    if (i >= 0) C.sit.aparelhos[i] = n;
  }
  // 2.0.47: códigos prontos do modelo (TV LG) nas teclas sem código, ou numa tecla só (substitui o que foi ensinado)
  async function usarProntos(tecla) {
    const a = atual(); if (!a) return;
    try {
      const n = await api(`/api/controle/${a.id}/codigos-prontos`, 'POST', tecla ? { teclas: [tecla], substituir: true } : {});
      trocarAparelho(n); desenhar();
      aviso(tecla ? (n.colocados ? `Tecla “${ROTULOS_IR[tecla] || tecla}” com o código da ${a.codigosProntos}.` : `A ${a.codigosProntos} não tem código pronto para “${ROTULOS_IR[tecla] || tecla}”: ensine com o controle original.`)
        : n.colocados ? `${n.colocados} ${n.colocados === 1 ? 'tecla recebeu' : 'teclas receberam'} o código da ${a.codigosProntos}.` : 'Todas as teclas já têm código.', 6000);
    } catch (e) { aviso(e.message, 7000); }
  }
  // 2.0.47: editar um botão do controle infravermelho: nome, ícone, esquecer o que foi ensinado, voltar ao padrão
  function editarTecla(t) {
    const a = atual(); if (!a || !C) return;
    const r = (a.rotulos || {})[t] || {}, padrao = ROTULOS_IR[t] || t, ensinada = (a.aprendidas || []).includes(t);
    let icone = r.icone || '';
    C.el.querySelector('.ctlAtalhos')?.remove();
    const d = document.createElement('div');
    d.className = 'ctlAtalhos ctlEditar';
    const grade = () => `<button class="ctlIc ${icone ? '' : 'on'}" data-ic="" title="Sem ícone (mostra o nome)">Aa</button>`
      + ICONES_TECLA.map((n) => `<button class="ctlIc ${icone === n ? 'on' : ''}" data-ic="${n}">${ic(n)}</button>`).join('');
    d.innerHTML = `<div class="ctlAtalhosCx"><div class="ctlAtalhosTopo"><b>Botão “${h(padrao)}”</b><button class="icone" data-x aria-label="Fechar">${ic('fechar')}</button></div>
      <label class="ctlEdRot">Nome<input maxlength="24" value="${h(r.texto || '')}" placeholder="${h(padrao)}"></label>
      <div class="fraco ctlEdDica">Ícone (aparece no lugar do nome)</div>
      <div class="ctlIcones">${grade()}</div>
      <div class="ctlEdAcoes">
        <button class="ctlB ctlEnsinarB on" data-guardar>Guardar</button>
        ${a.rotulos?.[t] ? '<button class="ctlB ctlEnsinarB" data-padrao>Nome e ícone padrão</button>' : ''}
      </div>
      <div class="ctlEdAcoes">
        ${ensinada ? '<button class="ctlB ctlEnsinarB ctlPerigo" data-esquecer>Esquecer o que foi ensinado</button>' : '<span class="fraco">Esta tecla ainda não foi ensinada.</span>'}
        ${a.codigosProntos ? `<button class="ctlB ctlEnsinarB" data-pronto>Usar o código da ${h(a.codigosProntos)}</button>` : ''}
      </div></div>`;
    const fechar = () => d.remove();
    const salvar = async (corpo) => {
      try { trocarAparelho(await api(`/api/controle/${a.id}/rotulos/${t}`, 'PUT', corpo)); fechar(); desenhar(); }
      catch (e) { aviso(e.message, 7000); }
    };
    d.onclick = async (e) => {
      if (e.target === d || e.target.closest('[data-x]')) return fechar();
      const bi = e.target.closest('[data-ic]');
      if (bi) { icone = bi.dataset.ic; d.querySelectorAll('[data-ic]').forEach((x) => x.classList.toggle('on', x.dataset.ic === icone)); return; }
      if (e.target.closest('[data-guardar]')) return salvar({ texto: d.querySelector('input').value, icone });
      if (e.target.closest('[data-padrao]')) return salvar({});
      if (e.target.closest('[data-pronto]')) { fechar(); return usarProntos(t); }
      if (e.target.closest('[data-esquecer]')) {
        try { trocarAparelho(await api(`/api/controle/${a.id}/teclas/${t}`, 'DELETE')); fechar(); desenhar(); aviso(`Tecla “${padrao}” esquecida: ensine de novo quando quiser.`, 6000); }
        catch (er) { aviso(er.message, 7000); }
      }
    };
    d.querySelector('input').addEventListener('keydown', (e) => { if (e.key === 'Enter') salvar({ texto: e.target.value, icone }); });
    C.el.appendChild(d);
  }
  async function ensinar(t) {
    const a = atual(); if (!a) return;
    C.aprendendo = t; desenhar();
    try {
      const n = await api(`/api/controle/${a.id}/aprender`, 'POST', { tecla: t });
      const i = C?.sit.aparelhos.findIndex((x) => x.id === n.id);
      if (i >= 0) C.sit.aparelhos[i] = n;
      aviso(`Tecla “${ROTULOS_IR[t] || t}” ensinada.`);
    } catch (e) { if (!/Cancelado/.test(e.message)) aviso(e.message, 7000); }
    finally { if (C?.aprendendo === t) { C.aprendendo = null; desenhar(); } }
  }

  // ---------- superfície de toque ----------
  // Setas: cada trecho deslizado vira uma seta (na direção que mais andou); um toque é o OK.
  // Mouse: a seta do mouse na TV acompanha o dedo; toque = clique, dois dedos = rolar, segurar e arrastar = arrastar.
  const modoToque = () => pref.get('controle.toque', 'setas');
  const mouseLigado = () => !!atual()?.mouse && modoToque() === 'mouse';
  // 2.0.54: o mouse sobre a imagem da TV vale sempre, com o painel aberto ou fechado (o botão Mouse desliga)
  const imagemLigada = () => pref.get('controle.mouseImagem', true);
  function alternarImagem() {
    if (SISTEMA !== 'computador') return trocarModo(mouseLigado() ? 'setas' : 'mouse');
    const on = !imagemLigada();
    pref.set('controle.mouseImagem', on);
    if (!on && modoToque() === 'mouse') { pref.set('controle.toque', 'setas'); rato({ fim: true }); }
    desenhar();
    aviso(on ? 'Mouse ligado: o clique na imagem vale na tela da TV, com o controle aberto ou fechado. O botão direito é o Voltar.' : 'Mouse na imagem da TV desligado.', 5000);
  }
  function trocarModo(modo) {
    const era = modoToque();
    if (era === modo) return;
    pref.set('controle.toque', modo);
    if (era === 'mouse') rato({ fim: true }); // a seta some da TV
    desenhar();
    if (modo === 'mouse' && SISTEMA === 'computador' || modo === 'mouse' && tecladoFisico) aviso('Mouse ligado: clique na imagem da TV e o clique vira um toque na tela dela. Arrastar, rolar e o botão direito (Voltar) também vão para a TV.', 6000);
  }
  const PASSO = 34; // px de deslize por seta
  // Mouse: os movimentos se juntam enquanto o pedido anterior está a caminho (um por vez para a TV).
  const R = { dx: 0, dy: 0, x: null, y: null, zerar: false, roda: 0, botoes: [], fim: false, indo: false, alvo: null };
  function rato(p, a = atual()) {
    if (!a) return;
    if (R.alvo && R.alvo !== a.id) { R.dx = R.dy = R.roda = 0; R.x = R.y = null; R.botoes = []; }
    R.alvo = a.id;
    if (p.x != null) { R.x = p.x; R.y = p.y; R.dx = R.dy = 0; } // posição absoluta: vale a mais nova
    if (p.zerar) R.zerar = true;
    R.dx += p.dx || 0; R.dy += p.dy || 0; R.roda += p.roda || 0;
    if (p.botao) R.botoes.push(p.botao);
    if (p.fim) R.fim = true;
    R.seta = !p.fim; // a seta do Android está na tela da TV
    soltarRato();
  }
  async function soltarRato() {
    if (R.indo) return;
    R.indo = true;
    try {
      while (Math.round(R.dx) || Math.round(R.dy) || R.x != null || R.zerar || R.roda || R.botoes.length || R.fim) {
        const corpo = { dx: Math.round(R.dx), dy: Math.round(R.dy), roda: Math.round(R.roda), botao: R.botoes.shift() };
        if (R.x != null) { corpo.x = +R.x.toFixed(5); corpo.y = +R.y.toFixed(5); R.x = R.y = null; }
        if (R.zerar) { corpo.zerar = true; R.zerar = false; }
        if (R.fim && !R.botoes.length) { corpo.fim = true; R.fim = false; }
        R.dx -= corpo.dx; R.dy -= corpo.dy; R.roda -= corpo.roda;
        try { await api(`/api/controle/${R.alvo}/mouse`, 'POST', corpo); marcar(true); }
        catch (e) { marcar(false, e.message); R.dx = R.dy = R.roda = 0; R.x = R.y = null; R.zerar = false; R.botoes = []; R.fim = false; }
      }
    } finally { R.indo = false; }
  }
  function ligarToque(area) {
    const dedos = new Map(); // pointerId -> { x, y }
    let g = null; // gesto: { x0, y0, ax, ay, t0, andou, rolou, segurando, timer }
    const mouse = () => area.classList.contains('mouse');
    area.addEventListener('pointerdown', (e) => {
      if (e.target.closest('.ctlModo')) return;
      e.preventDefault(); try { area.setPointerCapture?.(e.pointerId); } catch {}
      dedos.set(e.pointerId, { x: e.clientX, y: e.clientY });
      area.classList.add('apertado');
      if (dedos.size > 1) { if (g) { clearTimeout(g.timer); g.rolou = true; } return; }
      g = { x0: e.clientX, y0: e.clientY, ax: e.clientX, ay: e.clientY, t0: performance.now(), andou: false, rolou: false, segurando: false, tq: performance.now() };
      if (mouse()) g.timer = setTimeout(() => { if (g && !g.andou && !g.rolou) { g.segurando = true; vibrar(); rato({ botao: 'apertar' }); } }, 450);
    });
    area.addEventListener('pointermove', (e) => {
      const d = dedos.get(e.pointerId);
      if (!d || !g) return;
      const mx = e.clientX - d.x, my = e.clientY - d.y;
      d.x = e.clientX; d.y = e.clientY;
      if (dedos.size > 1) { // dois dedos: rolar (as duas formas: setas para cima/baixo ou roda do mouse)
        g.rolou = true;
        g.rola = (g.rola || 0) + my / dedos.size;
        while (Math.abs(g.rola) >= 24) {
          const s = Math.sign(g.rola); g.rola -= s * 24;
          if (mouse()) rato({ roda: s }); else enviar(s > 0 ? 'UP' : 'DOWN');
        }
        return;
      }
      if (Math.hypot(e.clientX - g.x0, e.clientY - g.y0) > 8) { g.andou = true; clearTimeout(g.timer); }
      if (mouse()) {
        // aceleração: devagar = preciso; rápido = atravessa a tela
        const agora = performance.now(), dt = Math.max(1, agora - g.tq); g.tq = agora;
        const ganho = 1.6 + Math.min(4, (Math.hypot(mx, my) / dt) * 2.2);
        rato({ dx: mx * ganho, dy: my * ganho });
        return;
      }
      const dx = e.clientX - g.ax, dy = e.clientY - g.ay;
      if (Math.max(Math.abs(dx), Math.abs(dy)) < PASSO) return;
      if (Math.abs(dx) >= Math.abs(dy)) { enviar(dx > 0 ? 'RIGHT' : 'LEFT'); g.ax += Math.sign(dx) * PASSO; g.ay = e.clientY; }
      else { enviar(dy > 0 ? 'DOWN' : 'UP'); g.ay += Math.sign(dy) * PASSO; g.ax = e.clientX; }
    });
    const fim = (e) => {
      if (!dedos.delete(e.pointerId)) return;
      if (dedos.size) return;
      area.classList.remove('apertado');
      if (!g) return;
      clearTimeout(g.timer);
      const toque = !g.andou && !g.rolou && performance.now() - g.t0 < 450;
      if (mouse()) { if (g.segurando) rato({ botao: 'soltar' }); else if (toque) rato({ botao: 'clique' }); }
      else if (toque) enviar('OK');
      g = null;
    };
    ['pointerup', 'pointercancel'].forEach((ev) => area.addEventListener(ev, fim));
    area.addEventListener('contextmenu', (e) => e.preventDefault());
  }

  // ---------- mouse do aparelho sobre a imagem da TV ----------
  // Uma camada transparente cobre a imagem: a única seta é a deste aparelho (a do Android some), e o clique vale no
  // mesmo ponto da tela da TV. Botão direito, arrastar e a rolagem vão junto. 2.0.54: existe sempre que uma
  // transmissão está aberta, com o painel do controle aberto ou fechado. O dedo (sem mouse) só clica na TV com o modo
  // Mouse do painel; fora dele, mostra os botões, como sempre.
  const SETA = "url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='24' height='24'%3E%3Cpath d='M2 1.5v17.2l4.4-4.1 2.9 6.6 2.9-1.3-2.8-6.4h6.1z' fill='%23fff' stroke='%23000' stroke-width='1.4' stroke-linejoin='round'/%3E%3C/svg%3E\") 2 1, default";
  let cam = null; // { el, video, ... }
  function tirarCamada() { if (cam) { cam.parar(); cam = null; } }
  function camada() {
    const painel = C, player = C?.player || T.player;
    const a = C?.sit ? (C.sit.ligado && !C.super ? atual() : null) : T.placa && !conhecido(T.sit, T.placa, T.fonte) ? null : alvoJa();
    const video = player && a?.mouse && SISTEMA !== 'box' && (imagemLigada() || mouseLigado()) ? player.querySelector(':scope > video') : null;
    if (!video) return tirarCamada();
    if (cam && cam.video === video && cam.alvo === a.id && cam.painel === painel) return;
    tirarCamada();
    const el = document.createElement('div');
    el.className = 'ctlCamada';
    el.style.cursor = SETA;
    video.after(el); // logo acima da imagem: a barra do player e o painel ficam por cima
    const alvo = a.id;
    // a parte da tela onde a imagem aparece (a caixa do vídeo, tirando o que o painel cobre)
    function posicionar() {
      const p = player.getBoundingClientRect(), r = video.getBoundingClientRect();
      let x1 = Math.max(r.left, p.left), x2 = Math.min(r.right, p.right), y1 = Math.max(r.top, p.top), y2 = Math.min(r.bottom, p.bottom);
      const pn = !C || C.el.classList.contains('lados') ? null : C.el.getBoundingClientRect();
      if (pn && pn.width && pn.height) { if (pn.top > p.top + 1) y2 = Math.min(y2, pn.top); else x2 = Math.min(x2, pn.left); }
      Object.assign(el.style, { left: x1 - p.left + 'px', top: y1 - p.top + 'px', width: Math.max(0, x2 - x1) + 'px', height: Math.max(0, y2 - y1) + 'px' });
    }
    // onde a imagem da TV está na tela (ela pode estar encaixada com faixas pretas ou recortada)
    function quadro() {
      const r = video.getBoundingClientRect(), vw = video.videoWidth, vh = video.videoHeight;
      let L = r.left, T0 = r.top, W = r.width, H = r.height;
      if (vw && vh && getComputedStyle(video).objectFit === 'contain') {
        const s = Math.min(r.width / vw, r.height / vh);
        W = vw * s; H = vh * s; L += (r.width - W) / 2; T0 += (r.height - H) / 2;
      }
      return { L, T0, W, H };
    }
    // ponto da tela → fração da imagem; fora dela (faixas pretas), encosta na borda
    function fracao(e) {
      const { L, T0, W, H } = quadro();
      if (!W || !H) return null;
      return { x: Math.max(0, Math.min(1, (e.clientX - L) / W)), y: Math.max(0, Math.min(1, (e.clientY - T0) / H)) };
    }
    const naImagem = (e) => { const { L, T0, W, H } = quadro(); return e.clientX >= L && e.clientX <= L + W && e.clientY >= T0 && e.clientY <= T0 + H; };
    // Os botões do vídeo aparecem quando o mouse mexe; se não há faixa preta para eles, só com o mouse encostado em
    // cima ou embaixo, para não cobrirem o que se quer clicar na TV.
    const acorda = (e) => { const p = player.getBoundingClientRect(), { T0 } = quadro(); return T0 - p.top >= 72 || e.clientY < p.top + 16 || e.clientY > p.bottom - 16; };
    // o dedo só é da TV no modo Mouse do painel
    const dedoPassa = (e) => e.pointerType === 'touch' && !mouseLigado();
    let passou = false; // o último toque ficou para o player
    // 2.0.27: sobre a imagem, o clique (ou o dedo) vira toque na tela da TV, sem a seta do Android: quem mostra onde
    // vai o toque é a seta de quem controla. Botão direito = Voltar; roda = arrasto na tela.
    let rodaAcum = 0, dedo = null;
    const fila = [];
    let indo = false;
    function tocar(tipo, e, roda = 0) {
      const f = fracao(e); if (!f) return;
      const ult = fila[fila.length - 1];
      if (tipo === 'mover' && ult?.tocar === 'mover') fila.pop(); // só vale a posição mais nova
      if (tipo === 'rolar' && ult?.tocar === 'rolar') { fila.pop(); roda += ult.roda; }
      fila.push({ tocar: tipo, x: +f.x.toFixed(5), y: +f.y.toFixed(5), ...(roda ? { roda: Math.max(-3, Math.min(3, roda)) } : {}) });
      if (indo) return;
      indo = true;
      (async () => {
        try {
          while (fila.length) {
            try { await api(`/api/controle/${alvo}/mouse`, 'POST', fila.shift()); marcar(true); }
            catch (err) { marcar(false, err.message); fila.length = 0; }
          }
        } finally { indo = false; }
      })();
    }
    const parar = (e) => { e.stopPropagation(); };
    const semSeta = () => { if (R.seta) rato({ fim: true }, { id: R.alvo }); }; // só vale a seta deste aparelho
    const onMove = (e) => { if (dedoPassa(e)) return; semSeta(); if (dedo !== null || !acorda(e)) parar(e); if (dedo === e.pointerId) tocar('mover', e); };
    const onDown = (e) => {
      passou = dedoPassa(e);
      if (passou) return;
      parar(e); e.preventDefault(); semSeta();
      if (dedo !== null) return;
      if ((e.pointerType === 'mouse' || e.pointerType === 'pen') && e.button === 2) { enviar('BACK', null, a); return; }
      if (e.button !== 0 || !naImagem(e)) return;
      try { el.setPointerCapture(e.pointerId); } catch {}
      dedo = e.pointerId;
      tocar('baixo', e);
      if (e.pointerType === 'touch') vibrar();
    };
    const onUp = (e) => { if (passou) return; parar(e); if (dedo !== e.pointerId) return; dedo = null; tocar('cima', e); };
    const onWheel = (e) => {
      e.preventDefault(); e.stopPropagation();
      rodaAcum += e.deltaMode === 1 ? e.deltaY * 16 : e.deltaMode === 2 ? e.deltaY * 400 : e.deltaY;
      const n = Math.trunc(rodaAcum / 50);
      if (n) { rodaAcum -= n * 50; tocar('rolar', e, -n); }
    };
    el.addEventListener('pointermove', onMove);
    el.addEventListener('pointerdown', onDown);
    el.addEventListener('pointerup', onUp);
    el.addEventListener('pointercancel', (e) => { parar(e); if (dedo === e.pointerId) { dedo = null; tocar('cima', e); } });
    el.addEventListener('wheel', onWheel, { passive: false });
    ['mousemove', 'click', 'dblclick', 'touchstart'].forEach((ev) => el.addEventListener(ev, (e) => { if (!passou) parar(e); }, { passive: true }));
    el.addEventListener('contextmenu', (e) => { e.preventDefault(); e.stopPropagation(); });
    const obs = typeof ResizeObserver === 'function' ? new ResizeObserver(() => requestAnimationFrame(posicionar)) : null;
    obs?.observe(video); obs?.observe(player); if (C) obs?.observe(C.el);
    const tPos = setInterval(posicionar, 1000); // o recorte das faixas mexe no vídeo sem mudar a caixa às vezes
    window.addEventListener('resize', posicionar);
    posicionar();
    cam = { el, video, alvo, painel, parar() { obs?.disconnect(); clearInterval(tPos); window.removeEventListener('resize', posicionar); el.remove(); } };
  }

  function ligarControle() {
    const el = C.el;
    el.querySelectorAll('[data-t]').forEach((b) => {
      const t = b.dataset.t;
      let rep = null, primeiro = null;
      const parar = () => { clearTimeout(primeiro); clearInterval(rep); primeiro = rep = null; b.classList.remove('apertado'); };
      b.addEventListener('pointerdown', (e) => {
        e.preventDefault(); b.setPointerCapture?.(e.pointerId); b.classList.add('apertado');
        if (atual()?.ir && C.ensinando) { ensinar(t); return; }
        if (atual()?.ir && C.editando) { parar(); editarTecla(t); return; }
        enviar(t);
        if (REPETE.has(t)) primeiro = setTimeout(() => { rep = setInterval(() => enviar(t), 140); }, 450);
      });
      ['pointerup', 'pointercancel', 'pointerleave'].forEach((ev) => b.addEventListener(ev, parar));
      b.addEventListener('contextmenu', (e) => e.preventDefault());
    });
    el.querySelectorAll('[data-app]').forEach((b) => b.onclick = () => abrirApp(b.dataset.app));
    el.querySelector('[data-mais-apps]')?.addEventListener('click', () => { C.maisApps = !C.maisApps; desenhar(); });
    const area = el.querySelector('[data-toque]');
    if (area) ligarToque(area);
    el.querySelectorAll('[data-modo]').forEach((b) => b.onclick = () => trocarModo(b.dataset.modo));
    el.querySelector('[data-rato]')?.addEventListener('click', alternarImagem);
    // Teclado da tela (iPhone, iPad, box): cada letra digitada vai na hora; apagar vira Backspace na TV
    const caixa = el.querySelector('.ctlTexto'), inp = el.querySelector('#ctlTexto');
    el.querySelector('[data-digitar]')?.addEventListener('click', () => {
      C.digitando = !C.digitando; caixa.hidden = !C.digitando;
      el.querySelector('[data-digitar]').classList.toggle('on', C.digitando);
      if (C.digitando) inp.focus(); else inp.blur();
      try { window.CalivixBox?.teclado?.(C.digitando); } catch {} // box: pede o teclado do Android (2.0.18)
    });
    if (inp) {
      let antes = '';
      // 2.0.19: um acento digitado sozinho (tecla morta: ´ ` ^ ~ ¨) fica esperando a letra que vem depois, que já
      // chega acentuada (á, ê, õ…); assim a TV não recebe o acento solto seguido de um apagar
      const MORTO = /[´`^~¨ˆ˜\u0300-\u036f]$/;
      const sinc = (e) => {
        const agora = inp.value;
        if (e?.isComposing && MORTO.test(agora)) return;
        let i = 0; while (i < antes.length && i < agora.length && antes[i] === agora[i]) i++;
        const apagar = antes.length - i, novo = agora.slice(i);
        for (let k = 0; k < apagar; k++) enviar('DEL');
        if (novo) digitar(novo);
        antes = agora;
      };
      inp.addEventListener('input', sinc);
      inp.addEventListener('compositionend', () => sinc());
      inp.addEventListener('keydown', (e) => {
        if (e.key === 'Enter') { e.preventDefault(); enviar('ENTER'); inp.value = ''; antes = ''; }
        else if (e.key === 'Backspace' && !inp.value) enviar('DEL');
      });
      if (C.digitando) setTimeout(() => inp.focus(), 50);
    }
    el.querySelector('[data-trocar]')?.addEventListener('click', () => { C.aba = 'aparelhos'; desenhar(); });
    el.querySelector('[data-ensinar]')?.addEventListener('click', () => {
      C.ensinando = !C.ensinando;
      if (!C.ensinando && C.aprendendo) { C.aprendendo = null; api(`/api/controle/${C.atual}/aprender`, 'DELETE').catch(() => {}); }
      desenhar();
    });
    el.querySelector('[data-editar]')?.addEventListener('click', () => { C.editando = !C.editando; desenhar(); });
    el.querySelector('[data-prontos]')?.addEventListener('click', () => usarProntos());
  }

  // Endereço de casa (192.168…) primeiro; o da Tailnet (100.…) só quando é o único.
  const enderecoDe = (a) => { const l = a.hosts || []; return l.find((x) => !x.startsWith('100.')) || l[0] || ''; };
  function quando(iso) {
    const d = new Date(iso), hoje = new Date(); if (isNaN(d)) return '';
    const dias = Math.round((new Date(hoje.toDateString()) - new Date(d.toDateString())) / 864e5);
    const hora = d.toLocaleTimeString('pt-BR', { hour: '2-digit', minute: '2-digit' });
    return dias === 0 ? 'hoje ' + hora : dias === 1 ? 'ontem ' + hora : d.toLocaleDateString('pt-BR', { day: 'numeric', month: 'short' });
  }

  function telaAparelhos() {
    const l = visiveis(C.sit), ocultos = (C.sit.aparelhos || []).filter((a) => a.oculto);
    const daPlaca = C.placa && (C.sit.noAr || []).find((x) => x.placa === C.placa);
    const padrao = C.fonte && C.sit.padroes?.[C.fonte]?.aparelho;
    const blocoPadrao = C.fonte ? `<div class="ctlPadrao">
        <label class="campo"><span>Controle padrão de ${h(C.nomeFonte || 'esta fonte')}</span>
          <select id="ctlPadrao"><option value="">Automático (o último usado ou o aparelho detectado)</option>
            ${l.map((a) => `<option value="${a.id}" ${a.id === padrao ? 'selected' : ''}>${h(a.nome)}</option>`).join('')}
            ${livres().length ? `<optgroup label="Super controles">${livres().map((x) => `<option value="super:${x.id}" ${'super:' + x.id === padrao ? 'selected' : ''}>${h(x.nome)}</option>`).join('')}</optgroup>` : ''}</select></label>
        <p class="fraco">Ao abrir esta fonte, o controle já vem neste aparelho, em todos os apps.</p></div>` : '';
    // 2.0.47: a escolha do controle como a tela de início do iPhone (o ícone se troca em "Ícone…" de cada aparelho)
    const grade = `<div class="icoGrade ctlIcones">${l.filter(pronto).map((a) => `<button class="ico ${a.id === C.atual && !C.super ? 'atual' : ''}" data-usar="${a.id}" title="Controlar ${h(a.nome)}">${rostoAparelho(a.nome, a.visual)}<span class="icoNome">${h(a.nome)}</span></button>`).join('')}
      ${livres().map((x) => `<button class="ico ${x.id === C.super ? 'atual' : ''}" data-super="${x.id}" title="Super controle ${h(x.nome)}">${rostoAparelho(x.nome, { cor: 'destaque', simbolo: '★' })}<span class="icoNome">${h(x.nome)}</span></button>`).join('')}</div>`;
    return blocoPadrao + grade + `<div class="ctlLista">${l.map((a) => {
        const usar = pronto(a);
        return `<div class="ctlItem ${a.id === C.atual ? 'on' : ''}">
          <div class="ctlItemT"><b>${h(a.nome)}</b>${daPlaca?.aparelho === a.id ? ' <span class="ctlEtiqueta">nesta placa</span>' : ''}
            <div class="fraco">${h([a.local, a.modelo || (a.ir ? `Infravermelho (${a.emissor === 'tuya' ? 'emissor Tuya' : 'Broadlink'})` : '')].filter(Boolean).join(' · '))}</div>
            <div class="fraco">${h([enderecoDe(a), a.visto ? 'visto ' + quando(a.visto) : ''].filter(Boolean).join(' · '))}</div>
            <div class="fraco">${h(situacao(a))}</div></div>
          <div class="linha">
            ${usar ? `<button class="b p" data-usar="${a.id}">Controlar</button>` : ''}
            ${a.metodo === 'v2' || a.apple ? `<button class="b" data-parear="${a.id}">${a.pareadoEm ? 'Parear de novo' : 'Parear'}</button>` : ''}
            ${daPlaca && daPlaca.aparelho !== a.id ? `<button class="b" data-placa="${a.id}" title="O aparelho ligado no HDMI da placa ${h(daPlaca.nome)}">Ligado nesta placa</button>` : ''}
            ${a.tvId ? `<button class="b" data-metodo="${a.id}" title="v2: o controle do app Google TV. ADB: pela depuração, para aparelhos sem o serviço de controle.">${a.metodo === 'v2' ? 'Usar ADB' : 'Usar v2'}</button>` : ''}
            ${a.ir ? `<select data-layout="${a.id}" title="Modelo do controle (os botões que aparecem)">${MODELOS_IR.map(([v, n]) => `<option value="${v}" ${(a.layout || 'receptor') === v ? 'selected' : ''}>${h(n)}</option>`).join('')}</select>` : ''}
            <button class="b" data-renomear="${a.id}">Renomear</button>
            <button class="b" data-icone="${a.id}" title="A cor, o símbolo ou uma figura do ícone deste aparelho">Ícone…</button>
            ${a.tvId ? `<button class="b x" data-esquecer="${a.id}" title="Some desta lista (a TV continua no Calivix). Dá para mostrar de novo embaixo.">Esquecer</button>` : `<button class="b x" data-tirar="${a.id}">Tirar</button>`}
          </div>
          <div class="ctlPareio" id="nome-${a.id}" hidden>
            <p class="fraco">${a.tvId ? 'Nome deste aparelho no controle (vazio volta ao nome da TV no Calivix):' : 'Nome deste aparelho:'}</p>
            <div class="linha"><input maxlength="60" value="${h(a.nome)}" style="flex:1"><button class="b p" data-salvarnome="${a.id}">Salvar</button></div>
            <div class="erro"></div>
          </div>
          <div class="ctlPareio" id="par-${a.id}" hidden>
            <p class="fraco">Digite ${a.apple ? 'os 4 números que apareceram' : 'o código de 6 caracteres que apareceu'} na tela${a.apple ? ' da Apple TV (valem por pouco tempo). Se não apareceram, veja se o AirPlay dela está com senha (Ajustes › AirPlay e Apple Home): com senha, eles não aparecem' : ' de ' + h(a.nome)}:</p>
            <div class="linha"><input ${a.apple ? 'maxlength="4" inputmode="numeric" placeholder="1234"' : 'maxlength="6" autocapitalize="characters" placeholder="A1B2C3"'} autocomplete="off" spellcheck="false" style="flex:1;text-transform:uppercase;letter-spacing:3px;font-weight:700"><button class="b p" data-codigo="${a.id}">Confirmar</button></div>
            <div class="erro"></div>
          </div></div>`;
      }).join('') || '<p class="fraco">Nenhum aparelho. As TVs cadastradas no Calivix aparecem aqui sozinhas.</p>'}</div>
      ${ocultos.length ? `<details class="ctlNovo"><summary>Esquecidos (${ocultos.length})</summary>${ocultos.map((a) => `<div class="ctlItem"><div class="ctlItemT"><b>${h(a.nome)}</b>
          <div class="fraco">${h([a.local, enderecoDe(a), a.visto ? 'visto ' + quando(a.visto) : ''].filter(Boolean).join(' · '))}</div></div>
          <div class="linha"><button class="b" data-lembrar="${a.id}">Mostrar de novo</button></div></div>`).join('')}</details>` : ''}
      <div class="ctlSupers"><div class="ctlSupersT"><b>Super controles</b> <span class="fraco">um controle com botões de vários aparelhos</span></div>
        ${livres().map((x) => `<div class="ctlItem ${x.id === C.super ? 'on' : ''}"><div class="ctlItemT"><b>${h(x.nome)}</b>
            <div class="fraco">${x.itens.filter((i) => i.tipo === 'botao').length} botões · ${[...new Set(x.itens.filter((i) => i.tipo === 'botao').map((i) => (C.sit.aparelhos || []).find((a) => a.id === i.aparelho)?.nome).filter(Boolean))].join(', ') || 'nenhum aparelho ainda'}</div></div>
          <div class="linha"><button class="b p" data-super="${x.id}">Usar</button><button class="b" data-supermontar="${x.id}">Montar</button></div></div>`).join('')}
        <div class="linha"><input id="superNome" placeholder="Nome do super controle (ex.: Sala)" maxlength="40" style="flex:1"><button class="b" id="superNovo">Criar</button></div>
      </div>
      <details class="ctlNovo"><summary>Adicionar outro aparelho</summary>
        <p class="fraco">Para Android TV / Google TV que não estão no Calivix. O "controle pelo celular" precisa estar ligado nele.</p>
        <label class="campo"><span>Nome</span><input id="novoNome" placeholder="TV do quarto"></label>
        <label class="campo"><span>Endereço (IP da rede de casa ou da Tailnet)</span><input id="novoIp" placeholder="192.168.0.50"></label>
        <div class="linha ctlIconeNovo" data-iconenovo="novo"></div>
        <div class="erro" id="novoErro"></div><button class="b" id="novoOk">Adicionar</button></details>
      <details class="ctlNovo"><summary>Adicionar Apple TV</summary>
        <p class="fraco">A Apple TV precisa estar ligada e na rede de casa. Ela mostra 4 números na tela para confirmar.</p>
        <button class="b" id="appleProcurar">Procurar Apple TV</button><div id="appleAchadas"></div></details>
      <details class="ctlNovo"><summary>Adicionar aparelho por infravermelho</summary>
        <p class="fraco">Para receptor de TV a cabo e outros aparelhos com controle infravermelho. Um emissor infravermelho no Wi-Fi de casa, de frente para o aparelho, repete os sinais do controle original (Broadlink, como RM Mini 3 e RM4, e os Tuya do app Smart Life, como o Geonav). Depois de adicionar, ensine as teclas com o controle original.</p>
        <button class="b" id="irProcurar">Procurar emissor</button>
        <div id="irAchados"></div>
        <details class="ctlNovo" id="tuyaConta"><summary>Conta Tuya (para os emissores Tuya / Smart Life)</summary><div id="tuyaCx"><p class="fraco">Carregando…</p></div></details></details>
      `;
  }
  // ---------- 2.0.47: ícones dos aparelhos ----------
  const rostoAparelho = (nome, v) => SuperControle.rostoIcone({ rotulo: nome, icone: v?.simbolo || '', cor: v?.cor || '', figura: v?.figura, encaixe: v?.encaixe });
  const SIMBOLOS_APARELHO = [['📺', 'TV'], ['📡', 'Receptor'], ['🔊', 'Som'], ['🎮', 'Videogame']];
  // o ícone escolhido ao adicionar um aparelho (antes de ele existir): fica em C.visualNovo até o "Adicionar"
  function ligarIconeNovo(raiz) {
    raiz.querySelectorAll('[data-iconenovo]').forEach((cx) => {
      const qual = cx.dataset.iconenovo, v = C.visualNovo?.[qual];
      const nome = () => (raiz.querySelector(qual === 'ir' ? '#irNome' : '#novoNome')?.value || 'Aparelho');
      cx.innerHTML = `<span class="ctlIcoMini">${rostoAparelho(nome(), v)}</span><button class="b" type="button">${v ? 'Trocar o ícone' : 'Escolher o ícone (opcional)'}</button>`;
      cx.querySelector('button').onclick = () => editarIcone(nome(), v, (nv) => { (C.visualNovo ||= {})[qual] = nv; ligarIconeNovo(raiz); });
    });
  }
  function editarIcone(nome, inicial, aoUsar) {
    const SC = SuperControle, ctx = { el: C.el };
    const f = { ...(inicial || {}) };
    let j;
    const desenharJ = () => {
      const livre = f.cor && f.cor !== 'destaque' && !SC.CORES.some(([v]) => v === f.cor);
      const html = `<h3>Ícone de ${h(nome)}</h3>
        <div class="supPrevia icoPrevia"><span class="ico">${rostoAparelho(nome, f)}<span class="icoNome">${h(nome)}</span></span></div>
        <div class="supRotulo">Símbolo no ícone (sem figura)</div>
        <div class="supSimbolos"><button class="${!f.simbolo ? 'sel' : ''}" data-s="" title="Iniciais do nome">Aa</button>${[...SIMBOLOS_APARELHO, ...SC.SIMBOLOS].map(([x, n]) => `<button class="${f.simbolo === x ? 'sel' : ''}" data-s="${h(x)}" title="${h(n)}">${h(x)}</button>`).join('')}</div>
        <div class="supLinha supFigLinha"><span>Figura</span><button class="ficha" data-fig>${f.figura ? 'Trocar' : 'Escolher imagem…'}</button>${f.figura ? '<button class="ficha" data-ajfig>Ajustar…</button><button class="ficha" data-semfig>Tirar</button>' : ''}<input type="file" accept="image/*" data-figarq hidden></div>
        ${f.figura ? '' : '<p class="fraco supAjuda">Opcional: uma foto do aparelho ou o logo da marca, que preenche o ícone.</p>'}
        <div class="supLinha supCores"><span>Cor</span>${SC.CORES.map(([v, n]) => `<button class="supCor ${(f.cor || '') === v ? 'sel' : ''}" data-cor="${v}" title="${n}" style="${v && v !== 'destaque' ? '--sw:' + v : ''}">${v === 'destaque' ? '★' : v ? '' : 'A'}</button>`).join('')}
          <label class="supCor supCorLivre ${livre ? 'sel' : ''}" title="Outra cor" style="${livre ? '--cl:' + f.cor : ''}">…<input type="color" data-corlivre value="${/^#[0-9a-f]{6}$/i.test(f.cor || '') ? f.cor : '#3e63dd'}"></label></div>`;
      const rolagem = j?.querySelector('.supCaixa')?.scrollTop || 0;
      j = SC.janela(ctx, html, async () => {
        const v = { ...(f.cor ? { cor: f.cor } : {}), ...(f.simbolo ? { simbolo: f.simbolo } : {}), ...(f.figura ? { figura: f.figura, ...(f.encaixe ? { encaixe: f.encaixe } : {}), ...(f.figuraOrig ? { figuraOrig: f.figuraOrig, ajuste: f.ajuste } : {}) } : {}) };
        try { await aoUsar(Object.keys(v).length ? v : null); } catch (e) { aviso(e.message, 6000); return false; }
      }, { ok: 'Usar' });
      j.querySelector('.supCaixa').scrollTop = rolagem;
      j.querySelectorAll('[data-s]').forEach((b) => b.onclick = () => { f.simbolo = b.dataset.s; desenharJ(); });
      j.querySelectorAll('[data-cor]').forEach((b) => b.onclick = () => { f.cor = b.dataset.cor; desenharJ(); });
      j.querySelector('[data-corlivre]').onchange = (e) => { f.cor = e.target.value; desenharJ(); };
      const ajustar = async (orig, aj) => {
        const cor = f.cor && f.cor !== 'destaque' ? f.cor : f.cor === 'destaque' ? 'var(--acento)' : '#3a3f4b';
        const r = await SC.ajustarFigura(C.el, SC.urlFigura(orig), aj, cor);
        if (!r) { if (!f.figura) { f.figura = orig; delete f.figuraOrig; delete f.ajuste; } return; }
        f.figura = await SC.enviarFigura(r.blob); f.figuraOrig = orig; f.ajuste = r.ajuste; delete f.encaixe;
      };
      const arq = j.querySelector('[data-figarq]');
      j.querySelector('[data-fig]').onclick = () => arq.click();
      arq.onchange = async () => {
        const x = arq.files?.[0]; if (!x) return;
        const b = j.querySelector('[data-fig]'); b.textContent = 'Enviando…'; b.disabled = true;
        try { await ajustar(await SC.enviarFigura(x), null); } catch (e) { aviso(e.message, 6000); }
        desenharJ();
      };
      j.querySelector('[data-ajfig]')?.addEventListener('click', async () => {
        try { await ajustar(f.figuraOrig || f.figura, f.figuraOrig ? f.ajuste : (f.encaixe === 'inteira' ? { z: 0 } : null)); } catch (e) { aviso(e.message, 6000); }
        desenharJ();
      });
      j.querySelector('[data-semfig]')?.addEventListener('click', () => { delete f.figura; delete f.figuraOrig; delete f.ajuste; delete f.encaixe; desenharJ(); });
    };
    desenharJ();
  }
  function ligarAparelhos() {
    const el = C.el;
    const recarregar = async () => { await carregar(); };
    const usarSuper = (id, montar) => { C.super = id; C.montando = !!montar; C.aba = 'controle'; pref.set('controle.super', id); desenhar(); };
    el.querySelectorAll('[data-super]').forEach((b) => b.onclick = () => usarSuper(b.dataset.super, false));
    el.querySelectorAll('[data-supermontar]').forEach((b) => b.onclick = () => usarSuper(b.dataset.supermontar, true));
    const criarSuper = async () => {
      const nome = el.querySelector('#superNome').value.trim();
      if (!nome) return aviso('Dê um nome ao super controle.');
      try { const n = await api('/api/controle/supers', 'POST', { nome, itens: [] }); (C.sit.supers ||= []).push(n); usarSuper(n.id, true); }
      catch (e) { aviso(e.message); }
    };
    el.querySelector('#superNovo').onclick = criarSuper;
    el.querySelector('#superNome').onkeydown = (e) => { if (e.key === 'Enter') criarSuper(); };
    el.querySelectorAll('[data-usar]').forEach((b) => b.onclick = () => { C.super = null; pref.set('controle.super', null); C.ensinando = undefined;  C.editando = false; C.atual = b.dataset.usar; C.manual = true; pref.set('controle.aparelho', C.atual); C.aba = 'controle'; desenhar(); ligarNaPlaca(C.atual); api(`/api/controle/${C.atual}/conectar`, 'POST').then((a) => { const i = C?.sit.aparelhos.findIndex((x) => x.id === a.id); if (i >= 0) { C.sit.aparelhos[i] = a; desenharEstado(); } }).catch((e) => marcar(false, e.message)); });
    el.querySelectorAll('[data-parear]').forEach((b) => b.onclick = async () => {
      const id = b.dataset.parear, caixa = el.querySelector('#par-' + id);
      b.disabled = true; b.textContent = 'Pedindo o código…';
      try { await api(`/api/controle/${id}/parear`, 'POST'); caixa.hidden = false; caixa.querySelector('input').focus(); b.textContent = 'Código na TV'; }
      catch (e) { aviso(e.message, 7000); b.disabled = false; b.textContent = 'Parear'; }
    });
    el.querySelectorAll('[data-codigo]').forEach((b) => {
      const id = b.dataset.codigo, caixa = el.querySelector('#par-' + id), inp = caixa.querySelector('input');
      const ir = async () => {
        b.disabled = true;
        try { await api(`/api/controle/${id}/codigo`, 'POST', { codigo: inp.value }); C.atual = id; C.manual = true; pref.set('controle.aparelho', id); C.aba = 'controle'; aviso('Pareado. O controle está pronto.'); await recarregar(); }
        catch (e) { caixa.querySelector('.erro').textContent = e.message; b.disabled = false; const pb = el.querySelector(`[data-parear="${id}"]`); if (pb) { pb.disabled = false; pb.textContent = 'Pedir outro código'; } }
      };
      b.onclick = ir; inp.onkeydown = (e) => { if (e.key === 'Enter') ir(); };
    });
    el.querySelectorAll('[data-placa]').forEach((b) => b.onclick = async () => {
      try { await api('/api/aovivo/' + C.placa, 'PATCH', { controle: b.dataset.placa }); C.atual = b.dataset.placa; C.manual = true; await recarregar(); }
      catch (e) { aviso(e.message); }
    });
    el.querySelectorAll('[data-metodo]').forEach((b) => b.onclick = async () => {
      const a = C.sit.aparelhos.find((x) => x.id === b.dataset.metodo);
      try { await api('/api/controle/' + a.id, 'PATCH', { metodo: a.metodo === 'v2' ? 'adb' : 'v2' }); await recarregar(); }
      catch (e) { aviso(e.message); }
    });
    el.querySelectorAll('[data-esquecer]').forEach((b) => b.onclick = async () => {
      const a = C.sit.aparelhos.find((x) => x.id === b.dataset.esquecer);
      if (!confirm(`Esquecer ${a?.nome || 'este aparelho'}? Ele some da lista do controle (a TV continua no Calivix) e dá para mostrar de novo em "Esquecidos".`)) return;
      try { await api('/api/controle/' + a.id, 'PATCH', { oculto: true }); if (C.atual === a.id) C.atual = null; await recarregar(); } catch (e) { aviso(e.message); }
    });
    const selPadrao = el.querySelector('#ctlPadrao');
    if (selPadrao) selPadrao.onchange = async () => {
      try {
        const r = await api('/api/controle/padrao', 'PUT', { fonte: C.fonte, nome: C.nomeFonte, aparelho: selPadrao.value });
        C.sit.padroes = r.padroes;
        if (selPadrao.value.startsWith('super:')) { C.super = selPadrao.value.slice(6); pref.set('controle.super', C.super); }
        else if (selPadrao.value) { C.atual = selPadrao.value; C.manual = false; C.super = null; }
        aviso(selPadrao.value ? 'Controle padrão guardado.' : 'Sem controle padrão: volta ao automático.');
      } catch (e) { aviso(e.message); }
    };
    el.querySelectorAll('[data-renomear]').forEach((b) => b.onclick = () => {
      const caixa = el.querySelector('#nome-' + b.dataset.renomear), inp = caixa.querySelector('input');
      caixa.hidden = !caixa.hidden; if (!caixa.hidden) { inp.focus(); inp.select(); }
    });
    el.querySelectorAll('[data-salvarnome]').forEach((b) => {
      const id = b.dataset.salvarnome, caixa = el.querySelector('#nome-' + id), inp = caixa.querySelector('input');
      const ir = async () => {
        b.disabled = true;
        try { await api('/api/controle/' + id, 'PATCH', { nome: inp.value }); await recarregar(); }
        catch (e) { caixa.querySelector('.erro').textContent = e.message; b.disabled = false; }
      };
      b.onclick = ir; inp.onkeydown = (e) => { if (e.key === 'Enter') ir(); };
    });
    el.querySelectorAll('[data-lembrar]').forEach((b) => b.onclick = async () => {
      try { await api('/api/controle/' + b.dataset.lembrar, 'PATCH', { oculto: false }); await recarregar(); } catch (e) { aviso(e.message); }
    });
    el.querySelectorAll('[data-tirar]').forEach((b) => b.onclick = async () => {
      if (!confirm('Tirar este aparelho do controle remoto?')) return;
      try { await api('/api/controle/' + b.dataset.tirar, 'DELETE'); await recarregar(); } catch (e) { aviso(e.message); }
    });
    const macas = el.querySelector('#appleAchadas');
    el.querySelector('#appleProcurar').onclick = async () => {
      macas.innerHTML = '<p class="fraco">Procurando…</p>';
      let l;
      try { l = (await api('/api/controle/apple/procurar', 'POST', {})).aparelhos; } catch (e) { macas.innerHTML = `<p class="erro">${h(e.message)}</p>`; return; }
      macas.innerHTML = l.map((x, i) => `<div class="ctlItem"><div class="ctlItemT"><b>${h(x.nome)}</b><div class="fraco">${h(x.modelo)} · ${h(x.ip)}${x.usadoPor ? ' · já adicionada como ' + h(x.usadoPor) : ''}</div></div>
        ${x.usadoPor ? '' : `<div class="linha"><input maxlength="60" value="Apple TV" aria-label="Nome no controle" style="flex:1"><button class="b p" data-maca="${i}">Adicionar</button></div><div class="erro"></div>`}</div>`).join('')
        || '<p class="fraco">Nenhuma Apple TV respondeu. Ela está ligada e na mesma rede do servidor?</p>';
      macas.querySelectorAll('[data-maca]').forEach((b) => b.onclick = async () => {
        const item = b.closest('.ctlItem'); b.disabled = true;
        try {
          const a = await api('/api/controle', 'POST', { metodo: 'apple', nome: item.querySelector('input').value, ip: l[+b.dataset.maca].ip });
          await recarregar(); C.el.querySelector(`[data-parear="${a.id}"]`)?.click(); // já pede os números
          C.el.querySelector(`[data-parear="${a.id}"]`)?.scrollIntoView({ block: 'center' });
        } catch (e) { item.querySelector('.erro').textContent = e.message; b.disabled = false; }
      });
    };
    const achados = el.querySelector('#irAchados');
    const procurarIr = async (ip) => {
      achados.innerHTML = '<p class="fraco">Procurando…</p>';
      let l, tuya;
      try { const r = await api('/api/controle/ir/procurar', 'POST', ip ? { ip } : {}); l = r.broadlinks; tuya = r.tuya || { configurada: false, aparelhos: [] }; }
      catch (e) { achados.innerHTML = `<p class="erro">${h(e.message)}</p>`; return; }
      const opcoes = [...l.map((x) => ({ tipo: 'broadlink', x })), ...tuya.aparelhos.map((x) => ({ tipo: 'tuya', x }))];
      const linha = (o, i) => o.tipo === 'broadlink'
        ? `<label class="ctlEscolha"><input type="radio" name="irB" value="${i}" ${i ? '' : 'checked'}>
          <span>Emissor ${h(o.x.ip)} <span class="fraco">Broadlink · ${h(o.x.mac)}${o.x.usadoPor ? ' · já usado por ' + h(o.x.usadoPor) : ''}</span>
          ${o.x.travado ? '<br><span class="erro">Bloqueado: desligue "Bloquear dispositivo" no app BroadLink</span>' : ''}</span></label>`
        : `<label class="ctlEscolha"><input type="radio" name="irB" value="${i}" ${i ? '' : 'checked'}>
          <span>${h(o.x.nome)} <span class="fraco">Tuya · ${h(o.x.produto || o.x.categoria)}${o.x.ir ? '' : ' (não parece um emissor infravermelho)'}${o.x.online ? '' : ' · fora do ar'}${o.x.usadoPor ? ' · já usado por ' + h(o.x.usadoPor) : ''}</span></span></label>`;
      const avisoTuya = !tuya.configurada ? '<p class="fraco">Emissores Tuya (Geonav, Smart Life): coloque a conta Tuya logo abaixo para eles aparecerem aqui.</p>'
        : tuya.erro ? `<p class="erro">Conta Tuya: ${h(tuya.erro)}</p>`
        : !tuya.aparelhos.length ? '<p class="fraco">A conta Tuya não tem aparelhos. O emissor precisa estar no app Smart Life, na conta ligada ao projeto da Tuya.</p>' : '';
      achados.innerHTML = (opcoes.length ? opcoes.map(linha).join('')
          + `<label class="campo"><span>Nome do aparelho</span><input id="irNome" placeholder="TV LG do estúdio"></label>
             <label class="campo"><span>Modelo do controle</span><select id="irLayout">${MODELOS_IR.map(([v, n]) => `<option value="${v}">${h(n)}</option>`).join('')}</select></label>
             <div class="linha ctlIconeNovo" data-iconenovo="ir"></div>
             <div class="erro" id="irErro"></div><button class="b p" id="irOk">Adicionar</button>`
        : '<p class="fraco">Nenhum emissor infravermelho respondeu. Confira se ele está na tomada e no Wi-Fi de casa (2,4 GHz). Se souber o IP de um Broadlink, procure direto:</p>')
        + avisoTuya
        + `<div class="linha"><input id="irIp" placeholder="IP do emissor (ex.: 192.168.0.103)" style="flex:1"><button class="b" id="irNoIp">Procurar neste IP</button></div>`;
      achados.querySelector('#irNoIp').onclick = () => procurarIr(achados.querySelector('#irIp').value.trim());
      ligarIconeNovo(achados);
      const ok = achados.querySelector('#irOk');
      if (ok) ok.onclick = async () => {
        const o = opcoes[Number(achados.querySelector('input[name=irB]:checked')?.value || 0)];
        const comum = { metodo: 'ir', nome: achados.querySelector('#irNome').value, layout: achados.querySelector('#irLayout').value, ...(C.visualNovo?.ir ? { visual: C.visualNovo.ir } : {}) };
        ok.disabled = true; if (o.tipo === 'tuya') ok.textContent = 'Procurando o emissor na rede de casa…';
        try {
          const a = await api('/api/controle', 'POST', o.tipo === 'tuya' ? { ...comum, emissor: 'tuya', tuyaId: o.x.id, ip: achados.querySelector('#irIp').value.trim() }
            : { ...comum, ip: o.x.ip, mac: o.x.mac, tipo: o.x.tipo });
          C.atual = a.id; C.manual = true; C.ensinando = true; pref.set('controle.aparelho', a.id); C.aba = 'controle'; await recarregar();
        } catch (e) { achados.querySelector('#irErro').textContent = e.message; ok.disabled = false; ok.textContent = 'Adicionar'; }
      };
    };
    // conta Tuya: o Access ID e o Access Secret do projeto (iot.tuya.com); o segredo nunca volta do servidor
    const tuyaCx = el.querySelector('#tuyaCx');
    const desenharTuya = (t) => {
      tuyaCx.innerHTML = `<p class="fraco">${t.configurada ? `Conta guardada (Access ID ${h(t.clientId)}). Para trocar, preencha de novo.` : 'No site iot.tuya.com, abra o projeto (Cloud › Development), ligue a conta do app Smart Life a ele (Devices › Link App Account) e copie daqui o Access ID e o Access Secret. O Calivix usa a nuvem da Tuya só para achar o emissor e pegar a chave dele; as teclas vão direto pela rede de casa.'}</p>
        <label class="campo"><span>Access ID / Client ID</span><input id="tuyaId" autocomplete="off" spellcheck="false"></label>
        <label class="campo"><span>Access Secret / Client Secret</span><input id="tuyaSegredo" type="password" autocomplete="off"></label>
        <label class="campo"><span>Centro de dados</span><select id="tuyaRegiao">${Object.entries(t.regioes || { us: 'América Ocidental (Brasil e EUA)' }).map(([k, n]) => `<option value="${k}" ${k === t.regiao ? 'selected' : ''}>${h(n)}</option>`).join('')}</select></label>
        <div class="erro" id="tuyaErro"></div>
        <div class="linha"><button class="b p" id="tuyaOk">Guardar</button>${t.configurada ? '<button class="b x" id="tuyaTirar">Apagar a conta</button>' : ''}</div>`;
      const guardar = async (corpo) => {
        try { desenharTuya(await api('/api/controle/tuya', 'PUT', corpo)); aviso(corpo.clientId ? 'Conta Tuya guardada. Toque em "Procurar emissor".' : 'Conta Tuya apagada.'); }
        catch (e) { tuyaCx.querySelector('#tuyaErro').textContent = e.message; }
      };
      tuyaCx.querySelector('#tuyaOk').onclick = () => guardar({ clientId: tuyaCx.querySelector('#tuyaId').value, clientSecret: tuyaCx.querySelector('#tuyaSegredo').value, regiao: tuyaCx.querySelector('#tuyaRegiao').value });
      const tirar = tuyaCx.querySelector('#tuyaTirar');
      if (tirar) tirar.onclick = () => { if (confirm('Apagar a conta Tuya do Calivix? Os emissores Tuya já adicionados continuam funcionando.')) guardar({ clientId: '', clientSecret: '' }); };
    };
    el.querySelector('#tuyaConta').addEventListener('toggle', async (ev) => {
      if (!ev.target.open) return;
      try { desenharTuya(await api('/api/controle/tuya')); } catch (e) { tuyaCx.innerHTML = `<p class="erro">${h(e.message)}</p>`; }
    });
    el.querySelectorAll('[data-icone]').forEach((b) => b.onclick = () => {
      const a = (C.sit.aparelhos || []).find((x) => x.id === b.dataset.icone); if (!a) return;
      editarIcone(a.nome, a.visual, async (v) => { await api('/api/controle/' + a.id, 'PATCH', { visual: v || {} }); await recarregar(); });
    });
    ligarIconeNovo(el);
    el.querySelectorAll('[data-layout]').forEach((sel) => sel.onchange = async () => {
      try { await api('/api/controle/' + sel.dataset.layout, 'PATCH', { layout: sel.value }); await recarregar(); } catch (e) { aviso(e.message); }
    });
    el.querySelector('#irProcurar').onclick = () => procurarIr();
    el.querySelector('#novoOk').onclick = async () => {
      try { const a = await api('/api/controle', 'POST', { nome: el.querySelector('#novoNome').value, ip: el.querySelector('#novoIp').value, ...(C.visualNovo?.novo ? { visual: C.visualNovo.novo } : {}) }); C.visualNovo = null; C.atual = a.id; C.manual = true; await recarregar(); }
      catch (e) { el.querySelector('#novoErro').textContent = e.message; }
    };
  }

  // botões na tela (botoestela.js): o mesmo aparelho do teclado físico; a tecla vai pela mesma fila
  async function alvo() { if (C?.sit?.ligado && pronto(atual())) return atual(); return alvoTeclado(); }
  function teclar(tecla, a) {
    if (!a) return;
    vibrar();
    return naFila(async () => {
      try { await api(`/api/controle/${a.id}/tecla`, 'POST', { tecla }); marcar(true); }
      catch (e) { if (C) marcar(false, e.message); aviso(e.message, 6000); }
    });
  }

  return { abrir, fechar, aberto, atalhos, alvo, teclar };
})();
