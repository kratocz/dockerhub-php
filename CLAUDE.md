# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

This repository builds extended PHP Docker images based on official PHP images. Images are published to Docker Hub at `krato/php` with multiple PHP versions (8.2–8.6) and configurations (CLI, Apache, default Debian, Bookworm).

## Architecture

### Multi-stage Dockerfile Structure

The Dockerfile uses multi-stage builds with versioned targets (`v1_2`, `v1_3`, `v2_0`, `v2_1`, `latest`):

- **v1_2**: Base layer - MySQL client, SSH, zip, PNG support, pdo_mysql extension
- **v1_3**: Adds sendmail, GD library (with JPEG/PNG/FreeType), mysqli, xdebug (version-specific, installed but not enabled)
- **v2_0**: Removes sendmail, adds memcached, redis, opcache
- **v2_1**: Apache configuration - enables remoteip module with X-Forwarded-For header support for proxies
- **latest**: Alias to v2_1

Version-specific behavior is decided by `PHP_VERSION_ID` or `php -m` inside the build, not by the image name:

- **PHP 8.6+**: the official images have no `pecl` and no mbstring, and are ZTS. mbstring is added in v1_2. xdebug, memcached and redis are built from source with `docker-php-ext-install`; the versions are pinned in `ARG`s in the Dockerfile. Return to stable xdebug and memcached releases once they support PHP 8.6.
- **PHP 8.5+**: OPcache is built into PHP, `docker-php-ext-install opcache` would fail.
- **PHP 8.1 and older and Bullseye** are no longer built (dropped 2026-12-28). Their last tags stay on Docker Hub.

Each stage builds on the previous, allowing users to select feature sets via tag suffixes (e.g., `8.4-apache-1` uses v1_3).

### GitHub Actions Workflow

The publish workflow (.github/workflows/publish.yml) runs daily at 17:45 UTC and on every push:

- Builds matrix of PHP versions × web servers × OS versions
- Only pushes to Docker Hub on `main` branch; a push to `main` rebuilds and republishes all tags
- GitHub disables the scheduled workflow after 60 days without repository activity (it happened on 2025-12-15). Check with `gh workflow list --all`, enable with `gh workflow enable publish.yml`
- Uses `lucacome/docker-image-update-checker` to rebuild only when base images update (on scheduled runs)
- Builds all version stages (1.2, 1.3, 2.0, 2.1) with appropriate tags
- `publish.yml` holds the matrix and calls the reusable workflow `build-image.yml` for each item. It builds amd64 and arm64 on native runners (`.github/scripts/build.sh`), pushes them without a tag, and then joins them under the final tags (`.github/scripts/publish.sh`). Tags change only if both platforms were built.
- Docker Hub allows a free account 200 pulls (manifest downloads) per 6 hours and then answers `429 Too Many Requests`. Do not use `docker buildx imagetools create` for publishing: it needs 32 of them per image.
- The `latest` tag points to PHP 8.5 CLI (`latest_php_version` in the workflow)

## Common Commands

### Build Locally

Test a specific configuration:
```bash
docker build --build-arg PHP_IMAGE=php:8.5 --target v2_1 --tag test:8.5 .
```

Build different stages:
```bash
docker build --build-arg PHP_IMAGE=php:8.4-apache --target v1_3 --tag test:8.4-apache-1 .
docker build --build-arg PHP_IMAGE=php:8.4-bookworm --target v2_0 --tag test:8.4-bookworm-2.0 .
```

### Test Locally

Run built image:
```bash
docker run -it test:8.5 php -v
```

### Workflow Testing

The workflow only pushes on `main` branch. To test workflow changes without publishing, push to a non-main branch. The branch name must not contain `/`, because the trigger pattern is `*`.

## Key Configuration

- **Latest PHP version**: `latest_php_version` in .github/workflows/publish.yml
- **Supported PHP versions**: `matrix.php_version` in .github/workflows/publish.yml
- **OS versions**: `matrix.os_version` in .github/workflows/publish.yml (empty = default Debian of the official image)
- **Docker Hub credentials**: Stored in GitHub secrets (`DOCKER_USERNAME`, `DOCKER_PASSWORD`)
