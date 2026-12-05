// Controle remoto (Calivix Remote) no player (No Ar) e no app de iPhone: as rotas /api/controle/... são as do
// motor das TVs (src/tvs/controle.js), atendidas no mesmo servidor. Aqui só entra o que o No Ar sabe: qual
// aparelho está ligado no HDMI de cada placa (o app do iPhone controla a que está no ar).
export function criarControle({ tvs, aoVivo }) {
  async function noAr() {
    const l = await aoVivo.lista().catch(() => ({ fontes: [] }));
    return (l.fontes || []).map((f) => ({ placa: f.id, nome: f.nome, aparelho: f.controle || null, assistindo: f.assistindo || 0 }));
  }

  // Devolve true quando respondeu. `ligado` fica sempre true: os apps até a 0.4.10 pediam a senha do Calivix
  // quando ele vinha false (o Play e o Calivix eram servidores separados).
  async function tratar(req, res, p, sessao) {
    if (p === '/api/controle' && req.method === 'GET') {
      const resp = { ligado: true, endereco: '', ...tvs.controle.situacao(), noAr: await noAr() };
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      res.end(JSON.stringify(resp));
      return true;
    }
    if (p === '/api/controle/ligar') {
      res.writeHead(200, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      res.end(JSON.stringify({ ligado: true }));
      return true;
    }
    return tvs.rotear(req, res, p, sessao);
  }
  return { tratar };
}
