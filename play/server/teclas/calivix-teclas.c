// calivix-teclas: teclado virtual (uhid) que o servidor do Calivix coloca na TV pelo ADB para o controle remoto.
// "input keyevent" abre uma máquina Java a cada tecla (~1 s numa TV box); por aqui a tecla chega na hora.
// O usuário shell do Android pode abrir /dev/uhid (grupo uhid) sem root.
//
// Dois aparelhos virtuais:
//   controle: setas, Enter, números, Backspace e as teclas de mídia (sem letras: o Android não o trata como
//             teclado de verdade e o teclado da tela continua aparecendo);
//   texto:    teclado completo, criado só quando chega texto e desfeito depois de 30 s sem uso;
//   mouse:    seta de mouse (superfície de toque do controle), criado no primeiro movimento e desfeito
//             com "M" ou depois de 2 min sem uso (a seta some da TV).
// Comandos, um por linha, pela entrada padrão (o fluxo exec: do ADB):
//   k <uso>          aperta e solta a tecla <uso> (HID, página de teclado) no controle
//   K <uso> / U      aperta / solta (tecla segurada)
//   c <uso>          aperta e solta a tecla de mídia <uso> (HID, página de consumo)
//   C <uso> / u      aperta / solta a tecla de mídia
//   t <uso> <mods>   tecla no teclado de texto (mods: bits do Shift etc.)
//   a <x> <y>        leva a seta do mouse até o pixel (x, y) da tela da TV (posição absoluta)
//   z <larg> <alt>   tamanho da tela da TV (para limitar a posição; padrão 1920x1080)
//   h                volta a seta ao canto (acerta a posição, caso algo mais tenha movido a seta)
//   m <dx> <dy>      move a seta do mouse (pixels relativos, a partir de onde ela está)
//   b <botões>       botões do mouse apertados (1 = esquerdo, 2 = direito, 0 = nenhum)
//   w <n>            rolagem (positivo = para cima)
//   M                tira o mouse (a seta some) e a tela de toque
//   p <x> <y> <t>    toque na tela no pixel (x, y): t = 1 dedo encostado (ou arrastando), 0 = dedo solto (2.0.27:
//                    sobre a imagem da TV o clique vira toque, e a seta do Android não aparece)
//   r <x> <y> <d>    rolagem por toque: encosta em (x, y), arrasta <d> pixels na vertical e solta, sem embalo
//                    Se o Android desta box não tratar o toque como tela de toque (kernel sem hid-multitouch), "p" e
//                    "r" passam a usar o mouse (clique e roda no mesmo ponto; a seta aparece, mas funciona igual).
// Responde "pronto" quando o controle está criado. Sai quando a entrada fecha (e o Android tira os aparelhos).
#include <fcntl.h>
#include <dirent.h>
#include <linux/input.h>
#include <linux/uhid.h>
#include <sys/ioctl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static const unsigned char DESC_CONTROLE[] = {
  0x05, 0x01, 0x09, 0x06, 0xA1, 0x01, 0x85, 0x01,             // teclado, relato 1
  0x95, 0x01, 0x75, 0x08, 0x15, 0x1E, 0x25, 0x52,             // uma tecla: 0x1E (1) até 0x52 (seta para cima);
  0x05, 0x07, 0x19, 0x1E, 0x29, 0x52, 0x81, 0x00,             // 0 fica fora da faixa = nenhuma tecla
  0xC0,
  0x05, 0x0C, 0x09, 0x01, 0xA1, 0x01, 0x85, 0x02,             // consumo (mídia), relato 2
  0x15, 0x00, 0x26, 0xFF, 0x03, 0x19, 0x00, 0x2A, 0xFF, 0x03,
  0x75, 0x10, 0x95, 0x01, 0x81, 0x00,
  0xC0,
};
static const unsigned char DESC_TEXTO[] = {
  0x05, 0x01, 0x09, 0x06, 0xA1, 0x01,
  0x05, 0x07, 0x19, 0xE0, 0x29, 0xE7, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x08, 0x81, 0x02, // modificadores
  0x95, 0x01, 0x75, 0x08, 0x81, 0x01,
  0x95, 0x06, 0x75, 0x08, 0x15, 0x00, 0x26, 0xFF, 0x00, 0x05, 0x07, 0x19, 0x00, 0x29, 0x65, 0x81, 0x00,
  0xC0,
};

