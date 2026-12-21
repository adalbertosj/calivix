#!/usr/bin/env python3
"""Identidade visual do Calivix (aprovada em 21/12/2026): o "C" do Calivix é um anel aberto em degradê
(rosa → âmbar → ciano) por onde sai o play. O mesmo anel aparece nos apps derivados: é o direcional do
Calivix Remote e o aro do volante do Calivix Carro. O nome é desenhado aqui mesmo (traço único, pontas
redondas; o C é o próprio símbolo), sem depender de fonte instalada.

    python3 marca/identidade.py            gera tudo em marca/play, marca/remote, marca/carro e marca/nome
    python3 marca/identidade.py --aplicar  e também copia os ícones para os apps e para o servidor

Requer rsvg-convert (brew install librsvg). Para mudar algo, altere aqui e rode de novo.
"""
import math, os, subprocess, sys

AQUI = os.path.dirname(os.path.abspath(__file__))
INDIGO, NOITE, TELA, MOLDURA = '#1e1b4b', '#020617', '#0b1022', '#cbd5e1'
ROSA, AMBAR, CIANO = '#f43f5e', '#f59e0b', '#22d3ee'
CLARO, ESCURO = '#e7eaf6', '#1e1b4b'


def aurora(gid, x1=0, y1=1, x2=1, y2=0, u=None):
    un = '' if u is None else f' gradientUnits="userSpaceOnUse"'
    return (f'<linearGradient id="{gid}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"{un}>'
            f'<stop offset="0" stop-color="{ROSA}"/><stop offset=".5" stop-color="{AMBAR}"/>'
            f'<stop offset="1" stop-color="{CIANO}"/></linearGradient>')


FUNDO = (f'<linearGradient id="fundo" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#262063"/>'
         f'<stop offset=".55" stop-color="{INDIGO}"/><stop offset="1" stop-color="{NOITE}"/></linearGradient>')


def svg(w, h, corpo, defs=''):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">'
            f'<defs>{defs}</defs>{corpo}</svg>')


def ponto(cx, cy, r, ang):
    a = math.radians(ang)
    return cx + r * math.cos(a), cy + r * math.sin(a)


def arco_c(cx, cy, r, abertura=38):
    """O "C" do Calivix: um anel aberto para a direita (por onde o play sai)."""
    x1, y1 = ponto(cx, cy, r, abertura)
    x2, y2 = ponto(cx, cy, r, 360 - abertura)
    return f'M{x1:.1f} {y1:.1f} A{r} {r} 0 1 1 {x2:.1f} {y2:.1f}'


def play(cx, cy, tam, cor, arred=None):
    """Triângulo de play arredondado, centro ótico em (cx, cy)."""
    h = tam
    w = tam * 0.866
    x0 = cx - w * 0.42
    pts = f'{x0:.1f},{cy - h/2:.1f} {x0:.1f},{cy + h/2:.1f} {x0 + w:.1f},{cy:.1f}'
    a = arred if arred is not None else tam * 0.16
    return (f'<polygon points="{pts}" fill="{cor}" stroke="{cor}" stroke-width="{a:.1f}" '
            f'stroke-linejoin="round"/>')


# ---------------------------------------------------------------- símbolo e ícones
def simbolo(cx=512, cy=512, r=286, esp=70, g='aur', cor_play=CLARO):
    return (f'<path d="{arco_c(cx, cy, r)}" fill="none" stroke="url(#{g})" stroke-width="{esp}" stroke-linecap="round"/>'
            + play(cx + r * 0.10, cy, r * 0.86, cor_play))


def corpo_calivix():
    return simbolo()


def corpo_remote():
    c = (f'<rect x="338" y="96" width="348" height="832" rx="174" fill="{TELA}" stroke="{MOLDURA}" stroke-width="28"/>'
         f'<circle cx="512" cy="196" r="17" fill="{ROSA}"/>'
         + simbolo(512, 378, 118, 34)
         + f'<circle cx="440" cy="590" r="32" fill="#334155"/><circle cx="584" cy="590" r="32" fill="#334155"/>'
         f'<rect x="420" y="684" width="184" height="30" rx="15" fill="#334155"/>'
         f'<rect x="420" y="760" width="184" height="30" rx="15" fill="#334155"/>')
    return c


