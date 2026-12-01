// Banco do Calivix Play: um JSON só, gravado com atraso curto e de forma atômica (arquivo temporário + rename).
import fs from 'node:fs';
import path from 'node:path';

const VAZIO = () => ({
  senha: null,          // { sal, hash }
  sessoes: {},          // token -> { aparelho, nome, criada, visto }
  bibliotecas: [],      // { id, nome, origem: 'servidor', caminho, criada, varrida }
  videos: {},           // id -> { id, bib, rel, titulo, tamanho, mtime, duracao, largura, altura, vcodec, acodec, legendas, categorias, adicionado, ausente }
  categorias: [],       // { id, nome, ordem }
  progresso: {},        // videoId -> { posicao, duracao, aparelho, em, concluido }
});

export function abrirBanco(dir) {
  fs.mkdirSync(dir, { recursive: true });
  const arq = path.join(dir, 'banco.json');
  let dados = VAZIO();
  if (fs.existsSync(arq)) dados = { ...VAZIO(), ...JSON.parse(fs.readFileSync(arq, 'utf8')) };
  let timer = null;
  const gravarJa = () => {
    clearTimeout(timer); timer = null;
    const tmp = arq + '.tmp';
    fs.writeFileSync(tmp, JSON.stringify(dados));
    fs.renameSync(tmp, arq);
  };
  const gravar = () => { if (!timer) timer = setTimeout(gravarJa, 1500); };
  process.on('SIGTERM', () => { if (timer) gravarJa(); process.exit(0); });
  return { dados, gravar, gravarJa };
}