static const unsigned char DESC_MOUSE[] = {
  0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x09, 0x01, 0xA1, 0x00,
  0x05, 0x09, 0x19, 0x01, 0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x95, 0x03, 0x75, 0x01, 0x81, 0x02, // 3 botões
  0x95, 0x01, 0x75, 0x05, 0x81, 0x01,
  0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x16, 0x01, 0x80, 0x26, 0xFF, 0x7F, 0x75, 0x10, 0x95, 0x02, 0x81, 0x06, // x, y (16 bits)
  0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,                                     // roda
  0xC0, 0xC0,
};

// Tela de toque (um dedo), no formato multitoque do Windows: o driver hid-multitouch a trata como tela direta
// (INPUT_PROP_DIRECT) e o Android entrega os toques no ponto, sem mostrar seta nenhuma.
static const unsigned char DESC_TOQUE[] = {
  0x05, 0x0D, 0x09, 0x04, 0xA1, 0x01, 0x85, 0x01,
  0x09, 0x22, 0xA1, 0x02,
  0x09, 0x42, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x01, 0x81, 0x02, // dedo encostado
  0x95, 0x07, 0x81, 0x03,
  0x09, 0x51, 0x75, 0x08, 0x95, 0x01, 0x81, 0x02,                         // número do contato
  0x05, 0x01, 0x15, 0x00, 0x26, 0xFF, 0x7F, 0x75, 0x10, 0x95, 0x01,
  0x09, 0x30, 0x81, 0x02, 0x09, 0x31, 0x81, 0x02,                         // x, y (0 a 32767)
  0xC0,
  0x05, 0x0D, 0x09, 0x54, 0x15, 0x00, 0x25, 0x01, 0x75, 0x08, 0x95, 0x01, 0x81, 0x02, // contatos neste relato
  0xC0,
};

static long agora_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000L + t.tv_nsec / 1000000; }

static int criar(const char *nome, const unsigned char *desc, size_t n, unsigned produto) {
  int fd = open("/dev/uhid", O_RDWR | O_CLOEXEC);
  if (fd < 0) { perror("uhid"); return -1; }
  struct uhid_event ev; memset(&ev, 0, sizeof ev);
  ev.type = UHID_CREATE2;
  strncpy((char *)ev.u.create2.name, nome, sizeof ev.u.create2.name - 1);
  memcpy(ev.u.create2.rd_data, desc, n); ev.u.create2.rd_size = n;
  ev.u.create2.bus = 0x03; ev.u.create2.vendor = 0x1209; ev.u.create2.product = produto; ev.u.create2.version = 1;
  if (write(fd, &ev, sizeof ev) != sizeof ev) { perror("criar"); close(fd); return -1; }
  // espera o driver ligar (UHID_START) e dá tempo de o Android abrir o aparelho
  struct pollfd p = { fd, POLLIN, 0 };
  long fim = agora_ms() + 2000;
  while (agora_ms() < fim && poll(&p, 1, 200) > 0) { struct uhid_event r; if (read(fd, &r, sizeof r) > 0 && r.type == UHID_START) break; }
  usleep(250000);
  return fd;
}
static void desfazer(int fd) { struct uhid_event ev; memset(&ev, 0, sizeof ev); ev.type = UHID_DESTROY; write(fd, &ev, sizeof ev); close(fd); }

static void relato(int fd, const unsigned char *d, size_t n) {
  struct uhid_event ev; memset(&ev, 0, sizeof ev);
  ev.type = UHID_INPUT2; ev.u.input2.size = n; memcpy(ev.u.input2.data, d, n);
  write(fd, &ev, sizeof ev);
}
static void tecla(int fd, int uso) { unsigned char r[2] = { 1, (unsigned char)uso }; relato(fd, r, 2); }
static void midia(int fd, int uso) { unsigned char r[3] = { 2, uso & 0xFF, (uso >> 8) & 0xFF }; relato(fd, r, 3); }
static void texto(int fd, int uso, int mods) { unsigned char r[8] = { (unsigned char)mods, 0, (unsigned char)uso, 0, 0, 0, 0, 0 }; relato(fd, r, 8); }

// Relato do mouse: botões, x e y (16 bits) e roda.
static void relatoMouse(int fd, int botoes, int dx, int dy, int roda) {
  unsigned char r[6] = { (unsigned char)botoes, dx & 0xFF, (dx >> 8) & 0xFF, dy & 0xFF, (dy >> 8) & 0xFF, (unsigned char)(signed char)roda };
  relato(fd, r, 6);
}

// A seta na posição certa, sem a aceleração do Android: ele só acelera quando os movimentos chegam a menos de
// 40 ms um do outro (com mais tempo, ele considera a seta parada e o movimento seguinte vai 1 para 1).
// Então os movimentos saem de 50 em 50 ms, cada um de uma vez até o ponto pedido: a seta da TV vai exatamente
// para onde a seta do aparelho que controla está (ela começa num canto conhecido: o de cima à esquerda).
#define INTERVALO 50
static int rato = -1, botoes = 0, larg = 1920, alt = 1080;
static long posX = 0, posY = 0, alvoX = 0, alvoY = 0;
static long ultimoMov = 0, usoRato = 0;