def corpo_carro():
    # volante: o mesmo anel em degradê, três raios e o play no miolo
    cx, cy, r = 512, 512, 296
    c = (f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="url(#aur)" stroke-width="70"/>'
         f'<path d="M{cx - r + 20} {cy + 24} H{cx + r - 20} M{cx} {cy} V{cy + r - 20}" stroke="{MOLDURA}" '
         f'stroke-width="44" stroke-linecap="round"/>'
         f'<circle cx="{cx}" cy="{cy + 10}" r="122" fill="{TELA}" stroke="{MOLDURA}" stroke-width="28"/>'
         + play(cx + 10, cy + 10, 116, 'url(#aur)'))
    return c


CORPOS = {'calivix': corpo_calivix, 'remote': corpo_remote, 'carro': corpo_carro}


def icone_quadrado(nome):
    return svg(1024, 1024, '<rect width="1024" height="1024" fill="url(#fundo)"/>' + CORPOS[nome](),
               FUNDO + aurora('aur'))


SOMBRA = ('<filter id="sombra" x="-20%" y="-20%" width="140%" height="140%">'
          '<feDropShadow dx="0" dy="12" stdDeviation="14" flood-color="#000" flood-opacity=".35"/></filter>')


def icone_macos(nome, selo=False):
    corpo = (f'<g filter="url(#sombra)"><rect x="100" y="100" width="824" height="824" rx="185" fill="url(#fundo)"/></g>'
             f'<rect x="100.5" y="100.5" width="823" height="823" rx="185" fill="none" stroke="#fff" stroke-opacity=".08"/>'
             f'<g transform="translate(100 100) scale(.8047)">{CORPOS[nome]()}</g>')
    defs = FUNDO + aurora('aur') + SOMBRA
    if selo:
        defs += ('<linearGradient id="selo" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#22d3ee"/>'
                 '<stop offset="1" stop-color="#3b82f6"/></linearGradient>'
                 '<filter id="sombra2" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="14"/></filter>')
        corpo += ('<circle cx="770" cy="780" r="178" fill="#000" fill-opacity=".35" filter="url(#sombra2)"/>'
                  '<circle cx="770" cy="770" r="176" fill="#0b0f17"/>'
                  '<circle cx="770" cy="770" r="154" fill="url(#selo)"/>'
                  '<path d="M770 672 V858 M692 782 L770 860 L848 782" fill="none" stroke="#fff" stroke-width="44" '
                  'stroke-linecap="round" stroke-linejoin="round"/>')
    return svg(1024, 1024, corpo, defs)


# ---------------------------------------------------------------- letreiro (traço único, pontas redondas)
# cada letra: (desenho em quadro de altura 100, largura)
def letra(ch):
    if ch == 'C':
        return (f'<path d="{arco_c(50, 50, 50, 40)}" stroke="url(#auraL)"/>', 100, 'C')
    if ch == 'A':
        return ('<polyline points="0,100 40,0 80,100"/>', 80, '')
    if ch == 'L':
        return ('<polyline points="0,0 0,100 58,100"/>', 58, '')
    if ch == 'I':
        return ('<line x1="0" y1="0" x2="0" y2="100"/>', 0, '')
    if ch == 'V':
        return ('<polyline points="0,0 40,100 80,0"/>', 80, '')
    if ch == 'X':
        return ('<path d="M0 0 L76 100 M76 0 L0 100"/>', 76, '')
    if ch == 'R':
        return ('<path d="M0 100 V0 H36 A26 26 0 0 1 36 52 H0 M34 52 L64 100"/>', 64, '')
    if ch == 'E':
        return ('<path d="M58 0 H0 V100 H58 M0 50 H46"/>', 58, '')
    if ch == 'M':
        return ('<polyline points="0,100 0,0 42,64 84,0 84,100"/>', 84, '')
    if ch == 'O':
        return ('<circle cx="50" cy="50" r="50"/>', 100, '')
    if ch == 'T':
        return ('<path d="M0 0 H72 M36 0 V100"/>', 72, '')
    raise ValueError(ch)


