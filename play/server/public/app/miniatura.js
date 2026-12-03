// Calivix Play — reprodução em miniatura (picture-in-picture), como no YouTube: o vídeo vai para uma janelinha
// por cima de tudo e continua tocando enquanto você usa o resto do app ou outros apps.
// Mac/Windows (Electron) e navegadores Chromium: API padrão (requestPictureInPicture).
// iPhone/iPad (Safari e app): webkitSetPresentationMode. O atributo autopictureinpicture pede ao sistema que
// leve o vídeo para a miniatura sozinho ao sair do app, onde ele aceitar.
// Usado pelo player dos vídeos (app.js) e pelos players do Ao vivo (aovivo.js).
'use strict';

const Miniatura = (() => {
  const padrao = (v) => !!(document.pictureInPictureEnabled && v.requestPictureInPicture && !v.disablePictureInPicture);
  const webkit = (v) => typeof v.webkitSupportsPresentationMode === 'function' && v.webkitSupportsPresentationMode('picture-in-picture');
  const pode = (v) => padrao(v) || webkit(v);
  const ativa = (v) => document.pictureInPictureElement === v || v.webkitPresentationMode === 'picture-in-picture';

  async function entrar(v) {
    if (ativa(v)) return;
    if (padrao(v)) await v.requestPictureInPicture();
    else if (webkit(v)) v.webkitSetPresentationMode('picture-in-picture');
  }
  async function sair(v) {
    if (!v || !ativa(v)) return;
    if (document.pictureInPictureElement === v) await document.exitPictureInPicture().catch(() => {});
    else if (v.webkitPresentationMode === 'picture-in-picture') v.webkitSetPresentationMode('inline');
  }

  /**
   * Prepara a miniatura num player.
   * el: o #player; video: o <video>; botao: o botão "Miniatura" (some se o aparelho não tiver).
   * op.fechar(): fecha o player de vez (a miniatura foi fechada no X).
   * Devolve { voltar() }: o botão Voltar do player chama isso; com a miniatura aberta, o player só se esconde e o
   * vídeo continua na janelinha enquanto você navega pelo app (true = escondeu; false = pode fechar normalmente).
   */
  function preparar(el, video, botao, op = {}) {
    if (!pode(video)) { if (botao) botao.hidden = true; return { voltar: () => false }; }
    video.setAttribute('autopictureinpicture', '');
    try { video.autoPictureInPicture = true; } catch {}
    if (botao) botao.onclick = () => (ativa(video) ? sair(video) : entrar(video)).catch(() => op.aviso?.('Não deu para abrir a miniatura agora.'));

    const mostrar = () => { el.classList.remove('escondido'); };
    // saiu da miniatura: pelo botão de voltar ao app (o vídeo segue tocando) mostra o player de novo;
    // pelo X (o sistema pausa o vídeo) com o player escondido, fecha de vez
    const aoSair = () => {
      setTimeout(() => {
        if (!el.isConnected || ativa(video)) return;
        if (el.classList.contains('escondido') && video.paused) op.fechar?.();
        else mostrar();
      }, 300);
    };
    video.addEventListener('leavepictureinpicture', aoSair);
    video.addEventListener('webkitpresentationmodechanged', () => { if (video.webkitPresentationMode !== 'picture-in-picture') aoSair(); });
    return {
      voltar() {
        if (!ativa(video)) return false;
        el.classList.add('escondido');
        return true;
      },
    };
  }

  return { preparar, sair, ativa, pode };
})();
