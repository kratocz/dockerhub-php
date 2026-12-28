# Example showing how to test this:
#   docker build --build-arg PHP_IMAGE=php:8.2 --target v2_1 --tag test:8.2 .
ARG PHP_IMAGE="php"
FROM ${PHP_IMAGE} AS v1_2

LABEL org.opencontainers.image.authors="krato@krato.cz"

# Debian 11 (Bullseye) is EOL and its security packages were removed from the main mirrors.
RUN if grep -q "VERSION_CODENAME=bullseye" /etc/os-release; then \
        sed -i -E "s#http://(deb|security)\.debian\.org/#http://archive.debian.org/#" /etc/apt/sources.list; \
    fi

RUN apt-get update && apt-get install -y mariadb-client openssh-client zlib1g-dev zip libpng-dev libzip-dev
RUN docker-php-ext-install -j$(nproc) pdo_mysql zip
# The official PHP 8.6+ images do not contain mbstring.
RUN php -m | grep -qx mbstring || ( apt-get install -y libonig-dev && docker-php-ext-install -j$(nproc) mbstring )

RUN test ! -f /usr/sbin/apache2 || a2enmod rewrite

FROM v1_2 AS v1_3

RUN apt-get install -y sendmail libjpeg-dev libjpeg62-turbo-dev libfreetype6-dev
RUN docker-php-ext-install -j$(nproc) mysqli
RUN docker-php-ext-configure gd --with-freetype-dir=/usr --with-png-dir=/usr --with-jpeg-dir=/usr \
    || docker-php-ext-configure gd --with-freetype --with-jpeg --with-png \
    || docker-php-ext-configure gd --with-freetype --with-jpeg
RUN docker-php-ext-install -j$(nproc) gd
# Xdebug is only installed, not enabled (enable it with: docker-php-ext-enable xdebug).
# The official PHP 8.6+ images do not contain pecl, so extensions are built from source there.
# Xdebug 3.5 does not support PHP 8.6: this is the commit of the tag 3.6.0alpha1.
# TODO: Switch to a stable Xdebug 3.6 when it is released.
ARG XDEBUG_PHP86_COMMIT="653e0443683790877b99e4e7a8adedf84b8e298b"
RUN set -e; \
    if php -r 'exit(PHP_VERSION_ID >= 80600 ? 0 : 1);'; then \
        docker-php-source extract; \
        mkdir -p /usr/src/php/ext/xdebug; \
        curl -fsSL -o /tmp/xdebug.tar.gz "https://github.com/xdebug/xdebug/archive/${XDEBUG_PHP86_COMMIT}.tar.gz"; \
        tar -xzf /tmp/xdebug.tar.gz -C /usr/src/php/ext/xdebug --strip-components=1; \
        docker-php-ext-install -j$(nproc) xdebug; \
        docker-php-source delete; \
        rm -r /tmp/xdebug.tar.gz /usr/local/etc/php/conf.d/docker-php-ext-xdebug.ini; \
    elif php -r 'exit(PHP_VERSION_ID >= 80000 ? 0 : 1);'; then \
        pecl install xdebug; \
    elif php -r 'exit(PHP_VERSION_ID >= 70000 ? 0 : 1);'; then \
        pecl install xdebug-3.1.6; \
    fi

FROM v1_3 AS v2_0

RUN apt-get purge -y sendmail
# libssl-dev is needed to compile memcached on Bookworm.
RUN apt-get install -y libmemcached-dev libssl-dev
# memcached 3.4.0 does not compile on PHP 8.6: this is a commit from its master branch with the fix.
# TODO: Switch to a stable release newer than 3.4.0 when it is released.
ARG MEMCACHED_PHP86_COMMIT="f9c47538335df2040a0c2fc2a838ca65e59084fa"
ARG REDIS_PHP86_VERSION="6.4.0"
RUN set -e; \
    if php -r 'exit(PHP_VERSION_ID >= 80600 ? 0 : 1);'; then \
        docker-php-source extract; \
        mkdir -p /usr/src/php/ext/memcached /usr/src/php/ext/redis; \
        curl -fsSL -o /tmp/memcached.tar.gz "https://github.com/php-memcached-dev/php-memcached/archive/${MEMCACHED_PHP86_COMMIT}.tar.gz"; \
        curl -fsSL -o /tmp/redis.tar.gz "https://pecl.php.net/get/redis-${REDIS_PHP86_VERSION}.tgz"; \
        tar -xzf /tmp/memcached.tar.gz -C /usr/src/php/ext/memcached --strip-components=1; \
        tar -xzf /tmp/redis.tar.gz -C /usr/src/php/ext/redis --strip-components=1; \
        docker-php-ext-install -j$(nproc) memcached redis; \
        docker-php-source delete; \
        rm /tmp/memcached.tar.gz /tmp/redis.tar.gz; \
    elif php -r 'exit(PHP_VERSION_ID >= 70000 ? 0 : 1);'; then \
        pecl install memcached --with-libmemcached-dir="/usr"; \
        docker-php-ext-enable memcached; \
        pecl install redis; \
        docker-php-ext-enable redis; \
    fi
# OPcache is built into PHP since 8.5.
RUN php -m | grep -qx "Zend OPcache" || docker-php-ext-install -j$(nproc) opcache
RUN docker-php-ext-enable gd mysqli

FROM v2_0 AS v2_1

RUN test ! -f /usr/sbin/apache2 || a2enmod rewrite remoteip

RUN test ! -f /usr/sbin/apache2 || ( echo "RemoteIPHeader X-Forwarded-For" ; echo "RemoteIPInternalProxy 172.0.0.0/8" ) > /etc/apache2/mods-enabled/remoteip.conf

FROM v2_1 AS latest