static int criarRato(void) {
  if (rato >= 0) return rato;
  rato = criar("Calivix Remote (mouse)", DESC_MOUSE, sizeof DESC_MOUSE, 0xCA13);
  if (rato < 0) return -1;
  botoes = 0;
  relatoMouse(rato, 0, -32767, -32767, 0); // para o canto de cima à esquerda
  posX = posY = alvoX = alvoY = 0;
  ultimoMov = agora_ms();
  return rato;
}
static void tirarRato(void) { if (rato >= 0) { desfazer(rato); rato = -1; botoes = 0; } }
// leva a seta até o alvo, se já deu o intervalo (espera = 1: espera o intervalo, para um clique sair no lugar certo)
static void seguir(int espera) {
  if (rato < 0 || (alvoX == posX && alvoY == posY)) return;
  long falta = ultimoMov + INTERVALO - agora_ms();
  if (falta > 0) { if (!espera) return; usleep(falta * 1000); }
  long dx = alvoX - posX, dy = alvoY - posY;
  if (dx > 32767) dx = 32767; if (dx < -32767) dx = -32767;
  if (dy > 32767) dy = 32767; if (dy < -32767) dy = -32767;
  relatoMouse(rato, botoes, (int)dx, (int)dy, 0);
  posX += dx; posY += dy; ultimoMov = agora_ms();
}
static void mirar(long x, long y) {
  alvoX = x < 0 ? 0 : x > larg - 1 ? larg - 1 : x;
  alvoY = y < 0 ? 0 : y > alt - 1 ? alt - 1 : y;
}

static int toque = -1;
static long usoToque = 0;
static void relatoToque(int fd, int x, int y, int encostado) {
  int fx = larg > 1 ? (int)((long)x * 32767 / (larg - 1)) : 0, fy = alt > 1 ? (int)((long)y * 32767 / (alt - 1)) : 0;
  if (fx < 0) fx = 0; if (fx > 32767) fx = 32767; if (fy < 0) fy = 0; if (fy > 32767) fy = 32767;
  unsigned char r[8] = { 1, (unsigned char)(encostado ? 1 : 0), 0, fx & 0xFF, fx >> 8, fy & 0xFF, fy >> 8, 1 };
  relato(fd, r, 8);
}
static void tirarToque(void) { if (toque >= 0) { desfazer(toque); toque = -1; } }

// O Android desta box viu o aparelho de toque como tela de toque (INPUT_PROP_DIRECT e eixos de posição)?
// 1 = sim, 0 = não (aí o toque vai pelo mouse), -1 = não deu para ver (fica o toque).
static int toqueDireto(void) {
  for (int tenta = 0; tenta < 10; tenta++) {
    DIR *d = opendir("/dev/input");
    if (!d) return -1;
    struct dirent *e; int achou = -1;
    while ((e = readdir(d))) {
      if (strncmp(e->d_name, "event", 5)) continue;
      char cam[64]; snprintf(cam, sizeof cam, "/dev/input/%s", e->d_name);
      int fd = open(cam, O_RDONLY | O_CLOEXEC);
      if (fd < 0) continue;
      char nome[128] = ""; ioctl(fd, EVIOCGNAME(sizeof nome - 1), nome);
      if (!strcmp(nome, "Calivix Remote (toque)")) {
        unsigned char prop[8] = { 0 }, abs[8] = { 0 };
        ioctl(fd, EVIOCGPROP(sizeof prop), prop);
        ioctl(fd, EVIOCGBIT(EV_ABS, sizeof abs), abs);
        int direto = (prop[INPUT_PROP_DIRECT / 8] >> (INPUT_PROP_DIRECT % 8)) & 1;
        int eixos = ((abs[ABS_X / 8] >> (ABS_X % 8)) & 1) || ((abs[ABS_MT_POSITION_X / 8] >> (ABS_MT_POSITION_X % 8)) & 1);
        achou = direto && eixos;
      }
      close(fd);
      if (achou >= 0) break;
    }
    closedir(d);
    if (achou >= 0) return achou;
    usleep(100000);
  }
  return -1;
}
static int semToque = 0; // 1: esta box não aceita o toque; ele vai pelo mouse

