// Calivix para macOS e Windows. A interface vem do próprio servidor (endereço/app/), então ela
// está sempre na versão mais nova; este app guarda o endereço do servidor, dá a janela, a tela cheia
// e cuida da atualização automática de si mesmo (o instalador novo vem do servidor).
const { app, BrowserWindow, ipcMain, shell, Menu, net, screen, session, systemPreferences } = require('electron');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');

const NOME = 'Calivix';
// endereço https da Tailnet (tailscale serve no Umbrel, como no Benilab)
const PADRAO = 'https://umbrel-home.tail16dbfe.ts.net:8799';
const ANTIGO = 'http://100.67.135.90:8798';
const CONFIG = () => path.join(app.getPath('userData'), 'config.json');
let janela = null;
let saindo = false;
// testes: dados separados do app de uso (só quando a variável PLAY_DADOS é passada)
// Pasta de dados "Calivix" (endereço do servidor, sessão, janela). Até a 2.0.0 ela se chamava "Calivix Play":
// na primeira vez, a pasta antiga muda de nome e nada se perde.
const DADOS_APP = path.join(app.getPath('appData'), 'Calivix');
const DADOS_VELHOS = path.join(app.getPath('appData'), 'Calivix Play');
if (!process.env.PLAY_DADOS && !fs.existsSync(DADOS_APP) && fs.existsSync(DADOS_VELHOS)) {
  try { fs.renameSync(DADOS_VELHOS, DADOS_APP); } catch {}
}
app.setPath('userData', process.env.PLAY_DADOS || (fs.existsSync(DADOS_APP) || !fs.existsSync(DADOS_VELHOS) ? DADOS_APP : DADOS_VELHOS));

function lerConfig() { try { return JSON.parse(fs.readFileSync(CONFIG(), 'utf8')); } catch { return {}; } }
function gravarConfig(c) { fs.mkdirSync(path.dirname(CONFIG()), { recursive: true }); fs.writeFileSync(CONFIG(), JSON.stringify(c, null, 2)); }
const servidor = () => lerConfig().servidor || '';
// quem usava o endereço http antigo passa para o https (a página segura libera a placa de captura)
try { if (lerConfig().servidor === ANTIGO) gravarConfig({ ...lerConfig(), servidor: PADRAO }); } catch {}

// A placa de captura (aba Ao vivo) só pode ser usada por páginas "seguras" (https). O servidor do
// O Calivix fica na Tailnet, em http: o endereço dele é tratado como seguro neste app. O Chromium
// lê isso ao iniciar, então trocar de servidor reinicia o app.
const ORIGEM_SEGURA = (() => { try { return new URL(servidor()).origin; } catch { return ''; } })();
if (ORIGEM_SEGURA.startsWith('http:')) app.commandLine.appendSwitch('unsafely-treat-insecure-origin-as-secure', ORIGEM_SEGURA);


