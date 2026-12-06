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
//   m <dx> <dy>      move a seta do mouse (pixels relativos)
//   b <botões>       botões do mouse apertados (1 = esquerdo, 2 = direito, 0 = nenhum)
//   w <n>            rolagem (positivo = para cima)
//   M                tira o mouse (a seta some)
// Responde "pronto" quando o controle está criado. Sai quando a entrada fecha (e o Android tira os aparelhos).
#include <fcntl.h>
#include <linux/uhid.h>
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
  0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x03, 0x81, 0x06, // x, y, roda
  0xC0, 0xC0,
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

static void mouse(int fd, int botoes, int dx, int dy, int roda) {
  // passos de no máximo 127 (o relato tem um byte com sinal)
  do {
    int x = dx > 127 ? 127 : dx < -127 ? -127 : dx, y = dy > 127 ? 127 : dy < -127 ? -127 : dy;
    unsigned char r[4] = { (unsigned char)botoes, (unsigned char)(signed char)x, (unsigned char)(signed char)y, (unsigned char)(signed char)roda };
    relato(fd, r, 4);
    dx -= x; dy -= y; roda = 0;
  } while (dx || dy);
}

int main(void) {
  int ctl = criar("Calivix Remote", DESC_CONTROLE, sizeof DESC_CONTROLE, 0xCA11);
  if (ctl < 0) return 1;
  int txt = -1; long usoTxt = 0;
  int rato = -1, botoes = 0; long usoRato = 0;
  printf("pronto\n"); fflush(stdout);
  char linha[64]; size_t n = 0;
  struct pollfd p[1] = { { 0, POLLIN, 0 } };
  for (;;) {
    int r = poll(p, 1, 1000);
    if (txt >= 0 && agora_ms() - usoTxt > 30000) { desfazer(txt); txt = -1; }
    if (rato >= 0 && agora_ms() - usoRato > 120000) { desfazer(rato); rato = -1; botoes = 0; }
    if (r <= 0) continue;
    char c;
    ssize_t lido = read(0, &c, 1);
    if (lido <= 0) break;
    if (c != '\n') { if (n < sizeof linha - 1) linha[n++] = c; continue; }
    linha[n] = 0; n = 0;
    int a = 0, b = 0;
    char cmd = linha[0];
    sscanf(linha + 1, "%i %i", &a, &b);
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
      case 'm': case 'b': case 'w':
        if (rato < 0) { rato = criar("Calivix Remote (mouse)", DESC_MOUSE, sizeof DESC_MOUSE, 0xCA13); botoes = 0; }
        if (rato < 0) break;
        usoRato = agora_ms();
        if (cmd == 'm') mouse(rato, botoes, a, b, 0);
        else if (cmd == 'b') { botoes = a & 7; mouse(rato, botoes, 0, 0, 0); }
        else mouse(rato, botoes, 0, 0, a);
        break;
      case 'M':
        if (rato >= 0) { desfazer(rato); rato = -1; botoes = 0; }
        break;
    }
  }
  if (txt >= 0) desfazer(txt);
  if (rato >= 0) desfazer(rato);
  desfazer(ctl);
  return 0;
}
