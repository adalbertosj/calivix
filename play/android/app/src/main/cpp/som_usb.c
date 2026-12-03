// Calivix Play — som da placa de captura USB (UAC). O Android da box não cria a entrada de áudio da
// placa, e a API Java do USB não faz transferências "isócronas" (as do áudio). Aqui elas são feitas
// direto pelo usbdevfs, no descritor de arquivo de uma UsbDeviceConnection só do som.
#include <jni.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <linux/usbdevice_fs.h>
#include <android/log.h>

#define TAG "PlaySomUsb"
#define NURB 6   // pedidos em voo
#define NPKT 8   // pacotes por pedido (8 ms a 1 pacote por ms)

typedef struct {
    int fd, ep, mps;
    volatile int ativo;
    struct usbdevfs_urb *urbs[NURB];
    unsigned char *bufs[NURB];
} Som;

static int enviar(Som *s, int i) {
    struct usbdevfs_urb *u = s->urbs[i];
    memset(u, 0, sizeof(*u) + NPKT * sizeof(struct usbdevfs_iso_packet_desc));
    u->type = USBDEVFS_URB_TYPE_ISO;
    u->endpoint = s->ep;
    u->flags = USBDEVFS_URB_ISO_ASAP;
    u->buffer = s->bufs[i];
    u->buffer_length = s->mps * NPKT;
    u->number_of_packets = NPKT;
    u->usercontext = (void *) (long) i;
    for (int k = 0; k < NPKT; k++) u->iso_frame_desc[k].length = s->mps;
    return ioctl(s->fd, USBDEVFS_SUBMITURB, u);
}

JNIEXPORT jlong JNICALL Java_com_calivix_play_SomUsb_abrirNativo(JNIEnv *env, jclass c, jint fd, jint ep, jint mps) {
    Som *s = calloc(1, sizeof(Som));
    s->fd = fd; s->ep = ep; s->mps = mps; s->ativo = 1;
    for (int i = 0; i < NURB; i++) {
        s->urbs[i] = calloc(1, sizeof(struct usbdevfs_urb) + NPKT * sizeof(struct usbdevfs_iso_packet_desc));
        s->bufs[i] = calloc(NPKT, mps);
    }
    for (int i = 0; i < NURB; i++) {
        if (enviar(s, i) < 0) {
            __android_log_print(ANDROID_LOG_ERROR, TAG, "SUBMITURB %d: %s", i, strerror(errno));
            s->ativo = 0;
            return -errno;
        }
    }
    return (jlong) (long) s;
}

/** Espera o próximo pedido completar e copia o som dele (só os bytes que chegaram) para `saida`. */
JNIEXPORT jint JNICALL Java_com_calivix_play_SomUsb_lerNativo(JNIEnv *env, jclass c, jlong h, jbyteArray saida) {
    Som *s = (Som *) (long) h;
    struct usbdevfs_urb *u = NULL;
    if (!s || !s->ativo) return -1;
    while (ioctl(s->fd, USBDEVFS_REAPURB, &u) < 0) {
        if (errno == EINTR) continue;
        return -errno;
    }
    int i = (int) (long) u->usercontext, total = 0, cap = (*env)->GetArrayLength(env, saida);
    jbyte *dst = (*env)->GetByteArrayElements(env, saida, NULL);
    if (u->status == 0) {
        for (int k = 0; k < u->number_of_packets; k++) {
            int n = u->iso_frame_desc[k].actual_length;
            if (u->iso_frame_desc[k].status != 0 || n <= 0) continue;
            if (total + n > cap) n = cap - total;
            memcpy(dst + total, s->bufs[i] + k * s->mps, n);
            total += n;
        }
    }
    (*env)->ReleaseByteArrayElements(env, saida, dst, 0);
    if (s->ativo && enviar(s, i) < 0) {
        __android_log_print(ANDROID_LOG_ERROR, TAG, "reenvio: %s", strerror(errno));
        return -errno;
    }
    return total;
}

JNIEXPORT void JNICALL Java_com_calivix_play_SomUsb_pararNativo(JNIEnv *env, jclass c, jlong h) {
    Som *s = (Som *) (long) h;
    if (!s) return;
    s->ativo = 0;
    for (int i = 0; i < NURB; i++) ioctl(s->fd, USBDEVFS_DISCARDURB, s->urbs[i]);
}

/** Depois que o fio de leitura saiu: recolhe o que sobrou e libera a memória. */
JNIEXPORT void JNICALL Java_com_calivix_play_SomUsb_liberarNativo(JNIEnv *env, jclass c, jlong h) {
    Som *s = (Som *) (long) h;
    if (!s) return;
    struct usbdevfs_urb *u;
    for (int tent = 0; tent < 50; tent++) {
        if (ioctl(s->fd, USBDEVFS_REAPURBNDELAY, &u) < 0) { if (errno == EAGAIN) break; }
    }
    for (int i = 0; i < NURB; i++) { free(s->urbs[i]); free(s->bufs[i]); }
    free(s);
}