def letreiro(texto, cor, esp=10, gap=36, gid='auraL'):
    """Devolve (svg interno, largura) do nome no quadro de altura 100."""
    x, partes = 0.0, []
    for i, ch in enumerate(texto):
        if ch == ' ':
            x += 60
            continue
        d, w, tipo = letra(ch)
        partes.append(f'<g transform="translate({x:.1f} 0)">{d}</g>')
        x += w + (gap - 10 if tipo == 'C' else gap)
    largura = x - gap
    g = (f'<g fill="none" stroke="{cor}" stroke-width="{esp}" stroke-linecap="round" stroke-linejoin="round">'
         + ''.join(partes) + '</g>')
    return g, largura


def defs_letreiro():
    return aurora('auraL', 0, 1, 1, 0)


def nome_svg(cor, sub=None, escala=1.0):
    g, w = letreiro('CALIVIX', cor)
    pad = 10
    H = 100 + 2 * pad
    corpo = f'<g transform="translate({pad} {pad})">{g}</g>'
    W = w + 2 * pad
    if sub:
        gs, ws = letreiro(sub, 'url(#auraS)', esp=13, gap=44)
        s = 0.42
        y = 100 + pad + 34
        corpo += f'<g transform="translate({pad + w - ws * s:.1f} {y}) scale({s})">{gs}</g>'
        H = y + 100 * s + pad
    defs = defs_letreiro() + aurora('auraS', 0, 0, 1, 0)
    return svg(round(W), round(H), corpo, defs), W, H


# ---------------------------------------------------------------- janela do instalador (640 × 400)
def fundo_dmg(app='Calivix'):
    W, H = 640, 400
    defs = ('<linearGradient id="fundo" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fdfcff"/>'
            '<stop offset=".55" stop-color="#f3f1fd"/><stop offset="1" stop-color="#e9e6fb"/></linearGradient>'
            + aurora('aur') + aurora('aurD', 262, 0, 380, 0, u=True) + defs_letreiro())
    corpo = f'<rect width="{W}" height="{H}" fill="url(#fundo)"/>'
    corpo += (f'<g opacity=".13"><path d="{arco_c(320, 210, 150)}" fill="none" stroke="url(#aur)" stroke-width="30" '
              f'stroke-linecap="round"/></g>'
              + f'<g opacity=".045">' + play(335, 210, 150, ESCURO) + '</g>')
    g, w = letreiro('CALIVIX', ESCURO)
    s = 0.30
    corpo += f'<g transform="translate({(W - w * s) / 2:.1f} 38) scale({s})">{g}</g>'
    cores = [ROSA, '#f76b3c', AMBAR, '#b9b04a', '#6fc6a0', CIANO]
    for i, x in enumerate(range(262, 353, 18)):
        corpo += f'<circle cx="{x}" cy="204" r="4.5" fill="{cores[i]}"/>'
    corpo += f'<polyline points="366,190 380,204 366,218" fill="none" stroke="{CIANO}" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"/>'
    corpo += (f'<text x="320" y="352" text-anchor="middle" font-family="Helvetica Neue, Arial, sans-serif" font-size="14" '
              f'font-weight="500" fill="#3b3a5e">Arraste o {app} para Aplicativos</text>')
    return svg(W, H, corpo, defs)


# ---------------------------------------------------------------- ícones adaptativos (Android)
def frente_adaptativa(nome):
    """Camada da frente do ícone adaptativo: só o desenho, na zona segura (66 de 108 dp)."""
    k = {'calivix': .68, 'remote': .62, 'carro': .66}[nome]
    corpo = f'<g transform="translate(512 512) scale({k}) translate(-512 -512)">{CORPOS[nome]()}</g>'
    return svg(1024, 1024, corpo, aurora('aur'))


def icone_arredondado(nome):
    return svg(1024, 1024, '<rect width="1024" height="1024" rx="228" fill="url(#fundo)"/>' + CORPOS[nome](),
               FUNDO + aurora('aur'))


