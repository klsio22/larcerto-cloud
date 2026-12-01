# Runner de testes da app/: PHP 8.4 (como a app), Composer, Node e o Chromium do Playwright.
# Fica fora de app/ para a app publicada nao ter composer.json/vendor (REQ07).
FROM php:8.4-cli

RUN apt-get update \
 && apt-get install -y --no-install-recommends git unzip nodejs npm \
 && docker-php-ext-install sockets \
 && rm -rf /var/lib/apt/lists/*

COPY --from=composer:2.11.1 /usr/bin/composer /usr/bin/composer

# Mesma versao do "playwright" no package.json, para o Pest achar este build do navegador.
ARG PLAYWRIGHT_VERSION=1.64.1
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright
RUN npx -y "playwright@${PLAYWRIGHT_VERSION}" install --with-deps chromium \
 && chmod -R a+rX /ms-playwright \
 && rm -rf /var/lib/apt/lists/* /root/.npm
