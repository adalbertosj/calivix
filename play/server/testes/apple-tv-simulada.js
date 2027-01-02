// Uma Apple TV de mentira, para testar o motor sem o aparelho: faz o outro lado do pareamento, da verificação e dos
// comandos, e anota o que recebeu em `recebidos`.
import crypto from 'node:crypto';
import net from 'node:net';
import * as A from '../src/tvs/apple-tv.js';

const { num, bytes, N, G, potencia, hkdf, cifrar, decifrar, nonceTexto, nonceConta, tlv, lerTlv, opack, lerOpack } = A;
const sha = (...p) => crypto.createHash('sha512').update(Buffer.concat(p)).digest();
export function simular({ pin = '1234', porta = 0, gemea = null } = {}) { // gemea: a mesma Apple TV depois de reiniciar
  const ltsk = gemea?.ltsk || crypto.generateKeyPairSync('ed25519').privateKey, ltpk = A.cruaDe(ltsk), tvId = gemea?.tvId || Buffer.from(crypto.randomUUID());
  const clientes = gemea?.clientes || new Map(), recebidos = [], sim = { recebidos, clientes, estado: 3, texto: '', recusarSessao: false };
  const srv = net.createServer((s) => {
    let buf = Buffer.alloc(0), cz = null, nE = 0, nS = 0, ps = {}, pv = {};
    s.on('error', () => {});
    let manda2 = null;
    const manda = (tipo, obj) => {
      if (manda2) return manda2(tipo, obj);
      let c = opack(obj); const cab = Buffer.from([tipo, 0, 0, 0]); cab.writeUIntBE(c.length + (cz ? 16 : 0), 1, 3);
      if (cz) c = cifrar(cz.sai, nonceConta(nS++), c, cab);
      s.write(Buffer.concat([cab, c]));
    };
    sim.evento = (i, c) => manda(8, { _i: i, _t: 1, _c: c, _x: 1 });
    sim.derrubar = () => s.destroy();
    s.on('data', (d) => {
      buf = Buffer.concat([buf, d]);
      while (/^(GET|POST) /.test(buf.subarray(0, 5).toString())) { // o pareamento, por AirPlay (na mesma porta, para simplificar)
        const f = buf.indexOf('\r\n\r\n'); if (f < 0) return;
        const cab = buf.subarray(0, f).toString(), n = +(/content-length: (\d+)/i.exec(cab)?.[1] || 0); if (buf.length < f + 4 + n) return;
        const c = Buffer.from(buf.subarray(f + 4, f + 4 + n)); buf = buf.subarray(f + 4 + n);
        const responde = (b) => s.write(Buffer.concat([Buffer.from(`HTTP/1.1 200 OK\r\nContent-Length: ${b.length}\r\n\r\n`), b]));
        if (/^GET \/info /.test(cab)) responde(A.escreverPlist({ statusFlags: sim.senha ? 0x184c4 : 0x18644 }));
        else if (/^POST \/pair-pin-start /.test(cab)) { sim.cliente = /x-apple-client-name: (.*)/i.exec(cab)?.[1]; responde(Buffer.alloc(0)); }
        else if (/^GET /.test(cab)) s.end('HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n'); // outro teste procurando câmeras nas portas vizinhas
        else { const guarda = manda2; manda2 = (_t, o) => responde(o._pd); const t = lerTlv(c); trata(t[6][0] === 1 ? 3 : 4, { _pd: c }); manda2 = guarda; }
      }
      while (buf.length >= 4 && buf.length >= 4 + buf.readUIntBE(1, 3)) {
        const n = buf.readUIntBE(1, 3), cab = buf.subarray(0, 4); let c = buf.subarray(4, 4 + n); buf = buf.subarray(4 + n);
        if (cz) c = decifrar(cz.entra, nonceConta(nE++), c, cab);
        trata(cab[0], lerOpack(c));
      }
    });
    function trata(tipo, m) {
      const t = m._pd ? lerTlv(m._pd) : null;
      if (tipo === 3) {
        ps.sal = crypto.randomBytes(16); ps.b = num(crypto.randomBytes(32));
        ps.v = potencia(G, num(sha(ps.sal, sha(Buffer.from('Pair-Setup:' + pin)))), N);
        ps.B = bytes((num(sha(bytes(N), bytes(G))) * ps.v + potencia(G, ps.b, N)) % N);
        return manda(4, { _pd: tlv([[6, [2]], [2, ps.sal], [3, ps.B]]) });
      }
      if (tipo === 4 && t[6][0] === 3) {
        const S = potencia(num(t[3]) * potencia(ps.v, num(sha(t[3], ps.B)), N) % N, ps.b, N); ps.K = sha(bytes(S));
        const p = A.srpProvas(ps.sal, t[3], ps.B, ps.K);
        return manda(4, { _pd: p.M1.equals(t[4]) ? tlv([[6, [4]], [4, p.M2]]) : tlv([[6, [4]], [7, [2]]]) });
      }
      if (tipo === 4 && t[6][0] === 5) {
        const k = hkdf(ps.K, 'Pair-Setup-Encrypt-Salt', 'Pair-Setup-Encrypt-Info'), d = lerTlv(decifrar(k, nonceTexto('PS-Msg05'), t[5]));
        const ok = crypto.verify(null, Buffer.concat([hkdf(ps.K, 'Pair-Setup-Controller-Sign-Salt', 'Pair-Setup-Controller-Sign-Info'), d[1], d[3]]), A.publica('ed25519', d[3]), d[10]);
        if (!ok) return manda(4, { _pd: tlv([[6, [6]], [7, [2]]]) });
        clientes.set(d[1].toString(), d[3]); sim.nome = lerOpack(d[17]).name;
        const as = crypto.sign(null, Buffer.concat([hkdf(ps.K, 'Pair-Setup-Accessory-Sign-Salt', 'Pair-Setup-Accessory-Sign-Info'), tvId, ltpk]), ltsk);
        return manda(4, { _pd: tlv([[6, [6]], [5, cifrar(k, nonceTexto('PS-Msg06'), tlv([[1, tvId], [3, ltpk], [10, as]]))]]) });
      }
      if (tipo === 5) {
        const { privateKey } = crypto.generateKeyPairSync('x25519'); pv = { minha: A.cruaDe(privateKey), dela: t[3] };
        pv.s = crypto.diffieHellman({ privateKey, publicKey: A.publica('x25519', t[3]) }); pv.k = hkdf(pv.s, 'Pair-Verify-Encrypt-Salt', 'Pair-Verify-Encrypt-Info');
        const as = crypto.sign(null, Buffer.concat([pv.minha, tvId, pv.dela]), ltsk);
        return manda(6, { _pd: tlv([[6, [2]], [3, pv.minha], [5, cifrar(pv.k, nonceTexto('PV-Msg02'), tlv([[1, tvId], [10, as]]))]]) });
      }
      if (tipo === 6) {
        const d = lerTlv(decifrar(pv.k, nonceTexto('PV-Msg03'), t[5])), pk = clientes.get(d[1].toString());
        const ok = pk && crypto.verify(null, Buffer.concat([pv.dela, d[1], pv.minha]), A.publica('ed25519', pk), d[10]);
        manda(6, { _pd: ok ? tlv([[6, [4]]]) : tlv([[6, [4]], [7, [2]]]) });
        if (ok) cz = { entra: hkdf(pv.s, '', 'ClientEncrypt-main'), sai: hkdf(pv.s, '', 'ServerEncrypt-main') };
        return;
      }
      recebidos.push([m._i, m._c]);
      if (m._t !== 2) return;
      let r = {};
      if (m._i === 'FetchAttentionState') r = { state: sim.estado };
      if (m._i === '_hidC' && m._c._hBtS === 2 && m._c._hidC === 12) sim.estado = 1;
      if (m._i === '_hidC' && m._c._hBtS === 2 && m._c._hidC === 13) sim.estado = 3;
      if (m._i === 'FetchLaunchableApplicationsEvent') r = sim.apps || Object.fromEntries(Array.from({ length: 20 }, (_, i) => ['com.app.n' + i, 'App ' + i]).concat([['com.netflix.Netflix', 'Netflix']]));
      if (m._i === '_tiStart' && sim.teclado) r = { _tiD: A.escreverPlist({ $top: { sessionUUID: new A.Uid(1) }, $objects: ['$null', { 'NS.uuidbytes': sim.teclado }] }) };
      manda(8, m._i === '_launchApp' && m._c._bundleID === 'nao.existe' ? { _t: 3, _x: m._x, _em: 'sem app' } : { _t: 3, _x: m._x, _c: r });
    }
  });
  return new Promise((ok) => srv.listen(porta, '127.0.0.1', () => ok(Object.assign(sim, { porta: srv.address().port, tvId, ltsk, fechar: () => { srv.close(); sim.derrubar?.(); } }))));
}
