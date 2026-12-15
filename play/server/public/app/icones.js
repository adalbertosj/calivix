// Ícones dos botões sobre a imagem (players da biblioteca, No Ar e Na Mão), no desenho dos símbolos do app nativo
// do iPhone/iPad: pílula escura com ícone e texto, ou botão redondo só com ícone.
'use strict';

const Icones = (() => {
  const D = {
    controle: '<rect x="7" y="2" width="10" height="20" rx="3.5"/><circle cx="12" cy="8" r="2.2"/><path d="M12 14.2v.01M12 17.6v.01"/>',
    som: '<path d="M11 5 6.5 9H3v6h3.5L11 19z" fill="currentColor"/><path d="M15.5 8.6a5 5 0 0 1 0 6.8M18.6 5.6a9.2 9.2 0 0 1 0 12.8"/>',
    semSom: '<path d="M11 5 6.5 9H3v6h3.5L11 19z" fill="currentColor"/><path d="m16 9.5 5 5M21 9.5l-5 5"/>',
    ajustes: '<path d="M3 6h10M18 6h3M3 12h3M11 12h10M3 18h12M20 18h1"/><circle cx="15.5" cy="6" r="2.2"/><circle cx="8.5" cy="12" r="2.2"/><circle cx="17.5" cy="18" r="2.2"/>',
    miniatura: '<rect x="2.5" y="4" width="19" height="16" rx="2.5"/><rect x="12" y="12" width="7" height="5.5" rx="1.2" fill="currentColor" stroke="none"/>',
    telaCheia: '<path d="M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5"/>',
    sairTela: '<path d="M9 4v5H4M20 9h-5V4M15 20v-5h5M4 15h5v5"/>',
    legenda: '<rect x="2.5" y="5" width="19" height="14" rx="3"/><path d="M10.5 10.3a2.2 2.2 0 1 0 0 3.4M17 10.3a2.2 2.2 0 1 0 0 3.4"/>',
    voltar: '<path d="M15 18l-6-6 6-6"/>',
  };
  const svg = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${D[n] || ''}</svg>`;
  /** conteúdo de uma pílula: ícone + texto */
  const pilula = (n, texto) => `${svg(n)}<span>${texto}</span>`;
  /** troca o ícone e o texto de uma pílula que já está na tela */
  const rotular = (b, n, texto) => { if (b) b.innerHTML = pilula(n, texto); };
  return { svg, pilula, rotular };
})();

// Tela cheia: o botão mostra o ícone de sair quando ela está ligada
document.addEventListener('fullscreenchange', () => {
  const b = document.querySelector('#telaAo');
  if (b) Icones.rotular(b, document.fullscreenElement ? 'sairTela' : 'telaCheia', document.fullscreenElement ? 'Sair da tela cheia' : 'Tela cheia');
});
