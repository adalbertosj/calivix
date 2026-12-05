// Controle remoto (Calivix Remote) no Calivix Play: quem fala com as TVs é o servidor do Calivix, que tem o
// cadastro, o pareamento e as conexões. O Calivix Play só faz a ponte (os aparelhos dele continuam entrando só
// com a senha do Play) e sabe qual aparelho está ligado no HDMI de cada placa do No Ar.
// A ligação é feita uma vez, nos Ajustes do Play, com a senha do Calivix: o token fica guardado aqui.
const PADRAO = (process.env.CALIVIX_URL || 'http://host.docker.internal:8797').replace(/\/$/, '');

export function criarControle({ db, gravar, aoVivo }) {
  db.calivix ||= null; // { url, token, ligadoEm }
  const erroCom = (status, msg) => Object.assign(new Error(msg), { status });

  async function chamar(metodo, caminho, corpo, { url = db.calivix?.url, token = db.calivix?.token, espera = 15000 } = {}) {
    if (!url) throw erroCom(409, 'Ligue o Calivix Play ao Calivix nos Ajustes para usar o controle remoto');
    let r;
    try {
      r = await fetch(url + caminho, {
        method: metodo, signal: AbortSignal.timeout(espera),
        headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) },
        body: corpo === undefined ? undefined : JSON.stringify(corpo),
      });
    } catch (e) { throw erroCom(502, 'O Calivix não respondeu (' + (e.name === 'TimeoutError' ? 'demorou demais' : e.message) + ')'); }
    const dados = await r.json().catch(() => ({}));
    if (r.status === 401 && token) throw erroCom(409, 'O Calivix não aceita mais a ligação: ligue de novo nos Ajustes');
    if (!r.ok) throw erroCom(r.status, dados.erro || dados.error || 'O Calivix recusou o pedido');
    return dados;
  }

  async function ligar({ senha, url }) {
    const base = String(url || PADRAO).trim().replace(/\/$/, '');
    if (!/^https?:\/\/[\w.:\-[\]]+(\/.*)?$/.test(base)) throw erroCom(400, 'Endereço do Calivix inválido');
    const r = await chamar('POST', '/api/entrar', { senha: String(senha || ''), aparelho: { nome: 'Calivix Play (servidor)', plataforma: 'play' } }, { url: base, token: null });
    db.calivix = { url: base, token: r.token, ligadoEm: new Date().toISOString() };
    gravar();
    return situacao();
  }
  function desligar() { db.calivix = null; gravar(); return { ligado: false }; }

  // Placas do No Ar e o aparelho ligado em cada uma (o app do iPhone controla a que está no ar)
  async function noAr() {
    const l = await aoVivo.lista().catch(() => ({ fontes: [] }));
    return (l.fontes || []).map((f) => ({ placa: f.id, nome: f.nome, aparelho: f.controle || null, assistindo: f.assistindo || 0 }));
  }
  async function situacao() {
    if (!db.calivix) return { ligado: false, endereco: PADRAO, noAr: await noAr() };
    const c = await chamar('GET', '/api/controle');
    return { ligado: true, endereco: db.calivix.url, ...c, noAr: await noAr() };
  }

  // Rotas /api/controle/... (o resto vai direto para o Calivix)
  async function tratar(p, m, lerCorpo) {
    if (p === '/api/controle' && m === 'GET') return situacao();
    if (p === '/api/controle/ligar' && m === 'POST') return ligar(await lerCorpo());
    if (p === '/api/controle/ligar' && m === 'DELETE') return desligar();
    if (p === '/api/controle' && m === 'POST') return chamar('POST', '/api/controle', await lerCorpo());
    const r = /^\/api\/controle\/([a-f0-9]{16})(\/(conectar|parear|codigo|tecla|app))?$/.exec(p);
    if (!r) return undefined;
    const caminho = '/api/controle/' + r[1] + (r[2] || '');
    if (m === 'GET' && !r[2]) return chamar('GET', caminho);
    if (m === 'PATCH' && !r[2]) return chamar('PATCH', caminho, await lerCorpo());
    if (m === 'DELETE' && !r[2]) return chamar('DELETE', caminho);
    if (m === 'POST' && r[2]) return chamar('POST', caminho, await lerCorpo(), { espera: r[3] === 'codigo' || r[3] === 'parear' ? 30000 : 15000 });
    return undefined;
  }
  return { tratar };
}
