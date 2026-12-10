// Super controle (2.0.10): um controle só, montado pelo usuário, com botões de aparelhos diferentes (a TV pelo
// Android, o receptor pelo infravermelho…) e etiquetas soltas sobre grupos de botões. Mesmo formato do app Feixe:
// grade de 4 colunas; botão { id, tipo:'botao', aparelho, tecla, rotulo, icone, cor, x, y, w, h } (x/w inteiros,
// y em meias linhas, h 1–2); etiqueta { id, tipo:'etiqueta', texto, x, y } (posição livre, passo 0,05).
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
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  const TECLAS_IR = ['POWER', 'UP', 'DOWN', 'LEFT', 'RIGHT', 'OK', 'BACK', 'MENU', 'GUIDE', 'VOL_UP', 'VOL_DOWN', 'MUTE', 'CH_UP', 'CH_DOWN', 'INFO', 'LAST', 'EXIT',
    'RED', 'GREEN', 'YELLOW', 'BLUE', 'REWIND', 'PLAY_PAUSE', 'FORWARD', ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 0].map((n) => 'NUM_' + n)];
  const SIMBOLO_DA_TECLA = { POWER: '⏻', UP: '▲', DOWN: '▼', LEFT: '◀', RIGHT: '▶', OK: 'OK', BACK: '↩︎', HOME: '⌂', MENU: '☰', SETTINGS: '⚙︎',
    VOL_UP: 'VOL+', VOL_DOWN: 'VOL−', MUTE: 'MUDO', CH_UP: 'CH+', CH_DOWN: 'CH−', PLAY_PAUSE: '⏯︎', STOP: '⏹︎', NEXT: '⏭︎', PREV: '⏮︎',
    REWIND: '⏪︎', FORWARD: '⏩︎', GUIDE: '▦', INFO: 'ⓘ', INPUT: '⇄', SEARCH: '⌕', ASSIST: '🎤', CAPTIONS: 'CC', LAST: '↺', EXIT: '✕',
    ...Object.fromEntries([0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((n) => ['NUM_' + n, String(n)])) };
  const COR_DA_TECLA = { RED: '#e5484d', GREEN: '#30a46c', YELLOW: '#f5d90a', BLUE: '#3e63dd', POWER: '#e5484d' };
  const CORES = [['', 'Normal'], ['destaque', 'Destaque'], ['#e5484d', 'Vermelho'], ['#30a46c', 'Verde'], ['#f5d90a', 'Amarelo'], ['#3e63dd', 'Azul']];
  const REPETE = /^(UP|DOWN|LEFT|RIGHT|VOL_UP|VOL_DOWN|CH_UP|CH_DOWN|DEL|REWIND|FORWARD)$/;

  const h = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
  const novoId = () => Math.random().toString(36).slice(2, 10);
  const teclasDe = (a, todas) => (a?.ir ? TECLAS_IR : (todas || []).filter((t) => NOMES[t]));
  const nomeTecla = (t) => NOMES[t] || t;
  const fimDos = (itens) => Math.max(0, ...itens.map((i) => (i.tipo === 'botao' ? i.y + i.h : i.y + 0.6)));

  // ---------- desenho ----------
  function botaoHtml(b, ctx) {
    const a = ctx.aparelho(b.aparelho);
    const falta = a?.ir && !(a.aprendidas || []).includes(b.tecla);
    const cor = b.cor && b.cor !== 'destaque' ? `--c:${b.cor};` : '';
    const texto = b.icone || b.rotulo || nomeTecla(b.tecla);
    const dica = `${a ? a.nome : 'Aparelho que não existe mais'} · ${nomeTecla(b.tecla)}${falta ? ' (ainda não ensinada)' : ''}`;
    return `<button class="supB ${b.cor === 'destaque' ? 'destaque' : ''} ${cor ? 'comCor' : ''} ${b.icone ? 'simbolo' : ''} ${!a || falta ? 'falta' : ''}"
      data-item="${b.id}" title="${h(dica)}" style="left:${b.x * 25}%;width:calc(${b.w * 25}% - 6px);top:${b.y * LINHA}px;height:${b.h * LINHA - 6}px;${cor}">${h(texto)}</button>`;
  }
  function tela(ctx) {
    const s = ctx.sup;
    const fundo = Math.max(3, fimDos(s.itens)) + (ctx.montando ? 1.5 : 0.3);
    const barra = ctx.montando
      ? `<div class="supBarra"><button class="b p" data-sup="botao">＋ Botão</button><button class="b" data-sup="etiqueta">＋ Etiqueta</button>
          <span class="espaco"></span><button class="b" data-sup="nome">Renomear</button><button class="b x" data-sup="apagar">Apagar</button><button class="b p" data-sup="pronto">Concluir</button></div>
          <p class="fraco supDica">Arraste para mudar de lugar; toque num botão ou numa etiqueta para editar.</p>`
      : `<div class="supBarra"><b class="supNome">${h(s.nome)}</b><span class="espaco"></span><button class="b" data-sup="montar">Montar</button></div>`;
    const vazio = !s.itens.length ? `<p class="fraco supVazio">${ctx.montando ? 'Toque em “＋ Botão” para escolher um aparelho e uma tecla.' : 'Super controle vazio: toque em Montar.'}</p>` : '';
    return `<div class="super ${ctx.montando ? 'montando' : ''}">${barra}${vazio}
      <div class="supGrade" style="height:${fundo * LINHA}px">
        ${ctx.montando ? `<div class="supLinhas" style="background-size:25% ${LINHA / 2}px"></div>` : ''}
        ${s.itens.filter((i) => i.tipo === 'botao').map((b) => botaoHtml(b, ctx)).join('')}
        ${s.itens.filter((i) => i.tipo === 'etiqueta').map((e) => `<div class="supEtiqueta" data-item="${e.id}" style="left:${e.x * 25}%;top:${e.y * LINHA}px">${h(e.texto)}</div>`).join('')}
      </div></div>`;
  }

  // ---------- uso e montagem ----------
  function ligar(el, ctx) {
    const s = ctx.sup;
    const grade = el.querySelector('.supGrade');
    el.querySelectorAll('[data-sup]').forEach((b) => b.onclick = () => acao(b.dataset.sup, ctx));
    if (!ctx.montando) {
      grade.querySelectorAll('.supB').forEach((b) => {
        const item = s.itens.find((i) => i.id === b.dataset.item);
        let timer;
        const parar = () => { clearTimeout(timer); clearInterval(timer); timer = null; b.classList.remove('apertado'); };
        b.onpointerdown = (e) => {
          e.preventDefault();
          b.classList.add('apertado');
          ctx.enviar(item);
          if (REPETE.test(item.tecla)) timer = setTimeout(() => { timer = setInterval(() => ctx.enviar(item), 150); }, 450);
        };
        b.onpointerup = b.onpointerleave = b.onpointercancel = parar;
      });
      return;
    }
    // montar: arrastar move (botões se encaixam na grade e não cobrem outro botão); tocar edita
    grade.querySelectorAll('[data-item]').forEach((node) => {
      const item = s.itens.find((i) => i.id === node.dataset.item);
      node.onpointerdown = (e) => {
        e.preventDefault();
        try { node.setPointerCapture(e.pointerId); } catch {}
        const r = grade.getBoundingClientRect(), col = r.width / COLUNAS;
        const x0 = e.clientX, y0 = e.clientY;
        let andou = false, nx = item.x, ny = item.y;
        node.onpointermove = (m) => {
          const dx = m.clientX - x0, dy = m.clientY - y0;
          if (!andou && Math.hypot(dx, dy) < 6) return;
          andou = true; node.classList.add('arrastando');
          if (item.tipo === 'botao') {
            nx = Math.max(0, Math.min(COLUNAS - item.w, Math.round(item.x + dx / col)));
            ny = Math.max(0, Math.round((item.y + dy / LINHA) * 2) / 2);
          } else {
            nx = Math.max(0, Math.min(COLUNAS - 0.5, Math.round((item.x + dx / col) * 20) / 20));
            ny = Math.max(0, Math.round((item.y + dy / LINHA) * 20) / 20);
          }
          node.style.left = nx * 25 + '%'; node.style.top = ny * LINHA + 'px';
        };
        node.onpointerup = () => {
          node.onpointermove = node.onpointerup = null;
          node.classList.remove('arrastando');
          if (!andou) return editar(item, ctx);
          if (item.tipo === 'botao' && sobrepoe(s.itens, { ...item, x: nx, y: ny })) { ctx.aviso('Esse lugar já tem outro botão.'); return ctx.redesenhar(); }
          item.x = nx; item.y = ny;
          ctx.salvar({ itens: s.itens });
        };
      };
    });
  }
  const sobrepoe = (itens, b) => itens.some((o) => o.tipo === 'botao' && o.id !== b.id && b.x < o.x + o.w && o.x < b.x + b.w && b.y < o.y + o.h && o.y < b.y + b.h);
  // primeiro lugar livre da grade para um botão w×h, de cima para baixo
  function lugarLivre(itens, w, hh) {
    for (let y = 0; y < 80; y += 0.5) for (let x = 0; x + w <= COLUNAS; x++) if (!sobrepoe(itens, { id: '_', x, y, w, h: hh })) return { x, y };
    return { x: 0, y: 0 };
  }

  async function acao(qual, ctx) {
    const s = ctx.sup;
    if (qual === 'montar') return ctx.montar(true);
    if (qual === 'pronto') return ctx.montar(false);
    if (qual === 'botao') return editar(null, ctx);
    if (qual === 'etiqueta') return editarEtiqueta(null, ctx);
    if (qual === 'nome') {
      janela(ctx, `<h3>Nome do super controle</h3><label class="campo"><input id="supN" maxlength="40" value="${h(s.nome)}"></label>`,
        (j) => { const n = j.querySelector('#supN').value.trim(); if (!n) return false; return ctx.salvar({ nome: n }); });
      return;
    }
    if (qual === 'apagar') {
      if (!confirm(`Apagar o super controle “${s.nome}”? Os aparelhos e as teclas ensinadas continuam como estão.`)) return;
      return ctx.apagar();
    }
  }

  // janela simples sobre o painel; aoOk devolve false para continuar aberta
  function janela(ctx, html, aoOk, extra) {
    ctx.el.querySelector('.supJanela')?.remove();
    const j = document.createElement('div');
    j.className = 'supJanela';
    j.innerHTML = `<div class="supCaixa">${html}<div class="supAcoes">${extra?.apagar ? '<button class="b x" data-j="apagar">Apagar</button>' : ''}<span class="espaco"></span>
      <button class="b" data-j="cancelar">Cancelar</button><button class="b p" data-j="ok">${extra?.ok || 'Salvar'}</button></div></div>`;
    ctx.el.appendChild(j);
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

  function editar(item, ctx) {
    if (item?.tipo === 'etiqueta') return editarEtiqueta(item, ctx);
    const s = ctx.sup, aparelhos = ctx.aparelhos();
    if (!aparelhos.length) return ctx.aviso('Adicione um aparelho antes (aba Aparelhos).');
    const f = item ? { ...item, forma: item.icone ? 'simbolo' : 'nome' } : { aparelho: aparelhos[0].id, tecla: '', rotulo: '', icone: '', cor: '', w: 1, h: 1, forma: 'simbolo' };
    let j;
    const lerNome = () => { const r = j?.querySelector('#supR'); if (r) f.rotulo = r.value; };
    const desenharJanela = () => {
      const a = ctx.aparelho(f.aparelho);
      const teclas = teclasDe(a, ctx.teclas());
      const previa = f.forma === 'simbolo' ? (f.icone || '?') : (f.rotulo || nomeTecla(f.tecla) || '?');
      const html = `<h3>${item ? 'Botão' : 'Novo botão'}</h3>
        <label class="campo"><span>Aparelho</span><select id="supAp">${aparelhos.map((x) => `<option value="${x.id}" ${x.id === f.aparelho ? 'selected' : ''}>${h(x.nome)}${x.ir ? ' (infravermelho)' : ''}</option>`).join('')}</select></label>
        <div class="supRotulo">Tecla</div>
        <div class="supTeclas">${teclas.map((t) => `<button class="${f.tecla === t ? 'sel' : ''} ${a?.ir && !(a.aprendidas || []).includes(t) ? 'falta' : ''}" data-t="${t}">${h(nomeTecla(t))}</button>`).join('')}</div>
        ${a?.ir ? '<p class="fraco">As tracejadas ainda não foram ensinadas a esse aparelho: ensine no controle dele antes de usar.</p>' : ''}
        <div class="supLinha"><span>Mostrar</span><button class="ficha ${f.forma === 'simbolo' ? 'sel' : ''}" data-forma="simbolo">Símbolo</button><button class="ficha ${f.forma === 'nome' ? 'sel' : ''}" data-forma="nome">Nome</button></div>
        ${f.forma === 'simbolo' ? `<div class="supSimbolos">${SIMBOLOS.map(([x, n]) => `<button class="${f.icone === x ? 'sel' : ''}" data-s="${h(x)}" title="${h(n)}">${h(x)}</button>`).join('')}</div>`
          : `<label class="campo"><span>Nome no botão</span><input id="supR" maxlength="24" value="${h(f.rotulo)}" placeholder="Ex.: Volume da TV"></label>`}
        <div class="supLinha"><span>Cor</span>${CORES.map(([v, n]) => `<button class="supCor ${f.cor === v ? 'sel' : ''}" data-cor="${v}" title="${n}" style="${v && v !== 'destaque' ? 'background:' + v : ''}">${v === 'destaque' ? '★' : v ? '' : 'A'}</button>`).join('')}</div>
        <div class="supLinha"><span>Largura</span>${[1, 2, 3, 4].map((n) => `<button class="ficha ${f.w === n ? 'sel' : ''}" data-w="${n}">${n}</button>`).join('')}
          <span style="margin-left:10px">Altura</span>${[1, 2].map((n) => `<button class="ficha ${f.h === n ? 'sel' : ''}" data-h="${n}">${n}</button>`).join('')}</div>
        <div class="supPrevia"><button class="supB ${f.cor === 'destaque' ? 'destaque' : ''} ${f.cor && f.cor !== 'destaque' ? 'comCor' : ''} ${f.forma === 'simbolo' ? 'simbolo' : ''}" style="position:static;width:${f.w * 64}px;height:${f.h * LINHA - 6}px;${f.cor && f.cor !== 'destaque' ? '--c:' + f.cor : ''}" tabindex="-1">${h(previa)}</button></div>`;
      const rolagem = j?.querySelector('.supCaixa')?.scrollTop || 0;
      j = janela(ctx, html, () => {
        lerNome();
        if (!f.tecla) { ctx.aviso('Escolha a tecla.'); return false; }
        if (f.forma === 'simbolo' && !f.icone) f.forma = 'nome';
        const novo = { id: item?.id || novoId(), tipo: 'botao', aparelho: f.aparelho, tecla: f.tecla, rotulo: f.forma === 'nome' ? f.rotulo.trim() : '', icone: f.forma === 'simbolo' ? f.icone : '', cor: f.cor, w: f.w, h: f.h, x: item?.x ?? 0, y: item?.y ?? 0 };
        const outros = s.itens.filter((i) => i.id !== novo.id);
        if (novo.x + novo.w > COLUNAS) novo.x = COLUNAS - novo.w;
        if (!item || sobrepoe(outros, novo)) Object.assign(novo, lugarLivre(outros, novo.w, novo.h));
        s.itens = item ? s.itens.map((i) => (i.id === novo.id ? novo : i)) : [...s.itens, novo];
        return ctx.salvar({ itens: s.itens });
      }, { ok: item ? 'Salvar' : 'Acrescentar', apagar: item && (() => { s.itens = s.itens.filter((i) => i.id !== item.id); return ctx.salvar({ itens: s.itens }); }) });
      j.querySelector('.supCaixa').scrollTop = rolagem;
      j.querySelector('#supAp').onchange = (e) => { lerNome(); f.aparelho = e.target.value; f.tecla = ''; desenharJanela(); };
      j.querySelectorAll('[data-t]').forEach((b) => b.onclick = () => {
        lerNome(); f.tecla = b.dataset.t;
        // símbolo e cor sugeridos pela tecla (dá para trocar)
        if (SIMBOLO_DA_TECLA[f.tecla] && (!f.icone || SIMBOLOS.some(([x]) => x === f.icone))) f.icone = SIMBOLO_DA_TECLA[f.tecla];
        if (!SIMBOLO_DA_TECLA[f.tecla] && f.forma === 'simbolo' && !f.icone) f.forma = 'nome';
        if (COR_DA_TECLA[f.tecla] && !f.cor) f.cor = COR_DA_TECLA[f.tecla];
        desenharJanela();
      });
      j.querySelectorAll('[data-forma]').forEach((b) => b.onclick = () => { lerNome(); f.forma = b.dataset.forma; if (f.forma === 'simbolo' && !f.icone) f.icone = SIMBOLO_DA_TECLA[f.tecla] || ''; desenharJanela(); });
      j.querySelectorAll('[data-s]').forEach((b) => b.onclick = () => { f.icone = b.dataset.s; desenharJanela(); });
      j.querySelectorAll('[data-cor]').forEach((b) => b.onclick = () => { lerNome(); f.cor = b.dataset.cor; desenharJanela(); });
      j.querySelectorAll('[data-w]').forEach((b) => b.onclick = () => { lerNome(); f.w = Number(b.dataset.w); desenharJanela(); });
      j.querySelectorAll('[data-h]').forEach((b) => b.onclick = () => { lerNome(); f.h = Number(b.dataset.h); desenharJanela(); });
    };
    desenharJanela();
  }

  return { tela, ligar, nomeTecla };
})();
