FROM php:8.5-apache

ARG BAIKAL_VERSION=0.13.1

RUN apt-get update \
 && apt-get install -y --no-install-recommends curl unzip patch \
 && curl -fsSL -o /tmp/baikal.zip \
      https://github.com/sabre-io/Baikal/releases/download/${BAIKAL_VERSION}/baikal-${BAIKAL_VERSION}.zip \
 && unzip -q /tmp/baikal.zip -d /var/www \
 && rm /tmp/baikal.zip \
 && rm -rf /var/lib/apt/lists/*

# Optional local patches: drop *.patch files in patches/ (paths relative to the baikal/ folder)
COPY patches/ /tmp/patches/
RUN cd /var/www/baikal \
 && for p in /tmp/patches/*.patch; do \
      [ -e "$p" ] || continue; \
      patch -p1 < "$p" || exit 1; \
    done \
 && rm -rf /tmp/patches

COPY baikal.conf /etc/apache2/sites-available/000-default.conf
RUN a2enmod rewrite

VOLUME ["/var/www/baikal/config", "/var/www/baikal/Specific"]

# Fix ownership on every start so data restored from any older image just works
CMD ["sh", "-c", "chown -R www-data:www-data /var/www/baikal && exec apache2-foreground"]
