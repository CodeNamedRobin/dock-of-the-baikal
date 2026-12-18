# dock-of-the-baikal

*Sittin' on the dock of the Baïkal, watchin' the calendars sync.*

Docker image for [Baïkal](https://github.com/sabre-io/Baikal), the CalDAV/CardDAV server, on `php:8.4-apache`. It is built from the upstream release zip.

## Volumes

These two paths hold all persistent data. Back them up.

- `/var/www/baikal/config`: configuration (`baikal.yaml`)
- `/var/www/baikal/Specific`: database and other instance data

On every start the container runs `chown -R www-data:www-data /var/www/baikal`, so data from older images with a different owner works without manual fixes.

## Bumping the Baïkal version

Change `ARG BAIKAL_VERSION` in the `Dockerfile` and push.

## Adding a patch

Put a `*.patch` file in `patches/`. Patches are applied with `patch -p1` from inside the `baikal/` folder, so paths must be relative to it (for example `a/Core/...`, `b/Core/...`).

## Running

The container listens on port 80 (plain HTTP). Run it behind a reverse proxy that terminates TLS. `/.well-known/caldav` and `/.well-known/carddav` redirect to `/dav.php`.