int main(void) {
  int ctl = criar("Calivix Remote", DESC_CONTROLE, sizeof DESC_CONTROLE, 0xCA11);
  if (ctl < 0) return 1;
  int txt = -1; long usoTxt = 0;
  printf("pronto\n"); fflush(stdout);
  char linha[64]; size_t n = 0;
  struct pollfd p[1] = { { 0, POLLIN, 0 } };
  for (;;) {
    int espera = 1000;
    if (rato >= 0 && (alvoX != posX || alvoY != posY)) { long f = ultimoMov + INTERVALO - agora_ms(); espera = f > 0 ? (int)f : 0; }
    int r = poll(p, 1, espera);
    seguir(0);
    if (txt >= 0 && agora_ms() - usoTxt > 30000) { desfazer(txt); txt = -1; }
    if (rato >= 0 && agora_ms() - usoRato > 120000) tirarRato();
    if (toque >= 0 && agora_ms() - usoToque > 120000) tirarToque();
    if (r <= 0) continue;
    char c;
    ssize_t lido = read(0, &c, 1);
    if (lido <= 0) break;
    if (c != '\n') { if (n < sizeof linha - 1) linha[n++] = c; continue; }
    linha[n] = 0; n = 0;
    int a = 0, b = 0, d = 0;
    char cmd = linha[0];
    sscanf(linha + 1, "%i %i %i", &a, &b, &d);
    switch (cmd) {
      case 'k': tecla(ctl, a); usleep(12000); tecla(ctl, 0); break;
      case 'K': tecla(ctl, a); break;
      case 'U': tecla(ctl, 0); break;
      case 'c': midia(ctl, a); usleep(12000); midia(ctl, 0); break;
      case 'C': midia(ctl, a); break;
      case 'u': midia(ctl, 0); break;
      case 't':
        if (txt < 0) txt = criar("Calivix Remote (texto)", DESC_TEXTO, sizeof DESC_TEXTO, 0xCA12);
        if (txt < 0) break;
        usoTxt = agora_ms();
        texto(txt, a, b); usleep(8000); texto(txt, 0, 0); usleep(4000);
        break;
      case 'z': if (a > 0 && b > 0) { larg = a; alt = b; } break;
      case 'h':
        if (rato < 0) break;
        { long f = ultimoMov + INTERVALO - agora_ms(); if (f > 0) usleep(f * 1000); }
        relatoMouse(rato, botoes, -32767, -32767, 0);
        posX = posY = 0; ultimoMov = agora_ms();
        seguir(0);
        break;
      case 'a': case 'm': case 'b': case 'w':
        if (criarRato() < 0) break;
        usoRato = agora_ms();
        if (cmd == 'a') mirar(a, b);
        else if (cmd == 'm') mirar(alvoX + a, alvoY + b);
        else if (cmd == 'b') { seguir(1); botoes = a & 7; relatoMouse(rato, botoes, 0, 0, 0); }
        else { seguir(1); relatoMouse(rato, botoes, 0, 0, a); }
        seguir(0);
        break;
      case 'M':
        tirarRato();
        tirarToque();
        break;
      case 'p': case 'r':
        if (toque < 0 && !semToque) {
          tirarRato(); // a seta do mouse sai da TV: quem mostra onde vai o toque é a seta de quem controla
          toque = criar("Calivix Remote (toque)", DESC_TOQUE, sizeof DESC_TOQUE, 0xCA14);
          if (toque >= 0 && toqueDireto() == 0) { tirarToque(); semToque = 1; fprintf(stderr, "toque pelo mouse\n"); }
          else if (toque < 0) semToque = 1;
        }
        if (semToque) { // o mesmo gesto pelo mouse: a seta vai ao ponto, o botão aperta e solta, a roda rola
          if (criarRato() < 0) break;
          usoRato = agora_ms();
          mirar(a, b);
          if (cmd == 'p') { seguir(1); if ((botoes & 1) != (d ? 1 : 0)) { botoes = d ? 1 : 0; relatoMouse(rato, botoes, 0, 0, 0); } }
          else { int n = alt > 0 ? d * 9 / alt : 0; if (!n) n = d > 0 ? 1 : -1; seguir(1); relatoMouse(rato, botoes, 0, 0, n); }
          seguir(0);
          break;
        }
        usoToque = agora_ms();
        if (cmd == 'p') { relatoToque(toque, a, b, d); break; }
        // rolagem: arrasta devagar e segura parado antes de soltar (sem o embalo da lista)
        for (int i = 0; i <= 10; i++) { relatoToque(toque, a, b + d * i / 10, 1); usleep(16000); }
        usleep(120000);
        relatoToque(toque, a, b + d, 0);
        break;
    }
  }
  if (txt >= 0) desfazer(txt);
  tirarRato();
  desfazer(ctl);
  return 0;
}
