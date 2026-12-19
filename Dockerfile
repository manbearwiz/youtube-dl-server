#
# youtube-dl Server Dockerfile
#
# https://github.com/nbr23/youtube-dl-server
#

ARG YOUTUBE_DL=yt-dlp
FROM --platform=$BUILDPLATFORM node:22-alpine AS nodebuild

WORKDIR /app
COPY ./front/package*.json /app
RUN npm ci
COPY ./front /app
RUN npm run build

FROM python:alpine AS venv
ENV PYTHON_ENV="/usr/local/python-env" \
    UV_PROJECT_ENVIRONMENT="/usr/local/python-env" \
    UV_PYTHON_DOWNLOADS=never \
    UV_LINK_MODE=copy \
    UV_COMPILE_BYTECODE=1

RUN apk add --no-cache g++ git && pip install uv --break-system-packages
WORKDIR /build
COPY ./pyproject.toml ./uv.lock ./
RUN uv sync --locked --no-dev --no-install-project

FROM venv AS test
ENV PATH="${PYTHON_ENV}/bin:$PATH"
COPY ./README.md ./
COPY ./ydl_server ./ydl_server
RUN uv sync --locked --no-dev --no-editable

WORKDIR /usr/src/app
COPY ./tests ./tests

CMD ["python", "-m", "unittest", "discover", "-s", "tests", "-v"]

FROM scratch AS src
COPY ./README.md /build/
COPY ./ydl_server /build/ydl_server
COPY --from=nodebuild /app/dist /build/ydl_server/static

FROM venv AS venv-yt-dlp
RUN uv sync --locked --no-dev --no-install-project --extra yt-dlp
COPY --from=src /build /build
RUN uv sync --locked --no-dev --no-editable --extra yt-dlp

FROM venv AS venv-youtube-dl
RUN uv sync --locked --no-dev --no-install-project --extra youtube-dl
COPY --from=src /build /build
RUN uv sync --locked --no-dev --no-editable --extra youtube-dl


FROM python:alpine AS base
ENV PYTHON_ENV="/usr/local/python-env"
ARG ATOMICPARSLEY=0
ARG YDLS_RELEASE_DATE

ENV YDLS_RELEASE_DATE=$YDLS_RELEASE_DATE

WORKDIR /usr/src/app
RUN apk add --no-cache ffmpeg tzdata mailcap && \
  if [ $ATOMICPARSLEY == 1 ]; then apk add --no-cache -X http://dl-cdn.alpinelinux.org/alpine/edge/testing atomicparsley; ln /usr/bin/atomicparsley /usr/bin/AtomicParsley || true; fi

VOLUME "/youtube-dl"
VOLUME "/app_config"

FROM base AS yt-dlp
ARG TARGETPLATFORM
COPY --from=venv-yt-dlp $PYTHON_ENV $PYTHON_ENV
RUN if [ "$TARGETPLATFORM" != "linux/arm/v7" ]; then apk add --no-cache deno; fi

FROM base AS youtube-dl
COPY --from=venv-youtube-dl $PYTHON_ENV $PYTHON_ENV

FROM ${YOUTUBE_DL}

EXPOSE 8080

ENV YOUTUBE_DL=$YOUTUBE_DL
ENV YDL_CONFIG_PATH='/app_config'
ENV PATH="${PYTHON_ENV}/bin:$PATH"
ENV PYTHONUNBUFFERED=1

CMD [ "youtube-dl-server" ]

HEALTHCHECK CMD wget 127.0.0.1:8080/api/info --spider -q -Y off
