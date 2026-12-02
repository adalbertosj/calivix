// Ponte entre a página do Calivix Play (que vem do servidor) e o app: versão, nome do computador,
// troca de servidor e atualização automática. É tudo o que a página enxerga do computador.
const { contextBridge, ipcRenderer } = require('electron');

const info = ipcRenderer.sendSync('info');
contextBridge.exposeInMainWorld('CalivixPlayShell', {
  plataforma: info.plataforma,
  versao: info.versao,
  aparelho: info.aparelho,
  servidor: info.servidor,
  padrao: info.padrao,
  trocarServidor: () => ipcRenderer.invoke('servidor:trocar'),
  voltar: () => ipcRenderer.invoke('servidor:voltar'),
  testar: (endereco) => ipcRenderer.invoke('servidor:testar', endereco),
  usar: (origem) => ipcRenderer.invoke('servidor:usar', origem),
  atualizar: (pedido) => ipcRenderer.invoke('atualizar', pedido),
  aoConectar: (fn) => ipcRenderer.on('conexao', (_e, d) => fn(d)),
});