# ---------------------------------------------------------------- saída
RAIZ = os.path.dirname(AQUI)


def grava(rel, conteudo):
    p = os.path.join(AQUI, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, 'w', encoding='utf-8') as f:
        f.write(conteudo)


def png(svg_rel, destino, w, h=None):
    """Desenha um SVG de marca/ em PNG; destino relativo a marca/ ou caminho absoluto."""
    d = destino if os.path.isabs(destino) else os.path.join(AQUI, destino)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    subprocess.run(['rsvg-convert', '-w', str(w), '-h', str(h or w), os.path.join(AQUI, svg_rel), '-o', d], check=True)


def gerar():
    for nome, pasta in (('calivix', 'play'), ('remote', 'remote'), ('carro', 'carro')):
        grava(f'{pasta}/icone-quadrado.svg', icone_quadrado(nome))
        png(f'{pasta}/icone-quadrado.svg', f'{pasta}/icone-quadrado-1024.png', 1024)
        grava(f'{pasta}/icone-macos.svg', icone_macos(nome))
        png(f'{pasta}/icone-macos.svg', f'{pasta}/icone-macos-1024.png', 1024)
        grava(f'{pasta}/icone-arredondado.svg', icone_arredondado(nome))
        for t in (1024, 180, 64):
            png(f'{pasta}/icone-arredondado.svg', f'{pasta}/icone-arredondado-{t}.png', t)
        grava(f'{pasta}/icone-frente-adaptativo.svg', frente_adaptativa(nome))
    # instalador: ícone do app + seta azul para baixo (padrão do OmniView, Benilab e EndoScope)
    grava('play/icone-instalador.svg', icone_macos('calivix', True))
    png('play/icone-instalador.svg', 'play/icone-instalador-1024.png', 1024)
    png('play/icone-instalador.svg', 'play/dmg/icone-instalador.png', 1024)
    grava('play/dmg/fundo.svg', fundo_dmg())
    png('play/dmg/fundo.svg', 'play/dmg/fundo.png', 640, 400)
    png('play/dmg/fundo.svg', 'play/dmg/fundo@2x.png', 1280, 800)
    # nome estilizado: Calivix, Calivix Remote e Calivix Carro, para fundo claro e escuro
    for sufixo, cor in (('fundo-escuro', CLARO), ('fundo-claro', ESCURO)):
        for sub in (None, 'REMOTE', 'CARRO'):
            s, W, H = nome_svg(cor, sub)
            arq = f'nome/calivix{"-" + sub.lower() if sub else ""}-{sufixo}'
            grava(f'{arq}.svg', s)
            png(f'{arq}.svg', f'{arq}.png', 1920, round(H * 1920 / W))
    previa()


def previa():
    W, H = 1800, 1360
    c = f'<rect width="{W}" height="{H}" fill="#0f1426"/>'

    def t(x, y, s, tam=22, cor='#94a3b8', anc='middle'):
        return (f'<text x="{x}" y="{y}" text-anchor="{anc}" font-family="Helvetica Neue" font-size="{tam}" '
                f'fill="{cor}">{s}</text>')
    c += t(60, 80, 'Calivix — identidade visual', 40, '#e7eaf6', 'start')
    itens = [('play/icone-macos-1024.png', 'Calivix'), ('remote/icone-macos-1024.png', 'Calivix Remote'),
             ('carro/icone-macos-1024.png', 'Calivix Carro'), ('play/icone-instalador-1024.png', 'Instalador (.dmg e .exe)')]
    for i, (f, r) in enumerate(itens):
        x = 60 + i * 430
        c += f'<image href="{f}" x="{x}" y="120" width="360" height="360"/>' + t(x + 180, 520, r)
    c += '<image href="nome/calivix-fundo-escuro.png" x="60" y="580" width="640" preserveAspectRatio="xMinYMin meet"/>'
    c += '<image href="nome/calivix-remote-fundo-escuro.png" x="60" y="790" width="420" preserveAspectRatio="xMinYMin meet"/>'
    c += '<image href="nome/calivix-carro-fundo-escuro.png" x="520" y="790" width="420" preserveAspectRatio="xMinYMin meet"/>'
    c += '<rect x="980" y="570" width="760" height="300" rx="20" fill="#f8fafc"/>'
    c += '<image href="nome/calivix-fundo-claro.png" x="1020" y="590" width="560" preserveAspectRatio="xMinYMin meet"/>'
    c += '<image href="nome/calivix-remote-fundo-claro.png" x="1020" y="760" width="300" preserveAspectRatio="xMinYMin meet"/>'
    c += '<image href="nome/calivix-carro-fundo-claro.png" x="1380" y="760" width="300" preserveAspectRatio="xMinYMin meet"/>'
    c += '<image href="play/dmg/fundo@2x.png" x="60" y="930" width="640" height="400"/>'
    c += t(740, 1000, 'Janela do instalador do Mac', 24, '#94a3b8', 'start')
    for i, p in enumerate(('play', 'remote', 'carro')):
        c += f'<image href="{p}/icone-quadrado-1024.png" x="{1240 + i * 190}" y="960" width="160" height="160"/>'
    c += t(1505, 1150, 'iPhone · iPad · Android', 18)
    grava('previa-identidade.svg', svg(W, H, c))
    png('previa-identidade.svg', 'previa-identidade.png', W, H)