function normalizar(u) {
  u = String(u || '').trim();
  if (!u) throw new Error('Digite o endereço do servidor');
  if (!/^https?:\/\//i.test(u)) u = 'http://' + u;
  const url = new URL(u);
  if (!url.port && url.protocol === 'http:' && !/\.ts\.net$/.test(url.hostname)) url.port = '8798';
  return url.origin;
}

function nomeAparelho() {
  let n = os.hostname().replace(/\.local$/i, '').replace(/[-_]/g, ' ');
  if (process.platform === 'darwin') {
    try { n = require('node:child_process').execFileSync('scutil', ['--get', 'ComputerName'], { encoding: 'utf8' }).trim() || n; } catch {}
  }
  return n || (process.platform === 'darwin' ? 'Mac' : 'PC');
}

// Abre o Calivix do servidor. Antes, confere se o servidor responde: na Tailnet por um
// celular roteado a conexão às vezes demora ou cai por alguns segundos, então o app tenta de novo
// sozinho, mostrando "Conectando…", e só mostra o erro depois de várias tentativas.
const TENTATIVAS = 4;
let rodada = 0;
let falhasCarga = 0;
const telaLocal = (query) => janela.loadFile(path.join(__dirname, 'local', 'servidor.html'), { query });
const espera = (ms) => new Promise((r) => setTimeout(r, ms));
async function responde(origem) {
  try {
    const r = await net.fetch(`${origem}/api/situacao`, { signal: AbortSignal.timeout(7000), cache: 'no-store' });
    return r.ok;
  } catch { return false; }
}
async function abrirServidor() {
  const s = servidor();
  if (!janela) return;
  if (!s) return telaLocal({});
  const minha = ++rodada;
  let mostrando = false;
  // só mostra "Conectando…" se a resposta demorar
  const aviso = setTimeout(() => { if (minha === rodada && janela) { mostrando = true; telaLocal({ conectando: '1', servidor: s }); } }, 1200);
  let ultimoErro = '';
  for (let i = 1; i <= TENTATIVAS; i++) {
    if (minha !== rodada || !janela) return clearTimeout(aviso);
    if (mostrando) janela.webContents.send('conexao', { tentativa: i, total: TENTATIVAS });
    if (await responde(s)) {
      clearTimeout(aviso);
      if (minha === rodada && janela) janela.loadURL(`${s}/app/`);
      return;
    }
    ultimoErro = 'O servidor não respondeu a tempo';
    if (i < TENTATIVAS) await espera(1500 * i);
  }
  clearTimeout(aviso);
  if (minha === rodada && janela) telaLocal({ erro: ultimoErro, servidor: s });
}

function criarJanela() {
  const area = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  const c = lerConfig();
  janela = new BrowserWindow({
    ...(c.janela || { width: Math.min(1360, area.width), height: Math.min(860, area.height) }),
    minWidth: 420, minHeight: 480, title: NOME, backgroundColor: '#0b1022', show: false,
    titleBarStyle: process.platform === 'darwin' ? 'hiddenInset' : 'default',
    autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: true },
  });
  janela.once('ready-to-show', () => janela.show());
  // a barra de título do Mac fica por cima do conteúdo: um respiro no topo da página
  janela.webContents.on('dom-ready', () => {
    if (process.platform === 'darwin') janela.webContents.insertCSS('header{padding-top:30px!important}.entrada{padding-top:calc(12vh + 20px)!important}#player .barraTopo{padding-top:34px!important}');
  });
  // servidor fora do ar ou endereço errado: volta para a tela do endereço, com o erro
  janela.webContents.on('did-fail-load', (_e, codigo, descricao, url, principal) => {
    if (!principal || codigo === -3 || url.startsWith('file:')) return;
    // o servidor respondeu ao teste mas a página não carregou: tenta de novo uma vez, depois mostra o erro
    if (++falhasCarga >= 2) { falhasCarga = 0; rodada++; return telaLocal({ erro: descricao, servidor: servidor() }); }
    abrirServidor();
  });
  janela.webContents.on('did-finish-load', () => { if (!janela.webContents.getURL().startsWith('file:')) falhasCarga = 0; });
  // links para fora do servidor abrem no navegador
  janela.webContents.setWindowOpenHandler(({ url }) => { if (/^https?:/.test(url)) shell.openExternal(url); return { action: 'deny' }; });
  janela.webContents.on('will-navigate', (e, url) => {
    const s = servidor();
    if (url.startsWith('file:') || (s && url.startsWith(s))) return;
    e.preventDefault();
    if (/^https?:/.test(url)) shell.openExternal(url);
  });
  const guardar = () => { if (!janela.isMaximized() && !janela.isFullScreen()) gravarConfig({ ...lerConfig(), janela: janela.getBounds() }); };
  janela.on('resized', guardar); janela.on('moved', guardar);
  janela.on('closed', () => { janela = null; });
  abrirServidor();
}

