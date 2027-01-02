# Câmeras compartilhadas (versão 1)

Formato aberto para um aplicativo mostrar as câmeras que outro já tem abertas, no mesmo servidor ou em outro.
Não depende de marca: qualquer aplicativo pode **compartilhar** (quem tem as câmeras) ou **assistir** (quem as
mostra). O vídeo passa como é, sem comprimir de novo. Uma câmera USB só pode ser aberta por um programa de cada
vez; com este formato, ninguém a disputa.

Quem administra o aplicativo que compartilha aprova cada pedido e escolhe as câmeras. Saber o endereço não basta.

## 1. Anúncio (sem senha)

`GET /.well-known/shared-cameras`, na porta HTTP normal do aplicativo:

```json
{ "format": "shared-cameras", "version": 1, "id": "a3f1…", "app": "Nome do aplicativo", "server": "Sala", "api": "/api/shared-cameras" }
```

- `id`: fixo por instalação (letras, números, `-` e `_`, até 64). Evita mostrar o mesmo aplicativo duas vezes.
- `api`: caminho, na mesma origem, onde ficam as rotas abaixo.
- Não diz nomes nem quantidade de câmeras. Com o compartilhamento desligado, responde 404.
- Um aplicativo auxiliar, cujas câmeras são compartilhadas por outro servidor, responde com `at` no lugar de `api`:
  `{ "format": "shared-cameras", "version": 1, "id": "…", "app": "…", "at": "http://192.168.0.10:8788" }`.
  O `id` é o do servidor apontado. Quem assiste segue `at` uma vez só.

## 2. Pedido de acesso

`POST {api}/requests` com `{ "client": "Calivix", "device": "nome do servidor", "id": "id fixo de quem pede" }`
→ `201 { "request": "…", "secret": "…", "code": "4821", "expires": 600 }`

- `code`: quatro números, mostrados nos dois lados, para a pessoa aprovar o pedido certo.
- `expires`: segundos de validade. Um pedido novo do mesmo `id` substitui o anterior.
- Quem compartilha limita os pedidos por endereço e o total em espera (resposta 429).

`GET {api}/requests/{request}` com `Authorization: Bearer {secret}`
→ `{ "status": "pending" | "approved" | "denied" | "expired", "token": "…" }`

O `token` só vem em `approved`, e pode ser lido de novo até o pedido vencer. Quem assiste pergunta a cada 3 s.

## 3. Câmeras

Tudo daqui em diante com `Authorization: Bearer {token}` (nunca no endereço, que acaba em registros).

`GET {api}/cameras` →

```json
{ "server": "Sala", "cameras": [
  { "id": "cam1", "name": "Entrada", "codec": "h265", "width": 1920, "height": 1080, "fps": 30, "audio": true, "online": true, "usb": "328f:00a8:A0001" }
] }
```

- Só as câmeras aprovadas. Câmera em modo de privacidade sai da lista.
- `id`: letras, números, `-` e `_`, até 64. Não muda quando a câmera muda de nome.
- `codec`: `h264` ou `h265`. `width`, `height`, `fps`, `online` e `usb` podem faltar.
- `usb`: `fabricante:modelo:número de série` do aparelho USB, como no Linux (`idVendor:idProduct:serial`), só se ele
  tiver número de série. Quem assiste no mesmo servidor reconhece a câmera e deixa de mostrá-la como "em uso".

`GET {api}/cameras/{id}/frame.jpg` → um quadro JPEG, para a miniatura.

`GET {api}/cameras/{id}/stream.mp4?audio=1` → MP4 fragmentado sem fim (`video/mp4`), ao vivo.

- Vídeo **copiado** da origem, sem comprimir de novo, começando num quadro completo.
- Com `audio=1`, o som vem em Opus, AAC ou FLAC. Sem `audio`, só a imagem.
- A conexão fecha quando a câmera para, o acesso é removido ou a câmera sai dele. Quem assiste tenta de novo.

`DELETE {api}/access` → `204`: quem assiste desistiu do acesso.

## 4. Respostas de erro

`{ "error": "frase para a pessoa" }` com 401 (acesso removido: peça de novo), 404 (câmera fora do acesso),
429 (pedidos demais) ou 503 (câmera sem imagem agora). Quem assiste não segue redirecionamentos.

## 5. Como achar os aplicativos

Com porta no endereço, só ela é consultada. Sem porta, e só em endereços de rede particular ou da Tailnet, quem
assiste procura o anúncio nas portas abertas daquele servidor. O aplicativo que compartilha precisa de uma porta
acessível na rede e de o anúncio não exigir o login do painel do servidor.