# ---------------------------------------------------------------- aplicar nos apps
def aplicar():
    r = lambda *p: os.path.join(RAIZ, *p)
    # iPhone, iPad e Mac (Mac Catalyst)
    ios = r('play/clients/ios/Recursos/Assets.xcassets')
    png('play/icone-quadrado.svg', f'{ios}/AppIcon.appiconset/icone-1024.png', 1024)
    for t in (16, 32, 128, 256, 512):
        png('play/icone-macos.svg', f'{ios}/AppIcon.appiconset/mac-{t}@1x.png', t)
        png('play/icone-macos.svg', f'{ios}/AppIcon.appiconset/mac-{t}@2x.png', t * 2)
    png('play/icone-quadrado.svg', f'{ios}/Marca.imageset/marca.png', 180)
    # Calivix Remote (iPhone e relógio)
    rem = r('play/clients/remote')
    for d in ('Recursos', 'Relogio/Recursos'):
        png('remote/icone-quadrado.svg', f'{rem}/{d}/Assets.xcassets/AppIcon.appiconset/icone-1024.png', 1024)
    png('remote/icone-quadrado.svg', f'{rem}/Recursos/Assets.xcassets/Marca.imageset/marca.png', 1024)
    # Android: Calivix (box, celular) e Calivix Carro
    for app, pasta, legado in (('play/android', 'play', True), ('carro', 'carro', False)):
        res = r(app, 'app/src/main/res')
        for dpi, k in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
            png(f'{pasta}/icone-frente-adaptativo.svg', f'{res}/mipmap-{dpi}/ic_launcher_frente.png', round(108 * k))
            if legado:
                png(f'{pasta}/icone-arredondado.svg', f'{res}/mipmap-{dpi}/ic_launcher.png', round(48 * k))
    # servidor (páginas, atalhos) e loja do Umbrel
    png('play/icone-arredondado.svg', r('play/server/public/icone.png'), 180)
    png('play/icone-arredondado.svg', r('play/clients/desktop/local/icone.png'), 180)
    icons = r('play/server/public/tvs/icons')
    for t in (180, 192, 512):
        png('play/icone-arredondado.svg', f'{icons}/icon-{t}.png', t)
    with open(os.path.join(AQUI, 'play/icone-arredondado.svg'), encoding='utf-8') as f:
        open(f'{icons}/icon.svg', 'w', encoding='utf-8').write(f.read())
    png('play/icone-arredondado.svg', r('umbrel/adalberto-calivix-play/icon.png'), 256)
    print('Ícones aplicados nos apps, no servidor e no pacote do Umbrel.')


if __name__ == '__main__':
    gerar()
    if '--aplicar' in sys.argv:
        aplicar()
    print('Identidade gerada em marca/play, marca/remote, marca/carro e marca/nome.')
