FROM node:24-alpine

# ffmpeg: leitura dos vídeos, miniaturas, legendas e versões mais leves (HLS).
# mesa-va-gallium: conversão pela placa de vídeo (VAAPI) quando o servidor tem uma.
RUN apk add --no-cache tini tzdata ffmpeg mesa-va-gallium

WORKDIR /app
COPY package.json ./
COPY src ./src
COPY public ./public

ENV NODE_ENV=production \
    PORT=8798 \
    DATA_DIR=/data

VOLUME ["/data"]
EXPOSE 8798

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s CMD wget -qO- http://127.0.0.1:8798/api/situacao || exit 1

ENTRYPOINT ["/sbin/tini", "--"]
CMD ["node", "src/index.js"]
