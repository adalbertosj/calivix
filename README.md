# Calivix — seus vídeos, o Ao vivo das placas e as suas TVs

Desde a **2.0.0** o Calivix e o Calivix Play são **um app só**, o Calivix (ícone em `marca/play/`, gerado por `marca/identidade.py`):

- **servidor** em `play/server` (Node puro + ffmpeg + go2rtc), pacote do Umbrel em `umbrel/adalberto-calivix-play`
  (o id ficou o do Play para a atualização não mexer nos vídeos e no Ao vivo), imagem `ghcr.io/adalbertosj/calivix-server`
  (tag `vX.Y.Z`);
- **vídeos e Ao vivo**: player em `/app/`, gestão das pastas em `/`;
- **TVs** (o antigo Calivix): interface em `/tvs/`, API em `/tvs/api/...`, MCP do Claude em `/mcp`, código em
  `play/server/src/tvs` e núcleo do ADB em `play/server/public/tvs/core`; dados em `/data/tvs`;
- **apps**: Mac/Windows `play/clients/desktop`, iPhone/iPad `play/clients/mobile`, Android (box do carro)
  `play/android`, e o app separado **Calivix Remote** `play/clients/remote`. Instaladores com atualização
  automática: `play/publicar-apps.sh`.

Versão atual: veja `VERSAO` (uma só para todas as partes; `bash versao.sh 2.0.1` sobe tudo).

O Calivix antigo (só das TVs, até a 1.0.14) saiu da loja do Umbrel e do repositório; a pasta `clients/` da raiz
(os apps dele) fica por enquanto, porque o `marca/gerar.py` ainda grava ícones nela. O texto abaixo descreve como as TVs são ajustadas (o núcleo é o mesmo; hoje quem executa é o servidor).

## Como funciona

```
 iPhone / iPad / Android / Mac / Windows            Umbrel (Tailnet)
 ┌───────────────────────────────┐   HTTPS   ┌──────────────────────────────┐
 │ interface (server/public)     │◀────────▶│ servidor Calivix (Node 22+)  │
 │ + plugin nativo (TCP / rede)  │  pedidos  │ perfis, fila, MCP p/ Claude  │
 └───────────┬───────────────────┘           └──────────────┬───────────────┘
             │ ADB (porta 5555) na rede da TV                │ ADB quando alcança a TV
             ▼                                                ▼
                         TVs Android / Google TV
```

- **Um núcleo só** (`play/server/public/tvs/core/`): cliente ADB em JavaScript puro (RSA, sync, shell), as travas do
  `disable.sh` (núcleo do sistema, dono do Wi-Fi, entrada de TV, tela inicial, canais), registro do estado
  anterior para restaurar, instalação do launcher com volta automática se algo falhar, e o catálogo das 407
  listas testadas do CleanYourTV (`scripts/gerar-catalogo.mjs`).
- **Quem executa**: o servidor, se alcançar a TV (rede de casa ou IP da Tailnet); senão o pedido fica guardado
  e o primeiro aparelho seu que entrar no Wi-Fi daquela TV aplica (o app confere o número de série antes, para
  não mexer em outra TV com o mesmo IP).
- **Uma chave ADB para todos os aparelhos** (distribuída pelo servidor): cada TV pergunta "Permitir
  depuração?" uma vez só.
- **Claude**: o servidor expõe MCP em `/mcp` (token em Ajustes › Claude). Pela tela *Claude* do app você dita
  o pedido; ele vira um item da lista que o Claude lê e executa com as ferramentas `calivix_*`.

## Partes

| Pasta | O quê |
|---|---|
| `server/` | servidor (sem dependências), interface web em `public/`, `Dockerfile` |
| `clients/desktop/` | app Electron (macOS universal, Windows x64); `npm run dist:mac` / `dist:win` |
| `clients/mobile/` | app Capacitor (iOS/iPadOS/Android) com o plugin `CalivixRede` (`native/`) |
| `umbrel/adalberto-calivix-play/` | app da loja do Umbrel (o Calivix; copiar para `benilab-umbrel-store` ao publicar) |
| `marca/` | identidade visual: `python3 marca/identidade.py --aplicar` gera os ícones do Calivix, Remote e Carro, o nome estilizado (`marca/nome`), o ícone e a janela dos instaladores e copia os ícones para os apps (`marca/gerar.py` é o kit antigo, do Calivix 1.x) |
| `INSTALADORES/` | Mac `.dmg`, Windows `.exe`, Android `.apk` |

## Desenvolvimento

```bash
cd server && DATA_DIR=/tmp/calivix-dados node src/index.js      # http://127.0.0.1:8795
cd clients/desktop && npm install && npm start                   # app de computador
cd clients/mobile && npm install && npm run sync                 # projetos iOS/Android
bash clients/mobile/gerar-apk.sh                                 # INSTALADORES/Android/Calivix-<v>.apk
bash clients/mobile/instalar-ios.sh                              # instala nos iPhones/iPads conectados
```

Portas: servidor `8795` (só dentro do contêiner) · loja do Umbrel `8797` · HTTPS na Tailnet `8471`
(`tailscale serve --bg --https=8471 http://127.0.0.1:8797`). O launcher vem de `repo/launcher`
(`./gradlew assembleRelease`) e é copiado para `server/public/launcher/calivix-launcher.apk`.

## Créditos

O catálogo de listas (`server/public/core/catalogo.json`), as travas de segurança e o launcher
(`server/public/launcher/calivix-launcher.apk`) vêm do [CleanYourTV](https://github.com/Gathin23/cleanyourtv),
de Gathin, sob licença MIT (`licencas/CleanYourTV-LICENSE.txt`).
