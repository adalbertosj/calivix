// Calivix — o visual em vidro das telas e dos controles (o mesmo do Calivix Remote e do Feixe): Cristal (padrão), Aura ou Contorno.
// A escolha fica em cada aparelho (Ajustes, ou o menu Disposição do controle). Cores e formas no vidro.css; aqui, a escolha e a luz
// que acende no botão apertado, no ponto do dedo.
'use strict';

const Vidro = (() => {
  const VISUAIS = { cristal: 'Cristal', aura: 'Aura', contorno: 'Contorno' };
  const CHAVE = 'play.controle.vidro';
  const atual = () => { try { const v = JSON.parse(localStorage.getItem(CHAVE)); return VISUAIS[v] ? v : 'cristal'; } catch { return 'cristal'; } };
  function aplicar(v) {
    if (v) try { localStorage.setItem(CHAVE, JSON.stringify(v)); } catch {}
    document.documentElement.dataset.vidro = atual();
  }
  const ALVOS = '.ctlB, .supB, .ctlApp, .btB, .controle .ico, .b, .bt, .aba, .chip, .pilula, .sub, .pasta, .opcao, .nav, #player > .barraTopo .icone';
  const MINIMO = 200, SUMIR = 700; // ms: o toque rápido também acende; depois a luz apaga aos poucos
  const acesos = new Map();
  document.addEventListener('pointerdown', (e) => {
    const el = e.button > 0 ? null : e.target.closest?.(ALVOS);
    if (!el || el.disabled || acesos.has(el) || el.closest('.montando')) return;
    el.querySelectorAll(':scope > .luz').forEach((x) => x.remove());
    const r = el.getBoundingClientRect(), luz = document.createElement('i');
    luz.className = 'luz'; luz.setAttribute('aria-hidden', 'true');
    luz.style.setProperty('--x', e.clientX - r.left + 'px'); luz.style.setProperty('--y', e.clientY - r.top + 'px');
    el.appendChild(luz); el.classList.add('acesa');
    acesos.set(el, { luz, desde: performance.now() });
  }, { capture: true, passive: true });
  const apagar = () => acesos.forEach((a, el) => {
    if (a.fim) return;
    a.fim = setTimeout(() => { acesos.delete(el); el.classList.remove('acesa'); setTimeout(() => a.luz.remove(), SUMIR); }, Math.max(0, MINIMO - (performance.now() - a.desde)));
  });
  for (const t of ['pointerup', 'pointercancel', 'blur']) window.addEventListener(t, apagar, true);
  aplicar();
  return { VISUAIS, atual, aplicar };
})();
