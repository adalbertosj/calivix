// Super controle (2.0.10): um controle só, montado pelo usuário, com botões de aparelhos diferentes (a TV pelo
// Android, o receptor pelo infravermelho…) e etiquetas soltas sobre grupos de botões. Mesmo formato do app Feixe:
// grade de 4 colunas; botão { id, tipo:'botao', aparelho, tecla, rotulo, icone, cor, x, y, w, h } (x/w inteiros,
// y em meias linhas, h 1–2); etiqueta { id, tipo:'etiqueta', texto, x, y } (posição livre, passo 0,05).
// 2.0.11: fundo do super controle ("plano" ou "controle", o desenho de um controle remoto) e botões de vários
// comandos { comandos:[{aparelho,tecla,espera}], modo:'sequencia'|'junto' } — quem executa é o servidor.
// 2.0.13: trackpad como o do Apple Remote { id, tipo:'trackpad', aparelho, x, y, w 2–4, h 2–6 }: deslizar manda setas,
// tocar no meio manda OK, tocar no anel manda a seta daquele lado (segurando, repete). Serve a Android e infravermelho.
// 2.0.14: meias colunas: botões de ½ até 4 colunas e de ½ até 2 linhas; x de meia em meia coluna. No modo Montar,
// cada item tem um ✕ no canto para apagar direto.
// Dois modos: Usar (os botões mandam a tecla ao aparelho de cada um) e Montar (acrescentar, arrastar, editar).
// Quem desenha o painel é o controle.js: aqui só a tela do super controle e a janela de edição.
const SuperControle = (() => {
  const COLUNAS = 4, LINHA = 54; // altura de uma linha da grade, em px
  const SIMBOLOS = [
    ['⏻', 'Liga/desliga'], ['▲', 'Cima'], ['▼', 'Baixo'], ['◀', 'Esquerda'], ['▶', 'Direita'], ['OK', 'OK'],
    ['VOL+', 'Volume +'], ['VOL−', 'Volume −'], ['CH+', 'Canal +'], ['CH−', 'Canal −'], ['MUDO', 'Mudo'], ['＋', 'Mais'], ['−', 'Menos'],
    ['⏯︎', 'Tocar/pausar'], ['⏵︎', 'Tocar'], ['⏸︎', 'Pausar'], ['⏹︎', 'Parar'], ['⏺︎', 'Gravar'], ['⏮︎', 'Anterior'], ['⏭︎', 'Próximo'], ['⏪︎', 'Voltar rápido'], ['⏩︎', 'Avançar'],
    ['⌂', 'Início'], ['↩︎', 'Voltar'], ['☰', 'Menu'], ['ⓘ', 'Info'], ['✕', 'Sair'], ['⇄', 'Entrada'], ['▦', 'Guia'], ['↺', 'Último canal'],
    ['⚙︎', 'Ajustes'], ['⌕', 'Buscar'], ['🎤', 'Voz'], ['CC', 'Legendas'], ['★', 'Favorito'], ['◷', 'Timer'], ['☾', 'Dormir'],
    ['1', '1'], ['2', '2'], ['3', '3'], ['4', '4'], ['5', '5'], ['6', '6'], ['7', '7'], ['8', '8'], ['9', '9'], ['0', '0'],
  ];
  // nome das teclas (as do Android e as do infravermelho usam os mesmos nomes)
  const NOMES = { POWER: 'Liga/desliga', UP: 'Cima', DOWN: 'Baixo', LEFT: 'Esquerda', RIGHT: 'Direita', OK: 'OK', BACK: 'Voltar', HOME: 'Início',
    MENU: 'Menu', SETTINGS: 'Ajustes', VOL_UP: 'Volume +', VOL_DOWN: 'Volume −', MUTE: 'Mudo', CH_UP: 'Canal +', CH_DOWN: 'Canal −',
    PLAY_PAUSE: 'Tocar/pausar', STOP: 'Parar', NEXT: 'Próximo', PREV: 'Anterior', REWIND: 'Voltar o vídeo', FORWARD: 'Avançar o vídeo',
    GUIDE: 'Guia', INFO: 'Info', INPUT: 'Entrada', SEARCH: 'Buscar', ASSIST: 'Assistente', CAPTIONS: 'Legendas', DEL: 'Apagar', ENTER: 'Enter',
    LAST: 'Canal anterior', EXIT: 'Sair', RED: 'Vermelho', GREEN: 'Verde', YELLOW: 'Amarelo', BLUE: 'Azul',
    NETFLIX: 'Netflix', PRIME: 'Prime Video', LIST: 'Lista de canais', PLAY: 'Play', PAUSE: 'Pausa',
    APPS: 'Apps abertos', CONTROL_CENTER: 'Central de Controle', SCREENSAVER: 'Protetor de tela', POWER_ON: 'Ligar', POWER_OFF: 'Desligar',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  const TECLAS_IR = ['POWER', 'UP', 'DOWN', 'LEFT', 'RIGHT', 'OK', 'BACK', 'MENU', 'GUIDE', 'VOL_UP', 'VOL_DOWN', 'MUTE', 'CH_UP', 'CH_DOWN', 'INFO', 'LAST', 'EXIT',
    'RED', 'GREEN', 'YELLOW', 'BLUE', 'REWIND', 'PLAY_PAUSE', 'FORWARD', ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map((n) => 'NUM_' + n)];
  // 2.0.45: as teclas do controle da TV LG (modelo "tv-lg" de um aparelho infravermelho)
  const TECLAS_LG = ['POWER', 'INPUT', 'SETTINGS', 'UP', 'DOWN', 'LEFT', 'RIGHT', 'OK', 'BACK', 'HOME', 'EXIT', 'GUIDE', 'VOL_UP', 'VOL_DOWN', 'MUTE',
    'CH_UP', 'CH_DOWN', 'LIST', 'NETFLIX', 'PRIME', 'RED', 'GREEN', 'YELLOW', 'BLUE', 'REWIND', 'PLAY', 'PAUSE', 'STOP', 'FORWARD',
    ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map((n) => 'NUM_' + n)];
  const teclasIr = (layout) => (layout === 'tv-lg' || layout === 'tv' ? TECLAS_LG : TECLAS_IR);
  const SIMBOLO_DA_TECLA = { POWER: '⏻', UP: '▲', DOWN: '▼', LEFT: '◀', RIGHT: '▶', OK: 'OK', BACK: '↩︎', HOME: '⌂', MENU: '☰', SETTINGS: '⚙︎',
    VOL_UP: 'VOL+', VOL_DOWN: 'VOL−', MUTE: 'MUDO', CH_UP: 'CH+', CH_DOWN: 'CH−', PLAY_PAUSE: '⏯︎', STOP: '⏹︎', NEXT: '⏭︎', PREV: '⏮︎',
    REWIND: '⏪︎', FORWARD: '⏩︎', GUIDE: '▦', INFO: 'ⓘ', INPUT: '⇄', SEARCH: '⌕', ASSIST: '🎤', CAPTIONS: 'CC', LAST: '↺', EXIT: '✕',
    NETFLIX: 'N', PRIME: 'prime', LIST: 'LIST', PLAY: '▶︎', PAUSE: '⏸︎', APPS: '▣', CONTROL_CENTER: '☷', SCREENSAVER: '☾', POWER_ON: '⏻', POWER_OFF: '⏻',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  const COR_DA_TECLA = { RED: '#e5484d', GREEN: '#30a46c', YELLOW: '#f5d90a', BLUE: '#3e63dd', POWER: '#e5484d' };
  // 2.0.43: paleta maior (e “Outra cor…” para qualquer uma)
  const CORES = [['', 'Normal'], ['destaque', 'Destaque'], ['#e5484d', 'Vermelho'], ['#f76b15', 'Laranja'], ['#ffb224', 'Âmbar'], ['#f5d90a', 'Amarelo'],
    ['#99d52a', 'Lima'], ['#30a46c', 'Verde'], ['#12a594', 'Verde-água'], ['#05a2c2', 'Ciano'], ['#0090ff', 'Azul-claro'], ['#3e63dd', 'Azul'],
    ['#5b5bd6', 'Índigo'], ['#8e4ec6', 'Roxo'], ['#ab4aba', 'Lilás'], ['#d6409f', 'Rosa'], ['#e93d82', 'Framboesa'], ['#ad7f58', 'Marrom'],
    ['#8b8d98', 'Cinza'], ['#3a3f4b', 'Grafite'], ['#111318', 'Preto'], ['#f0f0f3', 'Branco']];
  // cor clara: o texto por cima fica escuro
  const claro = (c) => { const m = /^#([0-9a-f]{6})$/i.exec(c || ''); if (!m) return false; const n = parseInt(m[1], 16); return (0.299 * (n >> 16) + 0.587 * ((n >> 8) & 255) + 0.114 * (n & 255)) > 165; };
  const REPETE = /^(UP|DOWN|LEFT|RIGHT|VOL_UP|VOL_DOWN|CH_UP|CH_DOWN|DEL|REWIND|FORWARD)$/;

  const h = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const novoId = () => Math.random().toString(36).slice(2, 10);
  // as teclas na ordem de um controle: ligar primeiro, depois navegação, volume e canais, mídia, números e cores
  const ORDEM = ['POWER', 'POWER_ON', 'POWER_OFF', 'UP', 'DOWN', 'LEFT', 'RIGHT', 'OK', 'BACK', 'HOME', 'MENU', 'SETTINGS', 'VOL_UP', 'VOL_DOWN', 'MUTE', 'CH_UP', 'CH_DOWN', 'LAST',
    'GUIDE', 'INFO', 'EXIT', 'INPUT', 'LIST', 'NETFLIX', 'PRIME', 'PLAY_PAUSE', 'PLAY', 'PAUSE', 'STOP', 'REWIND', 'FORWARD', 'PREV', 'NEXT', 'APPS', 'CONTROL_CENTER', 'SCREENSAVER', 'SEARCH', 'ASSIST', 'CAPTIONS',
    ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map((n) => 'NUM_' + n), 'RED', 'GREEN', 'YELLOW', 'BLUE', 'DEL', 'ENTER'];
  const ordenar = (l) => [...l].sort((a, b) => (ORDEM.indexOf(a) + 1 || 99) - (ORDEM.indexOf(b) + 1 || 99));
  // infravermelho: as teclas de sempre e as que o usuário criou e ensinou (2.0.42)
  const teclasDe = (a, todas) => ordenar(a?.ir ? [...new Set([...teclasIr(a.layout), ...(a.aprendidas || [])])] : (a?.teclas || todas || []).filter((t) => NOMES[t])); // a Apple TV diz quais teclas entende
  // 2.0.42: figura por cima do botão (logo do canal…), guardada no servidor
  // a página do controle da box não tem cookie: a sessão vai no endereço (?t=), senão a figura não aparece lá
  const sessao = () => (typeof TOKEN === 'string' && TOKEN ? TOKEN : '');
  const urlFigura = (id) => '/api/controle/figuras/' + id + (sessao() ? '?t=' + encodeURIComponent(sessao()) : '');
  const figuraHtml = (id) => (id ? `<img class="supFig" src="${urlFigura(id)}" alt="" draggable="false">` : '');
  // nome de tecla nova para o infravermelho ("Netflix" → NETFLIX)
  const teclaDoNome = (t) => { const s = String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase().replace(/[^A-Z0-9]+/g, '_').replace(/^_+|_+$/g, ''); return (/^[A-Z]/.test(s) ? s : s ? 'T_' + s : '').slice(0, 20); };
  // envia a imagem escolhida; o servidor reduz e devolve o id
  async function enviarFigura(arquivo) {
    const r = await fetch('/api/controle/figuras', { method: 'POST', body: arquivo, headers: { 'content-type': arquivo.type || 'application/octet-stream', ...(sessao() ? { authorization: 'Bearer ' + sessao() } : {}) }, credentials: 'same-origin' });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(j.erro || 'Não deu para enviar a imagem');
    return j.figura;
  }
  const comandosDe = (b) => (b.comandos?.length ? b.comandos : [{ aparelho: b.aparelho, tecla: b.tecla, espera: 0 }]);
  const nomeTecla = (t) => NOMES[t] || t;
  const temArea = (i) => i.tipo === 'botao' || i.tipo === 'trackpad'; // ocupa a grade (a etiqueta fica solta por cima)
  const fimDos = (itens) => Math.max(0, ...itens.map((i) => (temArea(i) ? i.y + i.h : i.y + 0.6)));
  const SETAS = ['UP', 'DOWN', 'LEFT', 'RIGHT', 'OK'];
  const PASSO_DESLIZE = 36; // px de dedo por seta
  const TIRA = '<i class="supTira" data-tira title="Apagar" aria-label="Apagar">✕</i>';
  const fracao = (n) => (n % 1 ? (n > 1 ? Math.floor(n) : '') + '½' : String(n)); // 0,5 → ½; 1,5 → 1½
  const LARGURAS = [0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4], ALTURAS = [0.5, 1, 1.5, 2];

  function trackpadHtml(t, ctx) {
    const a = ctx.aparelho(t.aparelho);
    const faltam = a?.ir ? SETAS.filter((k) => !(a.aprendidas || []).includes(k)) : [];
    const dica = a ? `Trackpad · ${a.nome}${faltam.length ? ' (falta ensinar: ' + faltam.map(nomeTecla).join(', ') + ')' : ''}` : 'Trackpad de um aparelho que não existe mais';
    return `<div class="supTrack ${!a || faltam.length ? 'falta' : ''}" data-item="${t.id}" title="${h(dica)}" role="group" aria-label="${h(dica)}"
      style="left:${t.x * 25}%;width:calc(${t.w * 25}% - 6px);top:${t.y * LINHA}px;height:${t.h * LINHA - 6}px">
      <div class="tpAnel"><i class="tpL" data-l="UP"></i><i class="tpL" data-l="DOWN"></i><i class="tpL" data-l="LEFT"></i><i class="tpL" data-l="RIGHT"></i><i class="tpMeio" data-l="OK"></i></div>
      <span class="tpNome">${h(a?.nome || '?')}</span>${ctx.montando ? TIRA : ''}</div>`;
  }
  // gestos do trackpad (modo Usar)
  function ligarTrackpad(node, item, ctx) {
    const manda = (tecla) => {
      ctx.enviar({ aparelho: item.aparelho, tecla });
      const l = node.querySelector(`[data-l="${tecla}"]`);
      if (l) { l.classList.remove('aceso'); void l.offsetWidth; l.classList.add('aceso'); }
    };
    node.onpointerdown = (e) => {
      if (e.button > 0) return;
      e.preventDefault();
      try { node.setPointerCapture(e.pointerId); } catch {}
      const r = node.getBoundingClientRect();
      const nx = (e.clientX - r.left - r.width / 2) / (r.width / 2), ny = (e.clientY - r.top - r.height / 2) / (r.height / 2);
      // anel: os 25% de fora de cada lado; o lado é o da maior distância do meio
      const lado = Math.max(Math.abs(nx), Math.abs(ny)) <= 0.5 ? 'OK' : Math.abs(nx) > Math.abs(ny) ? (nx > 0 ? 'RIGHT' : 'LEFT') : (ny > 0 ? 'DOWN' : 'UP');
      let ax = e.clientX, ay = e.clientY, deslizou = false, segurou = false, rep = null;
      const espera = lado === 'OK' ? null : setTimeout(() => { segurou = true; manda(lado); rep = setInterval(() => manda(lado), 150); }, 450);
      const fim = () => { clearTimeout(espera); clearInterval(rep); node.onpointermove = node.onpointerup = node.onpointercancel = null; node.classList.remove('tocando'); };
      node.classList.add('tocando');
      node.onpointermove = (m) => {
        if (segurou) return;
        const dx = m.clientX - ax, dy = m.clientY - ay;
        if (!deslizou && Math.hypot(m.clientX - e.clientX, m.clientY - e.clientY) < 8) return;
        if (!deslizou) { deslizou = true; clearTimeout(espera); }
        if (Math.max(Math.abs(dx), Math.abs(dy)) < PASSO_DESLIZE) return;
        if (Math.abs(dx) > Math.abs(dy)) { manda(dx > 0 ? 'RIGHT' : 'LEFT'); ax += Math.sign(dx) * PASSO_DESLIZE; ay = m.clientY; }
        else { manda(dy > 0 ? 'DOWN' : 'UP'); ay += Math.sign(dy) * PASSO_DESLIZE; ax = m.clientX; }
      };
      node.onpointerup = () => { fim(); if (!deslizou && !segurou) manda(lado); };
      node.onpointercancel = fim;
    };
  }

  // ---------- desenho ----------
  function botaoHtml(b, ctx) {
    const cmds = comandosDe(b);
    const probs = cmds.map((c) => { const a = ctx.aparelho(c.aparelho); return !a ? 'sem' : a.ir && !(a.aprendidas || []).includes(c.tecla) ? 'falta' : ''; });
    const a = ctx.aparelho(b.aparelho), falta = probs.includes('falta');
    const cor = b.cor && b.cor !== 'destaque' ? `--c:${b.cor};` : '';
    const texto = b.icone || b.rotulo || nomeTecla(b.tecla);
    const fig = b.figura ? figuraHtml(b.figura) : '';
    const dica = cmds.length > 1
      ? `${cmds.length} comandos ${b.modo === 'junto' ? 'ao mesmo tempo' : 'em sequência'}: ` + cmds.map((c) => `${ctx.aparelho(c.aparelho)?.nome || '?'} · ${nomeTecla(c.tecla)}`).join(' → ')
      : `${a ? a.nome : 'Aparelho que não existe mais'} · ${nomeTecla(b.tecla)}${falta ? ' (ainda não ensinada)' : ''}`;
    const mini = b.w < 1 || b.h < 1 ? 'mini' : '';
    return `<button class="supB ${mini} ${cmds.length > 1 ? 'varios' : ''} ${b.cor === 'destaque' ? 'destaque' : ''} ${cor ? 'comCor' : ''} ${b.icone ? 'simbolo' : ''} ${probs.some(Boolean) ? 'falta' : ''} ${fig ? 'comFig' : ''}"
      data-item="${b.id}" ${cmds.length === 1 ? `data-f="${h(b.tecla)}"` : ''} title="${h(dica)}" style="left:${b.x * 25}%;width:calc(${b.w * 25}% - 6px);top:${b.y * LINHA}px;height:${b.h * LINHA - 6}px;${cor}">${fig || h(texto)}${fig && b.rotulo ? `<span class="supFigNome">${h(b.rotulo)}</span>` : ''}${cmds.length > 1 ? `<i class="supQtd">${cmds.length}</i>` : ''}${ctx.montando ? TIRA : ''}</button>`;
  }
  // ---------- Meus botões (2.0.43): ícones como os do iPhone, com o nome embaixo ----------
  const botoesEmOrdem = (s) => s.itens.filter((i) => i.tipo === 'botao').sort((a, b) => a.y - b.y || a.x - b.x);
  const sigla = (t) => String(t || '').trim().split(/\s+/).slice(0, 2).map((p) => [...p][0] || '').join('').toUpperCase();
  // o quadrado do ícone: a figura preenche; sem figura, a cor (com um leve degradê) e o símbolo ou as iniciais
  function rostoIcone(f) {
    const cor = f.cor === 'destaque' ? 'var(--acento)' : f.cor || (f.figura ? '#f0f0f3' : '#3a3f4b');
    if (f.figura) return `<span class="icoQ comFig ${f.encaixe === 'inteira' ? 'inteira' : ''}" style="--c:${cor}"><img src="${urlFigura(f.figura)}" alt="" draggable="false"></span>`;
    const txt = f.icone || sigla(f.rotulo) || nomeTecla(f.tecla) || '?';
    const escuro = f.cor === 'destaque' || claro(f.cor);
    return `<span class="icoQ ${escuro ? 'escuro' : ''}" style="--c:${cor}"><span class="icoT ${[...txt].length > 3 ? 'longo' : ''}">${h(txt)}</span></span>`;
  }
  function iconeHtml(b, ctx) {
    const cmds = comandosDe(b);
    const probs = cmds.map((c) => { const a = ctx.aparelho(c.aparelho); return !a ? 'sem' : a.ir && !(a.aprendidas || []).includes(c.tecla) ? 'falta' : ''; });
    const dica = (cmds.length > 1 ? `${cmds.length} comandos: ` : '') + cmds.map((c) => `${ctx.aparelho(c.aparelho)?.nome || '?'} · ${nomeTecla(c.tecla)}`).join(' → ');
    return `<button class="ico ${probs.some(Boolean) ? 'falta' : ''}" data-item="${b.id}" title="${h(dica)}">${rostoIcone(b)}${cmds.length > 1 ? `<i class="icoQtd">${cmds.length}</i>` : ''}
      <span class="icoNome">${h(b.rotulo || '')}</span>${ctx.montando ? TIRA : ''}</button>`;
  }
  function telaIcones(ctx) {
    const s = ctx.sup, bs = botoesEmOrdem(s);
    const barra = ctx.montando
      ? `<div class="supBarra"><b class="supNome">Meus botões</b><span class="espaco"></span><button class="b x" data-sup="apagar">Apagar todos</button><button class="b p" data-sup="pronto">Concluir</button></div>
         <p class="fraco supDica">Toque num ícone para editar (cor, figura, nome, comandos e posição); o ✕ apaga.</p>`
      : `<div class="supBarra"><b class="supNome">Meus botões</b><span class="espaco"></span><button class="b" data-sup="montar">Editar</button></div>`;
    return `<div class="super anexo icones ${ctx.montando ? 'montando' : ''}">${barra}
      <div class="icoGrade">${bs.map((b) => iconeHtml(b, ctx)).join('')}${ctx.montando || !bs.length ? `<button class="ico icoMais" data-sup="botao" title="Novo botão"><span class="icoQ"><span class="icoT">＋</span></span><span class="icoNome">Novo</span></button>` : ''}</div></div>`;
  }
  // grava a ordem dos ícones na grade (4 por linha), para os outros apps mostrarem na mesma ordem
  const ordenarIcones = (lista) => lista.forEach((b, i) => { b.x = i % COLUNAS; b.y = Math.floor(i / COLUNAS); b.w = 1; b.h = 1; });

  function tela(ctx) {
    const s = ctx.sup;
    if (s.anexo) return telaIcones(ctx);
    const fundo = Math.max(s.fundo === 'controle' ? 7 : s.anexo ? 1 : 3, fimDos(s.itens)) + (ctx.montando ? 1.5 : 0.3); // o desenho do controle é comprido
    const anexo = !!s.anexo; // botões extras do controle de um aparelho
    const barra = anexo ? (ctx.montando
      ? `<div class="supBarra"><button class="b p" data-sup="botao">＋ Botão</button><button class="b" data-sup="trackpad">＋ Trackpad</button><button class="b" data-sup="etiqueta">＋ Etiqueta</button>
          <span class="espaco"></span><button class="b x" data-sup="apagar">Apagar todos</button><button class="b p" data-sup="pronto">Concluir</button></div>
          <p class="fraco supDica">Botões a mais neste controle: uma tecla, um atalho com vários comandos (ex.: um canal) e, se quiser, uma figura. Arraste para mudar de lugar; toque para editar; o ✕ apaga.</p>`
      : `<div class="supBarra"><b class="supNome">Meus botões</b><span class="espaco"></span><button class="b" data-sup="montar">Editar</button></div>`)
      : ctx.montando
      ? `<div class="supBarra"><button class="b p" data-sup="botao">＋ Botão</button><button class="b" data-sup="trackpad">＋ Trackpad</button><button class="b" data-sup="etiqueta">＋ Etiqueta</button>
          <span class="supFundo">Fundo <button class="ficha ${s.fundo !== 'controle' ? 'sel' : ''}" data-sup="plano">Plano</button><button class="ficha ${s.fundo === 'controle' ? 'sel' : ''}" data-sup="controle">Controle</button></span>
          <span class="espaco"></span><button class="b" data-sup="nome">Renomear</button><button class="b x" data-sup="apagar">Apagar</button><button class="b p" data-sup="pronto">Concluir</button></div>
          <p class="fraco supDica">Arraste para mudar de lugar; toque num botão ou numa etiqueta para editar; o ✕ no canto apaga.</p>`
      : `<div class="supBarra"><b class="supNome">${h(s.nome)}</b><span class="espaco"></span><button class="b" data-sup="montar">Montar</button></div>`;
    const vazio = !s.itens.length ? `<p class="fraco supVazio">${anexo ? 'Nenhum botão a mais ainda. Toque em “＋ Botão”.' : ctx.montando ? 'Toque em “＋ Botão” para escolher um aparelho e uma tecla, ou em “＋ Trackpad”.' : 'Super controle vazio: toque em Montar.'}</p>` : '';
    return `<div class="super ${anexo ? 'anexo' : ''} ${ctx.montando ? 'montando' : ''} ${s.fundo === 'controle' ? 'fundoControle' : ''}">${barra}${vazio}
      <div class="supCorpo"><div class="supGrade" style="height:${fundo * LINHA}px">
        ${ctx.montando ? `<div class="supLinhas" style="background-size:12.5% ${LINHA / 2}px"></div>` : ''}
        ${s.itens.filter((i) => i.tipo === 'botao').map((b) => botaoHtml(b, ctx)).join('')}
        ${s.itens.filter((i) => i.tipo === 'trackpad').map((t) => trackpadHtml(t, ctx)).join('')}
        ${s.itens.filter((i) => i.tipo === 'etiqueta').map((e) => `<div class="supEtiqueta" data-item="${e.id}" style="left:${e.x * 25}%;top:${e.y * LINHA}px">${h(e.texto)}${ctx.montando ? TIRA : ''}</div>`).join('')}
      </div></div></div>`;
  }

  // ---------- uso e montagem ----------
  function ligar(el, ctx) {
    const s = ctx.sup;
    const grade = el.querySelector('.supGrade');
    el.querySelectorAll('[data-sup]').forEach((b) => b.onclick = () => acao(b.dataset.sup, ctx));
    if (s.anexo) {
      el.querySelectorAll('.icoGrade .ico[data-item]').forEach((b) => {
        const item = s.itens.find((i) => i.id === b.dataset.item);
        if (ctx.montando) {
          b.onclick = (e) => (e.target.closest('[data-tira]') ? apagarItem(item, ctx) : editar(item, ctx));
          return;
        }
        let timer;
        const parar = () => { clearTimeout(timer); clearInterval(timer); timer = null; b.classList.remove('apertado'); };
        b.onpointerdown = (e) => {
          e.preventDefault();
          b.classList.add('apertado');
          if (item.comandos?.length > 1) return ctx.apertar(item);
          ctx.enviar(item);
          if (REPETE.test(item.tecla)) timer = setTimeout(() => { timer = setInterval(() => ctx.enviar(item), 150); }, 450);
        };
        b.onpointerup = b.onpointerleave = b.onpointercancel = parar;
      });
      return;
    }
    if (!ctx.montando) {
      grade.querySelectorAll('.supB').forEach((b) => {
        const item = s.itens.find((i) => i.id === b.dataset.item);
        let timer;
        const parar = () => { clearTimeout(timer); clearInterval(timer); timer = null; b.classList.remove('apertado'); };
        b.onpointerdown = (e) => {
          e.preventDefault();
          b.classList.add('apertado');
          if (item.comandos?.length > 1) return ctx.apertar(item); // vários comandos: o servidor executa, sem repetir
          ctx.enviar(item);
          if (REPETE.test(item.tecla)) timer = setTimeout(() => { timer = setInterval(() => ctx.enviar(item), 150); }, 450);
        };
        b.onpointerup = b.onpointerleave = b.onpointercancel = parar;
      });
      grade.querySelectorAll('.supTrack').forEach((n) => ligarTrackpad(n, s.itens.find((i) => i.id === n.dataset.item), ctx));
      return;
    }
    // montar: o item acompanha o dedo (ou o mouse) livremente; um contorno mostra onde o botão vai se encaixar
    // (vermelho se lá já houver outro botão). Ao soltar, encaixa. Tocar sem arrastar edita.
    grade.querySelectorAll('[data-item]').forEach((node) => {
      const item = s.itens.find((i) => i.id === node.dataset.item);
      node.onpointerdown = (e) => {
        if (e.button > 0) return;
        e.preventDefault(); e.stopPropagation();
        if (e.target.closest('[data-tira]')) return apagarItem(item, ctx);
        try { node.setPointerCapture(e.pointerId); } catch {}
        const r = grade.getBoundingClientRect(), col = r.width / COLUNAS;
        const x0 = e.clientX, y0 = e.clientY;
        let andou = false, nx = item.x, ny = item.y, alvo = null;
        const limpar = () => { node.onpointermove = node.onpointerup = node.onpointercancel = null; node.classList.remove('arrastando'); node.style.transform = ''; alvo?.remove(); };
        node.onpointermove = (m) => {
          const dx = m.clientX - x0, dy = m.clientY - y0;
          if (!andou && Math.hypot(dx, dy) < 5) return;
          if (!andou) {
            andou = true; node.classList.add('arrastando');
            if (temArea(item)) { alvo = document.createElement('div'); alvo.className = 'supAlvo'; grade.appendChild(alvo); }
          }
          node.style.transform = `translate(${dx}px,${dy}px)`;
          const maxY = fimDos(s.itens) + 2;
          if (temArea(item)) {
            nx = Math.max(0, Math.min(COLUNAS - item.w, Math.round((item.x + dx / col) * 2) / 2));
            ny = Math.max(0, Math.min(maxY, Math.round((item.y + dy / LINHA) * 2) / 2));
            Object.assign(alvo.style, { left: nx * 25 + '%', width: `calc(${item.w * 25}% - 6px)`, top: ny * LINHA + 'px', height: item.h * LINHA - 6 + 'px' });
            alvo.classList.toggle('ruim', sobrepoe(s.itens, { ...item, x: nx, y: ny }));
          } else {
            nx = Math.max(0, Math.min(COLUNAS - 0.5, Math.round((item.x + dx / col) * 20) / 20));
            ny = Math.max(0, Math.min(maxY, Math.round((item.y + dy / LINHA) * 20) / 20));
          }
        };
        node.onpointercancel = () => limpar();
        node.onpointerup = () => {
          limpar();
          if (!andou) return editar(item, ctx);
          if (temArea(item) && sobrepoe(s.itens, { ...item, x: nx, y: ny })) { ctx.aviso('Esse lugar já tem outro botão.'); return; }
          if (nx === item.x && ny === item.y) return;
          item.x = nx; item.y = ny;
          node.style.left = nx * 25 + '%'; node.style.top = ny * LINHA + 'px';
          ctx.salvar({ itens: s.itens });
        };
      };
    });
  }
  const sobrepoe = (itens, b) => itens.some((o) => temArea(o) && o.id !== b.id && b.x < o.x + o.w && o.x < b.x + b.w && b.y < o.y + o.h && o.y < b.y + b.h);
  // primeiro lugar livre da grade para um botão w×h, de cima para baixo
  function lugarLivre(itens, w, hh) {
    for (let y = 0; y < 80; y += 0.5) for (let x = 0; x + w <= COLUNAS; x += 0.5) if (!sobrepoe(itens, { id: '_', x, y, w, h: hh })) return { x, y };
    return { x: 0, y: 0 };
  }

  function apagarItem(item, ctx) {
    const s = ctx.sup;
    const qual = item.tipo === 'etiqueta' ? `a etiqueta “${item.texto}”` : item.tipo === 'trackpad' ? 'o trackpad' : `o botão “${item.icone || item.rotulo || nomeTecla(item.tecla)}”`;
    if (!confirm(`Apagar ${qual}${s.anexo ? '' : ' do super controle'}?`)) return;
    s.itens = s.itens.filter((i) => i.id !== item.id);
    return ctx.salvar({ itens: s.itens });
  }

  async function acao(qual, ctx) {
    const s = ctx.sup;
    if (qual === 'montar') return ctx.montar(true);
    if (qual === 'pronto') return ctx.montar(false);
    if (qual === 'plano' || qual === 'controle') return (s.fundo || 'plano') === qual ? undefined : ctx.salvar({ fundo: qual });
    if (qual === 'botao') return editar(null, ctx);
    if (qual === 'etiqueta') return editarEtiqueta(null, ctx);
    if (qual === 'trackpad') return editarTrackpad(null, ctx);
    if (qual === 'nome') {
      janela(ctx, `<h3>Nome do super controle</h3><label class="campo"><input id="supN" maxlength="40" value="${h(s.nome)}"></label>`,
        (j) => { const n = j.querySelector('#supN').value.trim(); if (!n) return false; return ctx.salvar({ nome: n }); });
      return;
    }
    if (qual === 'apagar') {
      if (!confirm(s.anexo ? 'Apagar todos os botões a mais deste controle? As teclas ensinadas continuam como estão.' : `Apagar o super controle “${s.nome}”? Os aparelhos e as teclas ensinadas continuam como estão.`)) return;
      return ctx.apagar();
    }
  }

  // janela simples sobre o painel; aoOk devolve false para continuar aberta
  // 2.0.44: ajuste manual da figura no ícone, como a foto de perfil: arrastar para posicionar, aproximar ou afastar
  // (até caber inteira, sobrando a cor do ícone em volta). Devolve o quadrado pronto (PNG 512×512) e o ajuste usado,
  // guardado no botão para reabrir no mesmo ponto. z: 1 = cobre o quadrado; x, y: centro da figura, em frações do lado.
  function ajustarFigura(el, url, ajuste, cor) {
    return new Promise((pronto) => {
      const img = new Image();
      img.onload = () => {
        const w = img.naturalWidth, hh = img.naturalHeight;
        const zMin = Math.min(w, hh) / Math.max(w, hh), zMax = 5;
        let z = Math.min(zMax, Math.max(zMin, ajuste?.z ?? 1)), x = ajuste?.x ?? 0, y = ajuste?.y ?? 0;
        const o = document.createElement('div');
        o.className = 'ajFig';
        o.innerHTML = `<div class="ajCaixa"><h3>Ajustar a figura</h3>
          <p class="fraco">Arraste para posicionar; aproxime ou afaste com a barra, a rodinha do mouse ou dois dedos.</p>
          <div class="ajArea" style="--c:${cor || '#3a3f4b'}"><img alt="" draggable="false"><div class="ajMolde"></div></div>
          <div class="ajZoom"><span>－</span><input type="range" min="0" max="1000" aria-label="Aproximar"><span>＋</span></div>
          <div class="supAcoes"><button class="b" data-aj="centro">Centralizar</button><button class="b" data-aj="inteira">Inteira</button><span class="espaco"></span>
            <button class="b" data-aj="cancelar">Cancelar</button><button class="b p" data-aj="ok">Usar</button></div></div>`;
        el.appendChild(o);
        const area = o.querySelector('.ajArea'), im = o.querySelector('.ajArea img'), barra = o.querySelector('input');
        im.src = url;
        const lado = () => area.clientWidth * 0.8; // o molde do ícone ocupa 80% da área (o resto mostra a sobra, escurecida)
        const meio = () => area.clientWidth / 2;
        // posição em escala logarítmica na barra: o meio do caminho fica natural
        const zDe = (v) => zMin * Math.pow(zMax / zMin, v / 1000), vDe = (zz) => Math.round(1000 * Math.log(zz / zMin) / Math.log(zMax / zMin));
        const limitar = () => { z = Math.min(zMax, Math.max(zMin, z)); const m = 0.5 + 0.5 * z * Math.max(w, hh) / Math.min(w, hh); x = Math.max(-m, Math.min(m, x)); y = Math.max(-m, Math.min(m, y)); };
        const desenhar = () => {
          limitar();
          const L = lado(), esc = (L / Math.min(w, hh)) * z;
          Object.assign(im.style, { width: w * esc + 'px', height: hh * esc + 'px', left: meio() + x * L - (w * esc) / 2 + 'px', top: meio() + y * L - (hh * esc) / 2 + 'px' });
          barra.value = vDe(z);
        };
        barra.oninput = () => { z = zDe(+barra.value); desenhar(); };
        const dedos = new Map(); let ini = null;
        area.addEventListener('pointerdown', (e) => {
          area.setPointerCapture(e.pointerId); dedos.set(e.pointerId, { x: e.clientX, y: e.clientY });
          ini = { x, y, z, d: dedos.size === 2 ? dist() : 0, p: { x: e.clientX, y: e.clientY } };
        });
        const dist = () => { const [a, b] = [...dedos.values()]; return Math.hypot(a.x - b.x, a.y - b.y); };
        area.addEventListener('pointermove', (e) => {
          if (!dedos.has(e.pointerId) || !ini) return;
          dedos.set(e.pointerId, { x: e.clientX, y: e.clientY });
          if (dedos.size >= 2 && ini.d) { z = ini.z * dist() / ini.d; }
          else if (dedos.size === 1) { x = ini.x + (e.clientX - ini.p.x) / lado(); y = ini.y + (e.clientY - ini.p.y) / lado(); }
          desenhar();
        });
        const soltar = (e) => { dedos.delete(e.pointerId); const r = [...dedos.values()][0]; ini = r ? { x, y, z, d: 0, p: r } : null; };
        area.addEventListener('pointerup', soltar); area.addEventListener('pointercancel', soltar);
        area.addEventListener('wheel', (e) => { e.preventDefault(); z *= Math.exp(-e.deltaY / 400); desenhar(); }, { passive: false });
        const fim = (v) => { o.remove(); pronto(v); };
        o.querySelector('[data-aj=centro]').onclick = () => { x = 0; y = 0; desenhar(); };
        o.querySelector('[data-aj=inteira]').onclick = () => { x = 0; y = 0; z = zMin; desenhar(); };
        o.querySelector('[data-aj=cancelar]').onclick = () => fim(null);
        o.querySelector('[data-aj=ok]').onclick = () => {
          const L = 512, c = document.createElement('canvas'); c.width = c.height = L;
          const esc = (L / Math.min(w, hh)) * z;
          c.getContext('2d').drawImage(img, L / 2 + x * L - (w * esc) / 2, L / 2 + y * L - (hh * esc) / 2, w * esc, hh * esc);
          c.toBlob((b) => fim(b ? { blob: b, ajuste: { z: +z.toFixed(4), x: +x.toFixed(4), y: +y.toFixed(4) } } : null), 'image/png');
        };
        requestAnimationFrame(desenhar);
      };
      img.onerror = () => pronto(null);
      img.src = url;
    });
  }

  function janela(ctx, html, aoOk, extra) {
    ctx.el.querySelector('.supJanela')?.remove();
    const j = document.createElement('div');
    j.className = 'supJanela';
    j.innerHTML = `<div class="supCaixa">${html}<div class="supAcoes">${extra?.apagar ? '<button class="b x" data-j="apagar">Apagar</button>' : ''}<span class="espaco"></span>
      <button class="b" data-j="cancelar">Cancelar</button><button class="b p" data-j="ok">${extra?.ok || 'Salvar'}</button></div></div>`;
    ctx.el.appendChild(j);
    // o painel rola (botões extras embaixo de um controle comprido): a janela fica sobre a parte que está à vista
    if (ctx.el.scrollTop) Object.assign(j.style, { top: ctx.el.scrollTop + 'px', bottom: 'auto', height: ctx.el.clientHeight + 'px' });
    j.querySelector('[data-j=cancelar]').onclick = () => j.remove();
    j.querySelector('[data-j=ok]').onclick = async () => { if (await aoOk(j) !== false) j.remove(); };
    j.querySelector('[data-j=apagar]')?.addEventListener('click', async () => { j.remove(); await extra.apagar(); });
    j.addEventListener('pointerdown', (e) => { if (e.target === j) j.remove(); });
    return j;
  }

  function editarEtiqueta(item, ctx) {
    const s = ctx.sup;
    janela(ctx, `<h3>${item ? 'Etiqueta' : 'Nova etiqueta'}</h3>
      <label class="campo"><span>Texto sobre um grupo de botões (ex.: TV da Sala, Claro TV)</span><input id="supT" maxlength="40" value="${h(item?.texto || '')}"></label>`,
    (j) => {
      const texto = j.querySelector('#supT').value.trim();
      if (!texto) return false;
      if (item) item.texto = texto;
      else s.itens.push({ id: novoId(), tipo: 'etiqueta', texto, x: 0, y: fimDos(s.itens) });
      return ctx.salvar({ itens: s.itens });
    }, { ok: item ? 'Salvar' : 'Acrescentar', apagar: item && (() => { s.itens = s.itens.filter((i) => i !== item); return ctx.salvar({ itens: s.itens }); }) });
    setTimeout(() => ctx.el.querySelector('#supT')?.focus());
  }

  function editarTrackpad(item, ctx) {
    const s = ctx.sup, aparelhos = ctx.aparelhos();
    if (!aparelhos.length) return ctx.aviso('Adicione um aparelho antes (aba Aparelhos).');
    const f = item ? { ...item } : { aparelho: aparelhos[0].id, w: 3, h: 3 };
    let j;
    const desenharJanela = () => {
      const a = ctx.aparelho(f.aparelho);
      const faltam = a?.ir ? SETAS.filter((k) => !(a.aprendidas || []).includes(k)) : [];
      j = janela(ctx, `<h3>${item ? 'Trackpad' : 'Novo trackpad'}</h3>
        <p class="fraco supAjuda">Como o do Apple Remote: deslize para mover a seleção (uma seta a cada pedacinho), toque no meio para OK e na borda para a seta daquele lado (segurando, repete).</p>
        <label class="campo"><span>Aparelho</span><select id="supAp">${aparelhos.map((x) => `<option value="${x.id}" ${x.id === f.aparelho ? 'selected' : ''}>${h(x.nome)}${x.ir ? ' (infravermelho)' : ''}</option>`).join('')}</select></label>
        ${faltam.length ? `<p class="fraco">Falta ensinar a ${h(a.nome)}: ${faltam.map(nomeTecla).join(', ')}. Ensine no controle dele (aba Aparelhos › Controlar › Ensinar teclas).</p>` : ''}
        <div class="supLinha"><span>Largura</span>${[2, 3, 4].map((n) => `<button class="ficha ${f.w === n ? 'sel' : ''}" data-w="${n}">${n}</button>`).join('')}</div>
        <div class="supLinha"><span>Altura</span>${[2, 3, 4, 5, 6].map((n) => `<button class="ficha ${f.h === n ? 'sel' : ''}" data-h="${n}">${n}</button>`).join('')}</div>`,
      () => {
        const novo = { id: item?.id || novoId(), tipo: 'trackpad', aparelho: f.aparelho, w: f.w, h: f.h, x: item?.x ?? 0, y: item?.y ?? 0 };
        const outros = s.itens.filter((i) => i.id !== novo.id);
        if (novo.x + novo.w > COLUNAS) novo.x = COLUNAS - novo.w;
        if (!item || sobrepoe(outros, novo)) Object.assign(novo, lugarLivre(outros, novo.w, novo.h));
        s.itens = item ? s.itens.map((i) => (i.id === novo.id ? novo : i)) : [...s.itens, novo];
        return ctx.salvar({ itens: s.itens });
      }, { ok: item ? 'Salvar' : 'Acrescentar', apagar: item && (() => { s.itens = s.itens.filter((i) => i.id !== item.id); return ctx.salvar({ itens: s.itens }); }) });
      j.querySelector('#supAp').onchange = (e) => { f.aparelho = e.target.value; desenharJanela(); };
      j.querySelectorAll('[data-w]').forEach((b) => b.onclick = () => { f.w = +b.dataset.w; desenharJanela(); });
      j.querySelectorAll('[data-h]').forEach((b) => b.onclick = () => { f.h = +b.dataset.h; desenharJanela(); });
    };
    desenharJanela();
  }

  function editar(item, ctx) {
    if (item?.tipo === 'etiqueta') return editarEtiqueta(item, ctx);
    if (item?.tipo === 'trackpad') return editarTrackpad(item, ctx);
    const s = ctx.sup, aparelhos = ctx.aparelhos();
    if (!aparelhos.length) return ctx.aviso('Adicione um aparelho antes (aba Aparelhos).');
    const inicial = (s.anexo && ctx.aparelho(s.anexo)) ? s.anexo : aparelhos[0].id;
    const f = item ? { ...item, forma: item.icone ? 'simbolo' : 'nome' } : { aparelho: inicial, tecla: '', rotulo: '', icone: '', cor: '', w: 1, h: 1, forma: 'simbolo' };
    // vários comandos: a lista de passos (o primeiro é o aparelho/tecla do botão)
    f.multi = !!(item?.comandos?.length > 1);
    f.comandos = f.multi ? item.comandos.map((c) => ({ ...c })) : [{ aparelho: f.aparelho, tecla: f.tecla, espera: 0 }];
    f.modo = item?.modo || 'sequencia';
    // 0,1 s de cada vez até 1 s; depois, 0,5 s (até 10 s)
    const passoEspera = (v, dir) => Math.max(0, Math.min(10000, v + dir * ((dir > 0 ? v >= 1000 : v > 1000) ? 500 : 100)));
    const ico = !!s.anexo; // Meus botões: ícone com o nome embaixo
    if (ico) { f.pos = item ? botoesEmOrdem(s).findIndex((b) => b.id === item.id) : botoesEmOrdem(s).length; }
    const sugerir = (t) => { // símbolo e cor sugeridos pela tecla (dá para trocar)
      if (ico) { if (COR_DA_TECLA[t] && !f.cor) f.cor = COR_DA_TECLA[t]; return; }
      if (SIMBOLO_DA_TECLA[t] && (!f.icone || SIMBOLOS.some(([x]) => x === f.icone))) f.icone = SIMBOLO_DA_TECLA[t];
      if (!SIMBOLO_DA_TECLA[t] && f.forma === 'simbolo' && !f.icone) f.forma = 'nome';
      if (COR_DA_TECLA[t] && !f.cor) f.cor = COR_DA_TECLA[t];
    };
    let j, novoRotulo = '';
    const lerNome = () => { const r = j?.querySelector('#supR'); if (r) f.rotulo = r.value; };
    const pedirTecla = () => {
      const n = prompt('Nome da tecla nova (como está no controle original, ex.: Netflix, Gravações):', '');
      const t = teclaDoNome(n);
      if (n && !t) ctx.aviso('Use letras e números no nome da tecla.');
      if (t) novoRotulo = String(n).trim().slice(0, 24);
      return t;
    };
    const desenharJanela = () => {
      const a = ctx.aparelho(f.aparelho);
      const teclas = teclasDe(a, ctx.teclas());
      const t1 = f.multi ? f.comandos[0]?.tecla : f.tecla;
      const previa = f.figura ? figuraHtml(f.figura) + (f.forma === 'nome' && f.rotulo ? `<span class="supFigNome">${h(f.rotulo)}</span>` : '')
        : h(f.forma === 'simbolo' ? (f.icone || '?') : (f.rotulo || nomeTecla(t1) || '?'));
      const novaTecla = (ap, i) => (ap?.ir ? `<option value="+nova">＋ Tecla nova…</option>` : '');
      const opcoesAp = (sel) => aparelhos.map((x) => `<option value="${x.id}" ${x.id === sel ? 'selected' : ''}>${h(x.nome)}${x.ir ? ' (infravermelho)' : ''}</option>`).join('');
      const seq = f.modo !== 'junto';
      const passos = f.comandos.map((c, i) => {
        const ap = ctx.aparelho(c.aparelho);
        const ts = teclasDe(ap, ctx.teclas());
        return `<li class="supPasso"><b class="supN">${i + 1}</b>
          <div class="supPassoCampos"><select data-pa="${i}" aria-label="Aparelho do comando ${i + 1}">${opcoesAp(c.aparelho)}</select>
          <select data-pt="${i}" aria-label="Tecla do comando ${i + 1}"><option value="">Escolha a tecla…</option>${ts.map((t) => `<option value="${t}" ${c.tecla === t ? 'selected' : ''}>${h(nomeTecla(t))}${ap?.ir && !(ap.aprendidas || []).includes(t) ? ' (não ensinada)' : ''}</option>`).join('')}${c.tecla && !ts.includes(c.tecla) ? `<option value="${h(c.tecla)}" selected>${h(nomeTecla(c.tecla))} (não ensinada)</option>` : ''}${novaTecla(ap, i)}</select>
          ${seq && i ? `<div class="supEspera"><span>Esperar antes</span><button class="ficha" data-em="${i}" aria-label="Menos tempo">−</button><b>${(c.espera / 1000).toFixed(1).replace('.', ',')} s</b><button class="ficha" data-ep="${i}" aria-label="Mais tempo">＋</button></div>` : ''}</div>
          <div class="supMover"><button class="ficha" data-sobe="${i}" ${i ? '' : 'disabled'} aria-label="Subir">↑</button><button class="ficha" data-desce="${i}" ${i < f.comandos.length - 1 ? '' : 'disabled'} aria-label="Descer">↓</button><button class="ficha" data-tira="${i}" ${f.comandos.length > 2 ? '' : 'disabled'} aria-label="Tirar">✕</button></div></li>`;
      }).join('');
      const html = `<h3>${item ? 'Botão' : 'Novo botão'}</h3>
        ${ico ? `<div class="supPrevia icoPrevia">${iconeHtml({ ...f, id: '_', comandos: f.multi ? f.comandos : null }, { ...ctx, montando: false })}</div>` : ''}
        <div class="supLinha"><span>Comandos</span><button class="ficha ${f.multi ? '' : 'sel'}" data-multi="0">Um</button><button class="ficha ${f.multi ? 'sel' : ''}" data-multi="1">Vários</button></div>
        ${f.multi ? `<div class="supLinha"><span>Como</span><button class="ficha ${seq ? 'sel' : ''}" data-modo="sequencia">Em sequência</button><button class="ficha ${seq ? '' : 'sel'}" data-modo="junto">Ao mesmo tempo</button></div>
          <p class="fraco supAjuda">${seq ? 'Um depois do outro, na ordem da lista; “Esperar antes” dá tempo ao aparelho (ex.: ligar a TV e esperar 3 s antes de trocar a entrada).' : 'Todos ao mesmo tempo (ex.: ligar a TV e o receptor juntos).'}</p>
          <ol class="supPassos">${passos}</ol>${f.comandos.length < 12 ? '<button class="b" data-mais>＋ Comando</button>' : ''}`
        : `<label class="campo"><span>Aparelho</span><select id="supAp">${opcoesAp(f.aparelho)}</select></label>
        <div class="supRotulo">Tecla</div>
        <div class="supTeclas">${[...teclas, ...(f.tecla && !teclas.includes(f.tecla) ? [f.tecla] : [])].map((t) => `<button class="${f.tecla === t ? 'sel' : ''} ${a?.ir && !(a.aprendidas || []).includes(t) ? 'falta' : ''}" data-t="${t}">${h(nomeTecla(t))}</button>`).join('')}${a?.ir ? '<button data-nova>＋ Tecla nova</button>' : ''}</div>
        ${a?.ir ? '<p class="fraco">As tracejadas ainda não foram ensinadas a esse aparelho: ensine no controle dele antes de usar (com “Ensinar teclas”, toque no botão aqui e aperte a tecla no controle original). “Tecla nova” cria uma tecla que o controle tem e esta tela não.</p>' : ''}`}
        ${ico ? `<label class="campo"><span>Nome embaixo do ícone</span><input id="supR" maxlength="24" value="${h(f.rotulo)}" placeholder="Ex.: Globo, Netflix"></label>
          <div class="supRotulo">Símbolo no ícone (sem figura)</div>
          <div class="supSimbolos"><button class="${!f.icone ? 'sel' : ''}" data-s="" title="Iniciais do nome">Aa</button>${SIMBOLOS.map(([x, n]) => `<button class="${f.icone === x ? 'sel' : ''}" data-s="${h(x)}" title="${h(n)}">${h(x)}</button>`).join('')}</div>` : `
        <div class="supLinha"><span>Mostrar</span><button class="ficha ${f.forma === 'simbolo' ? 'sel' : ''}" data-forma="simbolo">Símbolo</button><button class="ficha ${f.forma === 'nome' ? 'sel' : ''}" data-forma="nome">Nome</button></div>
        ${f.forma === 'simbolo' ? `<div class="supSimbolos">${SIMBOLOS.map(([x, n]) => `<button class="${f.icone === x ? 'sel' : ''}" data-s="${h(x)}" title="${h(n)}">${h(x)}</button>`).join('')}</div>`
          : `<label class="campo"><span>Nome no botão</span><input id="supR" maxlength="24" value="${h(f.rotulo)}" placeholder="Ex.: Volume da TV"></label>`}`}
        <div class="supLinha supFigLinha"><span>Figura</span>${f.figura ? figuraHtml(f.figura) : ''}<button class="ficha" data-fig>${f.figura ? 'Trocar' : 'Escolher imagem…'}</button>${ico && f.figura ? '<button class="ficha" data-ajfig>Ajustar…</button>' : ''}${f.figura ? '<button class="ficha" data-semfig>Tirar</button>' : ''}<input type="file" accept="image/*" data-figarq hidden></div>
        ${f.figura ? '' : `<p class="fraco supAjuda">Opcional: ${ico ? 'uma imagem que preenche o ícone' : 'uma imagem por cima do botão para reconhecê-lo'} (ex.: o logo do canal). Vale em todos os aparelhos.</p>`}
        <div class="supLinha supCores"><span>Cor</span>${CORES.map(([v, n]) => `<button class="supCor ${f.cor === v ? 'sel' : ''}" data-cor="${v}" title="${n}" style="${v && v !== 'destaque' ? '--sw:' + v : ''}">${v === 'destaque' ? '★' : v ? '' : 'A'}</button>`).join('')}
          <label class="supCor supCorLivre ${f.cor && f.cor !== 'destaque' && !CORES.some(([v]) => v === f.cor) ? 'sel' : ''}" title="Outra cor" style="${f.cor && f.cor !== 'destaque' && !CORES.some(([v]) => v === f.cor) ? '--cl:' + f.cor : ''}">…<input type="color" data-corlivre value="${/^#[0-9a-f]{6}$/i.test(f.cor || '') ? f.cor : '#3e63dd'}"></label></div>
        ${ico ? `<div class="supLinha"><span>Posição</span><button class="ficha" data-pos="-1" ${f.pos > 0 ? '' : 'disabled'}>◀ Antes</button><b>${f.pos + 1}º</b><button class="ficha" data-pos="1" ${f.pos < botoesEmOrdem(s).length - (item ? 1 : 0) ? '' : 'disabled'}>Depois ▶</button></div>` : `
        <div class="supLinha"><span>Largura</span>${LARGURAS.map((n) => `<button class="ficha ${f.w === n ? 'sel' : ''}" data-w="${n}">${fracao(n)}</button>`).join('')}</div>
        <div class="supLinha"><span>Altura</span>${ALTURAS.map((n) => `<button class="ficha ${f.h === n ? 'sel' : ''}" data-h="${n}">${fracao(n)}</button>`).join('')}</div>
        <div class="supPrevia"><button class="supB ${f.w < 1 || f.h < 1 ? 'mini' : ''} ${f.cor === 'destaque' ? 'destaque' : ''} ${f.cor && f.cor !== 'destaque' ? 'comCor' : ''} ${f.forma === 'simbolo' ? 'simbolo' : ''} ${f.figura ? 'comFig' : ''}" style="position:static;width:${f.w * 64}px;height:${f.h * LINHA - 6}px;${f.cor && f.cor !== 'destaque' ? '--c:' + f.cor : ''}" tabindex="-1">${previa}</button></div>`}`;
      const rolagem = j?.querySelector('.supCaixa')?.scrollTop || 0;
      j = janela(ctx, html, () => {
        lerNome();
        if (f.multi) {
          const vazio = f.comandos.findIndex((c) => !c.tecla);
          if (vazio >= 0) { ctx.aviso(`Escolha a tecla do comando ${vazio + 1}.`); return false; }
          if (f.comandos.length < 2) f.multi = false;
          f.aparelho = f.comandos[0].aparelho; f.tecla = f.comandos[0].tecla;
        }
        if (!f.tecla) { ctx.aviso('Escolha a tecla.'); return false; }
        if (ico) {
          const novo = { id: item?.id || novoId(), tipo: 'botao', aparelho: f.aparelho, tecla: f.tecla,
            ...(f.multi ? { comandos: f.comandos.map((c, i) => ({ aparelho: c.aparelho, tecla: c.tecla, espera: i ? c.espera : 0 })), modo: f.modo } : {}),
            rotulo: (f.rotulo || '').trim(), icone: f.icone || '', cor: f.cor, w: 1, h: 1, x: 0, y: 0, ...(f.figura ? { figura: f.figura, ...(f.encaixe === 'inteira' ? { encaixe: 'inteira' } : {}), ...(f.figuraOrig ? { figuraOrig: f.figuraOrig, ajuste: f.ajuste } : {}) } : {}) };
          const lista = botoesEmOrdem(s).filter((b) => b.id !== novo.id);
          lista.splice(Math.max(0, Math.min(lista.length, f.pos)), 0, novo);
          ordenarIcones(lista);
          s.itens = [...lista, ...s.itens.filter((i) => i.tipo !== 'botao')];
          return ctx.salvar({ itens: s.itens });
        }
        if (f.forma === 'simbolo' && !f.icone) f.forma = 'nome';
        const novo = { id: item?.id || novoId(), tipo: 'botao', aparelho: f.aparelho, tecla: f.tecla,
          ...(f.multi ? { comandos: f.comandos.map((c, i) => ({ aparelho: c.aparelho, tecla: c.tecla, espera: i ? c.espera : 0 })), modo: f.modo } : {}), rotulo: f.forma === 'nome' ? f.rotulo.trim() : '', icone: f.forma === 'simbolo' ? f.icone : '', cor: f.cor, w: f.w, h: f.h, x: item?.x ?? 0, y: item?.y ?? 0, ...(f.figura ? { figura: f.figura } : {}) };
        const outros = s.itens.filter((i) => i.id !== novo.id);
        if (novo.x + novo.w > COLUNAS) novo.x = COLUNAS - novo.w;
        if (!item || sobrepoe(outros, novo)) Object.assign(novo, lugarLivre(outros, novo.w, novo.h));
        s.itens = item ? s.itens.map((i) => (i.id === novo.id ? novo : i)) : [...s.itens, novo];
        return ctx.salvar({ itens: s.itens });
      }, { ok: item ? 'Salvar' : 'Acrescentar', apagar: item && (() => { s.itens = s.itens.filter((i) => i.id !== item.id); return ctx.salvar({ itens: s.itens }); }) });
      j.querySelector('.supCaixa').scrollTop = rolagem;
      j.querySelector('#supAp')?.addEventListener('change', (e) => { lerNome(); f.aparelho = e.target.value; f.tecla = ''; desenharJanela(); });
      j.querySelectorAll('[data-multi]').forEach((b) => b.onclick = () => {
        lerNome();
        const m = b.dataset.multi === '1';
        if (m === f.multi) return;
        if (m) {
          f.comandos = [{ aparelho: f.aparelho, tecla: f.tecla, espera: 0 }];
          if (f.comandos.length < 2) f.comandos.push({ aparelho: f.aparelho, tecla: '', espera: 500 });
        } else { f.aparelho = f.comandos[0].aparelho; f.tecla = f.comandos[0].tecla; }
        f.multi = m; desenharJanela();
      });
      j.querySelectorAll('[data-modo]').forEach((b) => b.onclick = () => { lerNome(); f.modo = b.dataset.modo; desenharJanela(); });
      j.querySelectorAll('[data-pa]').forEach((x) => x.onchange = () => { lerNome(); const c = f.comandos[+x.dataset.pa]; c.aparelho = x.value; c.tecla = ''; desenharJanela(); });
      j.querySelectorAll('[data-pt]').forEach((x) => x.onchange = () => {
        lerNome(); const i = +x.dataset.pt;
        if (x.value === '+nova') { const t = pedirTecla(); f.comandos[i].tecla = t || f.comandos[i].tecla; return desenharJanela(); }
        f.comandos[i].tecla = x.value; if (!i) sugerir(x.value); desenharJanela();
      });
      j.querySelector('[data-nova]')?.addEventListener('click', () => { lerNome(); const t = pedirTecla(); if (t) { f.tecla = t; if (f.forma === 'simbolo') { f.forma = 'nome'; f.rotulo ||= novoRotulo; } } desenharJanela(); });
      const arq = j.querySelector('[data-figarq]');
      j.querySelector('[data-fig]').onclick = () => arq.click();
      arq.onchange = async () => {
        const x = arq.files?.[0]; if (!x) return;
        lerNome();
        const b = j.querySelector('[data-fig]'); b.textContent = 'Enviando…'; b.disabled = true;
        try {
          const id = await enviarFigura(x);
          if (ico) await ajustar(id, null); else f.figura = id;
        } catch (e) { ctx.aviso(e.message, 6000); }
        desenharJanela();
      };
      // 2.0.44: ícone com figura: abre o ajuste (a original fica guardada para reajustar depois sem perder qualidade)
      const ajustar = async (orig, aj) => {
        const cor = f.cor && f.cor !== 'destaque' ? f.cor : f.cor === 'destaque' ? 'var(--acento)' : '#3a3f4b';
        const r = await ajustarFigura(ctx.el, urlFigura(orig), aj, cor);
        if (!r) { if (!f.figura) { f.figura = orig; delete f.figuraOrig; delete f.ajuste; } return; }
        f.figura = await enviarFigura(r.blob); f.figuraOrig = orig; f.ajuste = r.ajuste; delete f.encaixe;
      };
      j.querySelector('[data-ajfig]')?.addEventListener('click', async () => {
        lerNome();
        try { await ajustar(f.figuraOrig || f.figura, f.figuraOrig ? f.ajuste : (f.encaixe === 'inteira' ? { z: 0 } : null)); } catch (e) { ctx.aviso(e.message, 6000); }
        desenharJanela();
      });
      j.querySelector('[data-semfig]')?.addEventListener('click', () => { lerNome(); delete f.figura; delete f.figuraOrig; delete f.ajuste; desenharJanela(); });
      j.querySelectorAll('[data-em],[data-ep]').forEach((x) => x.onclick = () => { lerNome(); const c = f.comandos[+(x.dataset.em ?? x.dataset.ep)]; c.espera = passoEspera(c.espera, x.dataset.ep !== undefined ? 1 : -1); desenharJanela(); });
      const trocar = (i, k) => { lerNome(); [f.comandos[i], f.comandos[k]] = [f.comandos[k], f.comandos[i]]; if (!i || !k) sugerir(f.comandos[0].tecla); desenharJanela(); };
      j.querySelectorAll('[data-sobe]').forEach((x) => x.onclick = () => trocar(+x.dataset.sobe, +x.dataset.sobe - 1));
      j.querySelectorAll('[data-desce]').forEach((x) => x.onclick = () => trocar(+x.dataset.desce, +x.dataset.desce + 1));
      j.querySelectorAll('[data-tira]').forEach((x) => x.onclick = () => { lerNome(); f.comandos.splice(+x.dataset.tira, 1); desenharJanela(); });
      j.querySelector('[data-mais]')?.addEventListener('click', () => { lerNome(); const u = f.comandos[f.comandos.length - 1]; f.comandos.push({ aparelho: u.aparelho, tecla: '', espera: 500 }); desenharJanela(); });
      j.querySelectorAll('[data-t]').forEach((b) => b.onclick = () => {
        lerNome(); f.tecla = b.dataset.t;
        sugerir(f.tecla);
        desenharJanela();
      });
      j.querySelectorAll('[data-forma]').forEach((b) => b.onclick = () => { lerNome(); f.forma = b.dataset.forma; if (f.forma === 'simbolo' && !f.icone) f.icone = SIMBOLO_DA_TECLA[f.multi ? f.comandos[0].tecla : f.tecla] || ''; desenharJanela(); });
      j.querySelectorAll('[data-s]').forEach((b) => b.onclick = () => { lerNome(); f.icone = b.dataset.s; desenharJanela(); });
      j.querySelectorAll('[data-cor]').forEach((b) => b.onclick = () => { lerNome(); f.cor = b.dataset.cor; desenharJanela(); });
      j.querySelector('[data-corlivre]')?.addEventListener('change', (e) => { lerNome(); f.cor = e.target.value.toLowerCase(); desenharJanela(); });
      j.querySelectorAll('[data-enc]').forEach((b) => b.onclick = () => { lerNome(); f.encaixe = b.dataset.enc; desenharJanela(); });
      j.querySelectorAll('[data-pos]').forEach((b) => b.onclick = () => { lerNome(); f.pos += Number(b.dataset.pos); desenharJanela(); });
      // a prévia do ícone acompanha o nome enquanto digita
      if (ico) j.querySelector('#supR').oninput = (e) => { f.rotulo = e.target.value; const pv = j.querySelector('.icoPrevia'); if (pv) pv.innerHTML = iconeHtml({ ...f, id: '_', comandos: f.multi ? f.comandos : null }, { ...ctx, montando: false }); };
      j.querySelectorAll('[data-w]').forEach((b) => b.onclick = () => { lerNome(); f.w = Number(b.dataset.w); desenharJanela(); });
      j.querySelectorAll('[data-h]').forEach((b) => b.onclick = () => { lerNome(); f.h = Number(b.dataset.h); desenharJanela(); });
    };
    desenharJanela();
  }

  // 2.0.47: o ícone dos aparelhos na escolha do controle usa o mesmo quadrado, a mesma janela e o mesmo ajuste de figura
  return { tela, ligar, nomeTecla, urlFigura, teclasIr, rostoIcone, janela, enviarFigura, ajustarFigura, SIMBOLOS, CORES };
})();
