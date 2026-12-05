FROM node:24-alpine

# ffmpeg: leitura dos vídeos, miniaturas, legendas e versões mais leves (HLS).
# mesa-va-gallium: conversão pela placa de vídeo (VAAPI) quando o servidor tem uma.
RUN apk add --no-cache tini tzdata ffmpeg mesa-va-gallium alsa-utils

# Ao vivo › No Ar: o transmissor (go2rtc) roda num segundo contêiner com esta mesma imagem (veja o
# docker-compose do Umbrel); o alsa-utils (amixer) liga a captura de som das placas antes de transmitir.
COPY --from=alexxit/go2rtc:1.9.14 /usr/local/bin/go2rtc /usr/local/bin/go2rtc

WORKDIR /app
COPY package.json ./
COPY src ./src
# public: player (/app/), gestão (/) e as TVs (/tvs/, com o núcleo do ADB e os launchers)
COPY public ./public

ENV NODE_ENV=production \
    PORT=8798 \
    DATA_DIR=/data

VOLUME ["/data"]
EXPOSE 8798

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s CMD wget -qO- http://127.0.0.1:8798/api/situacao || exit 1

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "src/index.js"]