// ---------- ponte com a página ----------
const info = () => ({ plataforma: process.platform === 'win32' ? 'windows' : 'mac', versao: app.getVersion(), aparelho: nomeAparelho(), servidor: servidor(), padrao: PADRAO });
ipcMain.on('info', (e) => { e.returnValue = info(); });
ipcMain.handle('servidor:testar', async (_e, endereco) => {
  const origem = normalizar(endereco);
  const r = await net.fetch(`${origem}/api/situacao`, { signal: AbortSignal.timeout(8000) }).catch((e) => { throw new Error(`Sem resposta de ${origem} (${e.message})`); });
  const j = await r.json().catch(() => ({}));
  if (j.marca !== 'Calivix' && j.nome !== 'Calivix' && j.nome !== 'Calivix Play') throw new Error(`${origem} não é um servidor do Calivix`);
  return { origem, versao: j.versao };
});
ipcMain.handle('servidor:usar', async (_e, origem) => {
  const nova = normalizar(origem);
  gravarConfig({ ...lerConfig(), servidor: nova });
  // o endereço "seguro" (para a placa de captura) só vale a partir da próxima abertura
  if (nova !== ORIGEM_SEGURA && nova.startsWith('http:') && app.isPackaged) { saindo = true; app.relaunch(); return app.exit(0); }
  abrirServidor();
});
ipcMain.handle('servidor:trocar', () => { rodada++; return telaLocal({ servidor: servidor(), trocar: '1' }); });
ipcMain.handle('servidor:voltar', () => abrirServidor());

// ---------- atualização automática ----------
// A página pergunta ao servidor se há versão mais nova do app; aqui o instalador é baixado, conferido
// (SHA-256) e aplicado. Windows: o instalador roda em silêncio, fecha este app e abre a versão nova.
// Mac: o .dmg é aberto em segundo plano e o app é trocado na pasta em que está, e abre de novo.
let atualizando = false;
ipcMain.handle('atualizar', async (_e, { url, token, sha256, arquivo }) => {
  if (atualizando) return { ok: true };
  if (!app.isPackaged) throw new Error('a atualização só funciona no app instalado');
  const s = servidor();
  if (!s || !url?.startsWith(s + '/api/apps/baixar/')) throw new Error('Endereço da atualização inválido');
  // os instaladores se chamam Calivix-* (até a 2.0.0, Calivix-Play-*: os dois valem)
  const re = process.platform === 'win32' ? /^Calivix-(Play-)?Instalador-\d+\.\d+\.\d+\.exe$/ : /^Calivix-(Play-)?\d+\.\d+\.\d+\.dmg$/;
  if (!re.test(arquivo || '')) throw new Error('Arquivo de atualização inválido');
  atualizando = true;
  try {
    const res = await net.fetch(url, { headers: token ? { Authorization: `Bearer ${token}` } : {} });
    if (!res.ok) throw new Error(`o servidor respondeu ${res.status}`);
    const dados = Buffer.from(await res.arrayBuffer());
    if (crypto.createHash('sha256').update(dados).digest('hex') !== sha256) throw new Error('o arquivo baixado veio diferente do esperado');
    const dir = path.join(app.getPath('temp'), 'calivix-atualizacao');
    fs.rmSync(dir, { recursive: true, force: true });
    fs.mkdirSync(dir, { recursive: true });
    const baixado = path.join(dir, arquivo);
    fs.writeFileSync(baixado, dados);
    if (process.platform === 'win32') {
      spawn(baixado, ['/S', '--updated', '--force-run'], { detached: true, stdio: 'ignore' }).unref();
    } else {
      // o app em uso: …/Calivix.app/Contents/MacOS/Calivix (quem veio da 0.4.10 continua em Calivix Play.app)
      const atual = path.resolve(process.execPath, '../../..');
      if (!atual.endsWith('.app')) throw new Error('não achei o app instalado');
      fs.accessSync(path.dirname(atual), fs.constants.W_OK);
      const script = path.join(dir, 'trocar.sh');
      fs.writeFileSync(script, `#!/bin/bash
# espera o app fechar, troca pelo da versão nova e abre de novo
while kill -0 ${process.pid} 2>/dev/null; do sleep 0.3; done
PONTO="$(mktemp -d)"
hdiutil attach -quiet -nobrowse -readonly -noautoopen -mountpoint "$PONTO" "${baixado}" || { open "${atual}"; exit 1; }
NOVO="$(ls -d "$PONTO"/*.app | head -1)"
if [ -d "$NOVO" ]; then
  rm -rf "${atual}.antigo" && mv "${atual}" "${atual}.antigo" && ditto "$NOVO" "${atual}" && rm -rf "${atual}.antigo" || { rm -rf "${atual}"; mv "${atual}.antigo" "${atual}"; }
fi
hdiutil detach -quiet "$PONTO"
open "${atual}"
rm -rf "${dir}"
`, { mode: 0o755 });
      spawn('/bin/bash', [script], { detached: true, stdio: 'ignore' }).unref();
    }
    setTimeout(() => { saindo = true; app.exit(0); }, 1200);
    return { ok: true };
  } catch (e) {
    atualizando = false;
    throw e;
  }
});

