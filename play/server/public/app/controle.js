// Calivix Play — controle remoto (Calivix Remote) no player do No Ar: os botões de um controle de TV e os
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
  };
  const ic = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICONES[n]}</svg>`;
  // teclas que repetem enquanto o dedo fica no botão
  const REPETE = new Set(['UP', 'DOWN', 'LEFT', 'RIGHT', 'VOL_UP', 'VOL_DOWN', 'CH_UP', 'CH_DOWN', 'REWIND', 'FORWARD']);
  const ATALHOS_TECLADO = { ArrowUp: 'UP', ArrowDown: 'DOWN', ArrowLeft: 'LEFT', ArrowRight: 'RIGHT', Enter: 'OK', Backspace: 'BACK', h: 'HOME', m: 'MUTE', '+': 'VOL_UP', '=': 'VOL_UP', '-': 'VOL_DOWN', ' ': 'PLAY_PAUSE', PageUp: 'CH_UP', PageDown: 'CH_DOWN' };

  let C = null; // painel aberto: { el, placa, sit, atual, aba, timer, ... }

  const vibrar = () => { try { navigator.vibrate?.(8); } catch {} };
  const atual = () => C?.sit?.aparelhos?.find((a) => a.id === C.atual) || null;
  const pronto = (a) => !!a && (a.metodo === 'adb' || !!a.pareadoEm);

  // Escolhe o aparelho: o ligado à placa, senão o último usado, senão o primeiro pareado.
  function escolher() {
    const l = C.sit.aparelhos || [];
    const daPlaca = C.placa && (C.sit.noAr || []).find((x) => x.placa === C.placa)?.aparelho;
    const ultimo = pref.get('controle.aparelho', null);
    const ok = (id) => id && l.some((a) => a.id === id);
    C.atual = ok(C.atual) ? C.atual : ok(daPlaca) ? daPlaca : ok(ultimo) ? ultimo : (l.find((a) => a.pareadoEm || a.metodo === 'adb') || l[0])?.id || null;
  }

  async function carregar() {
    try { C.sit = await api('/api/controle'); C.erro = null; }
    catch (e) { C.erro = e.message; C.sit = C.sit || null; }
    if (!C) return;
    if (C.sit?.ligado) escolher();
    desenhar();
  }

  function abrir(player, { placa = null, aoMudar } = {}) {
    if (C) return fechar();
    const el = document.createElement('aside');
    el.className = 'controle';
    player.appendChild(el);
    player.classList.add('comControle');
    C = { el, player, placa, aoMudar, aba: 'controle', sit: null, atual: null };
    el.innerHTML = '<div class="ctlCarregando fraco">Abrindo o controle…</div>';
    carregar();
    C.timer = setInterval(atualizarEstado, 5000);
    C.teclado = (e) => {
      if (!C || C.aba !== 'controle' || /input|select|textarea/i.test(e.target.tagName) || e.metaKey || e.ctrlKey || e.altKey) return;
      const t = ATALHOS_TECLADO[e.key];
      if (t) { e.preventDefault(); enviar(t); }
    };
    document.addEventListener('keydown', C.teclado);
    aoMudar?.(true);
  }
  function fechar() {
    if (!C) return;
    clearInterval(C.timer); document.removeEventListener('keydown', C.teclado);
    C.el.remove(); C.player.classList.remove('comControle');
    const f = C.aoMudar; C = null; f?.(false);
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

  async function enviar(tecla, acao) {
    const a = atual();
    if (!a) return;
    vibrar();
    try { await api(`/api/controle/${a.id}/tecla`, 'POST', { tecla, ...(acao ? { acao } : {}) }); marcar(true); }
    catch (e) { marcar(false, e.message); }
  }
  async function abrirApp(app) {
    const a = atual(); if (!a) return;
    vibrar();
    try { await api(`/api/controle/${a.id}/app`, 'POST', { app }); marcar(true); }
    catch (e) { marcar(false, e.message); }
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
    const topo = `<div class="ctlTopo">
        <div class="ctlAbas"><button class="aba ${C.aba === 'controle' ? 'on' : ''}" data-aba="controle">Controle</button><button class="aba ${C.aba === 'aparelhos' ? 'on' : ''}" data-aba="aparelhos">Aparelhos</button></div>
        <button class="icone" data-fechar aria-label="Fechar o controle">${ic('fechar')}</button></div>`;
    let corpo;
    if (!C.sit) corpo = `<div class="vazio"><p>Não deu para abrir o controle.</p><p class="fraco">${h(C.erro || '')}</p><button class="b" data-tentar>Tentar de novo</button></div>`;
    else if (!C.sit.ligado) corpo = telaLigar();
    else if (C.aba === 'aparelhos' || !pronto(atual())) corpo = telaAparelhos();
    else corpo = telaControle();
    el.innerHTML = topo + `<div class="ctlCorpo">${corpo}</div>`;
    el.querySelectorAll('[data-aba]').forEach((b) => b.onclick = () => { C.aba = b.dataset.aba; desenhar(); });
    el.querySelector('[data-fechar]').onclick = fechar;
    el.querySelector('[data-tentar]')?.addEventListener('click', carregar);
    if (C.sit && !C.sit.ligado) ligarTelaLigar();
    else if (C.sit && (C.aba === 'aparelhos' || !pronto(atual()))) ligarAparelhos();
    else if (C.sit) ligarControle();
  }

  function telaLigar() {
    return `<div class="ctlLigar">
      <h3>Ligar ao Calivix</h3>
      <p class="fraco">O controle remoto usa o Calivix do seu Umbrel, que já conhece as suas TVs. Digite a senha do Calivix uma vez: a ligação vale para todos os aparelhos do Calivix Play.</p>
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
    if (a.metodo === 'v2' && !a.pareadoEm) return 'Não pareado';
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
  function telaControle() {
    const a = atual();
    const outros = C.sit.aparelhos.length > 1;
    return `<div class="ctlAparelho">
        <button class="ctlNome" data-trocar ${outros ? '' : 'disabled'}><b>${h(a.nome)}</b>${outros ? ' <span class="fraco">▾</span>' : ''}</button>
        <div class="ctlSit fraco">${h(situacao(a))}</div>
        ${btn('POWER', 'power', 'Liga/desliga', 'ctlPower')}
      </div>
      <div class="ctlDpad">
        ${btn('UP', 'up', 'Cima', 'cima')}${btn('LEFT', 'left', 'Esquerda', 'esq')}
        <button class="ctlB ok" data-t="OK" aria-label="OK">OK</button>
        ${btn('RIGHT', 'right', 'Direita', 'dir')}${btn('DOWN', 'down', 'Baixo', 'baixo')}
      </div>
      <div class="ctlLinha">${btn('BACK', 'back', 'Voltar')}${btn('HOME', 'home', 'Início')}${btn('MENU', 'menu', 'Menu')}</div>
      <div class="ctlLinha">
        <div class="ctlPar"><span>Vol</span>${btn('VOL_DOWN', 'volDown', 'Volume −')}${btn('VOL_UP', 'volUp', 'Volume +')}</div>
        ${btn('MUTE', 'mute', 'Mudo')}
        <div class="ctlPar"><span>Canal</span>${btn('CH_DOWN', 'down', 'Canal −')}${btn('CH_UP', 'up', 'Canal +')}</div>
      </div>
      <div class="ctlLinha">${btn('REWIND', 'rew', 'Voltar o vídeo')}${btn('PLAY_PAUSE', 'play', 'Play/pausa')}${btn('FORWARD', 'ff', 'Avançar o vídeo')}${btn('INPUT', 'input', 'Entrada (HDMI)')}${btn('SETTINGS', 'settings', 'Configurações')}</div>
      ${a.apps?.length ? `<div class="ctlApps">${a.apps.map((x) => `<button class="ctlApp" data-app="${h(x.pacote)}">${h(x.nome)}</button>`).join('')}</div>` : ''}
      <p class="fraco ctlDica">No computador: setas, Enter (OK), Backspace (voltar), H (início), + e − (volume), M (mudo), espaço (play/pausa).</p>`;
  }
  function ligarControle() {
    const el = C.el;
    el.querySelectorAll('[data-t]').forEach((b) => {
      const t = b.dataset.t;
      let rep = null, primeiro = null;
      const parar = () => { clearTimeout(primeiro); clearInterval(rep); primeiro = rep = null; b.classList.remove('apertado'); };
      b.addEventListener('pointerdown', (e) => {
        e.preventDefault(); b.setPointerCapture?.(e.pointerId); b.classList.add('apertado');
        enviar(t);
        if (REPETE.has(t)) primeiro = setTimeout(() => { rep = setInterval(() => enviar(t), 140); }, 450);
      });
      ['pointerup', 'pointercancel', 'pointerleave'].forEach((ev) => b.addEventListener(ev, parar));
      b.addEventListener('contextmenu', (e) => e.preventDefault());
    });
    el.querySelectorAll('[data-app]').forEach((b) => b.onclick = () => abrirApp(b.dataset.app));
    el.querySelector('[data-trocar]')?.addEventListener('click', () => { C.aba = 'aparelhos'; desenhar(); });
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
    const l = C.sit.aparelhos || [];
    const daPlaca = C.placa && (C.sit.noAr || []).find((x) => x.placa === C.placa);
    return `<div class="ctlLista">${l.map((a) => {
        const usar = pronto(a);
        return `<div class="ctlItem ${a.id === C.atual ? 'on' : ''}">
          <div class="ctlItemT"><b>${h(a.nome)}</b>${daPlaca?.aparelho === a.id ? ' <span class="ctlEtiqueta">nesta placa</span>' : ''}
            <div class="fraco">${h([a.local, a.modelo].filter(Boolean).join(' · '))}</div>
            <div class="fraco">${h([enderecoDe(a), a.visto ? 'visto ' + quando(a.visto) : ''].filter(Boolean).join(' · '))}</div>
            <div class="fraco">${h(situacao(a))}</div></div>
          <div class="linha">
            ${usar ? `<button class="b p" data-usar="${a.id}">Controlar</button>` : ''}
            ${a.metodo === 'v2' ? `<button class="b" data-parear="${a.id}">${a.pareadoEm ? 'Parear de novo' : 'Parear'}</button>` : ''}
            ${daPlaca && daPlaca.aparelho !== a.id ? `<button class="b" data-placa="${a.id}" title="O aparelho ligado no HDMI da placa ${h(daPlaca.nome)}">Ligado nesta placa</button>` : ''}
            ${a.tvId ? `<button class="b" data-metodo="${a.id}" title="v2: o controle do app Google TV (rápido). ADB: pela depuração (mais lento), para aparelhos sem o serviço de controle.">${a.metodo === 'v2' ? 'Usar ADB' : 'Usar v2'}</button>` : `<button class="b x" data-tirar="${a.id}">Tirar</button>`}
          </div>
          <div class="ctlPareio" id="par-${a.id}" hidden>
            <p class="fraco">Digite o código de 6 caracteres que apareceu na tela de ${h(a.nome)}:</p>
            <div class="linha"><input maxlength="6" autocapitalize="characters" autocomplete="off" spellcheck="false" placeholder="A1B2C3" style="flex:1;text-transform:uppercase;letter-spacing:3px;font-weight:700"><button class="b p" data-codigo="${a.id}">Confirmar</button></div>
            <div class="erro"></div>
          </div></div>`;
      }).join('') || '<p class="fraco">Nenhum aparelho. As TVs cadastradas no Calivix aparecem aqui sozinhas.</p>'}</div>
      <details class="ctlNovo"><summary>Adicionar outro aparelho</summary>
        <p class="fraco">Para Android TV / Google TV que não estão no Calivix. O "controle pelo celular" precisa estar ligado nele.</p>
        <label class="campo"><span>Nome</span><input id="novoNome" placeholder="TV do quarto"></label>
        <label class="campo"><span>Endereço (IP da rede de casa ou da Tailnet)</span><input id="novoIp" placeholder="192.168.0.50"></label>
        <div class="erro" id="novoErro"></div><button class="b" id="novoOk">Adicionar</button></details>
      <div class="ctlRodape fraco">Ligado ao Calivix (${h(C.sit.endereco || '')}) · <button class="ctlLink" id="desligar">Desligar</button></div>`;
  }
  function ligarAparelhos() {
    const el = C.el;
    const recarregar = async () => { await carregar(); };
    el.querySelectorAll('[data-usar]').forEach((b) => b.onclick = () => { C.atual = b.dataset.usar; pref.set('controle.aparelho', C.atual); C.aba = 'controle'; desenhar(); api(`/api/controle/${C.atual}/conectar`, 'POST').then((a) => { const i = C?.sit.aparelhos.findIndex((x) => x.id === a.id); if (i >= 0) { C.sit.aparelhos[i] = a; desenharEstado(); } }).catch((e) => marcar(false, e.message)); });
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
        try { await api(`/api/controle/${id}/codigo`, 'POST', { codigo: inp.value }); C.atual = id; pref.set('controle.aparelho', id); C.aba = 'controle'; aviso('Pareado. O controle está pronto.'); await recarregar(); }
        catch (e) { caixa.querySelector('.erro').textContent = e.message; b.disabled = false; }
      };
      b.onclick = ir; inp.onkeydown = (e) => { if (e.key === 'Enter') ir(); };
    });
    el.querySelectorAll('[data-placa]').forEach((b) => b.onclick = async () => {
      try { await api('/api/aovivo/' + C.placa, 'PATCH', { controle: b.dataset.placa }); C.atual = b.dataset.placa; await recarregar(); }
      catch (e) { aviso(e.message); }
    });
    el.querySelectorAll('[data-metodo]').forEach((b) => b.onclick = async () => {
      const a = C.sit.aparelhos.find((x) => x.id === b.dataset.metodo);
      try { await api('/api/controle/' + a.id, 'PATCH', { metodo: a.metodo === 'v2' ? 'adb' : 'v2' }); await recarregar(); }
      catch (e) { aviso(e.message); }
    });
    el.querySelectorAll('[data-tirar]').forEach((b) => b.onclick = async () => {
      if (!confirm('Tirar este aparelho do controle remoto?')) return;
      try { await api('/api/controle/' + b.dataset.tirar, 'DELETE'); await recarregar(); } catch (e) { aviso(e.message); }
    });
    el.querySelector('#novoOk').onclick = async () => {
      try { const a = await api('/api/controle', 'POST', { nome: el.querySelector('#novoNome').value, ip: el.querySelector('#novoIp').value }); C.atual = a.id; await recarregar(); }
      catch (e) { el.querySelector('#novoErro').textContent = e.message; }
    };
    el.querySelector('#desligar').onclick = async () => {
      if (!confirm('Desligar o Calivix Play do Calivix? O controle remoto para de funcionar até ligar de novo.')) return;
      try { await api('/api/controle/ligar', 'DELETE'); await recarregar(); } catch (e) { aviso(e.message); }
    };
  }

  return { abrir, fechar, aberto };
})();