// ---------- uma única instância (a versão mais nova assume) ----------
const maisNova = (a, b) => {
  const x = String(a).split('.').map(Number), y = String(b).split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) > (y[i] || 0);
  return false;
};
function permissoes() {
  const doServidor = (url) => { const sv = servidor(); return !!sv && String(url || '').startsWith(sv); };
  session.defaultSession.setPermissionCheckHandler((_wc, perm, origem) => perm === 'media' ? doServidor(origem) : true);
  session.defaultSession.setPermissionRequestHandler(async (wc, perm, responder, det) => {
    if (perm !== 'media') return responder(true);
    if (!doServidor(det.requestingUrl || wc.getURL())) return responder(false);
    if (process.platform === 'darwin') {
      const tipos = det.mediaTypes?.length ? det.mediaTypes : ['video', 'audio'];
      for (const t of tipos) {
        const k = t === 'video' ? 'camera' : 'microphone';
        if (systemPreferences.getMediaAccessStatus(k) !== 'granted' && !(await systemPreferences.askForMediaAccess(k))) return responder(false);
      }
    }
    responder(true);
  });
}
function iniciar() {
  permissoes();
  // testes no computador de desenvolvimento: entra com uma sessão de teste
  if (process.env.PLAY_SESSAO && process.env.PLAY_DADOS && servidor()) session.defaultSession.cookies.set({ url: servidor(), name: 'cpt', value: process.env.PLAY_SESSAO, httpOnly: true }).catch(() => {});
  if (process.platform === 'darwin') {
    Menu.setApplicationMenu(Menu.buildFromTemplate([
      { role: 'appMenu', label: NOME },
      { role: 'editMenu', label: 'Editar' },
      { label: 'Visualizar', submenu: [{ role: 'reload', label: 'Recarregar' }, { role: 'togglefullscreen', label: 'Tela cheia' }, { type: 'separator' }, { role: 'zoomIn', label: 'Aumentar' }, { role: 'zoomOut', label: 'Diminuir' }, { role: 'resetZoom', label: 'Tamanho original' }] },
      { role: 'windowMenu', label: 'Janela' },
    ]));
  } else Menu.setApplicationMenu(null);
  criarJanela();
  app.on('activate', () => { if (!janela) criarJanela(); });
}
app.on('second-instance', (_e, _argv, _cwd, dados) => {
  if (dados?.versao && maisNova(dados.versao, app.getVersion())) { saindo = true; app.releaseSingleInstanceLock(); app.exit(0); return; }
  if (janela) { if (janela.isMinimized()) janela.restore(); janela.show(); janela.focus(); } else if (app.isReady()) criarJanela();
});
app.on('window-all-closed', () => { if (process.platform !== 'darwin' || saindo) app.quit(); });
app.on('before-quit', () => { saindo = true; });
(async () => {
  for (let i = 0; i < 10; i++) {
    if (app.requestSingleInstanceLock({ versao: app.getVersion() })) return app.whenReady().then(iniciar);
    await new Promise((r) => setTimeout(r, 500));
  }
  app.quit();
})();
