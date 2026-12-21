# dock-of-the-baikal

*Sittin' on the dock of the Baïkal, watchin' the calendars sync.*

Docker image for [Baïkal](https://github.com/sabre-io/Baikal), the CalDAV/CardDAV server, on `php:8.5-apache`. It is built from the upstream release zip.

## Volumes

These two paths hold all persistent data. Back them up.

- `/var/www/baikal/config`: configuration (`baikal.yaml`)
- `/var/www/baikal/Specific`: database and other instance data

On every start the container runs `chown -R www-data:www-data /var/www/baikal`, so data from older images with a different owner works without manual fixes.

## Bumping the Baïkal version

Change `ARG BAIKAL_VERSION` in the `Dockerfile` and push.

## Bumping the PHP version

Change the `FROM php:X.Y-apache` line in the `Dockerfile` and push. Only move to a PHP version that Baïkal's release notes say it supports.

## Adding a patch

Put a `*.patch` file in `patches/`. Patches are applied with `patch -p1` from inside the `baikal/` folder, so paths must be relative to it (for example `a/Core/...`, `b/Core/...`).

## Running

The container listens on port 80 (plain HTTP). Run it behind a reverse proxy that terminates TLS. `/.well-known/caldav` and `/.well-known/carddav` redirect to `/dav.php`.

## Testing

`./scripts/smoke-test.sh` builds the image, starts a throwaway container and checks the PHP and Baïkal versions, the `.well-known` redirects (also behind a TLS proxy), that `config/` and `Specific/` aren't reachable, that there are no PHP warnings, and a CalDAV round trip with Digest auth. Run it before pushing a version bump. It needs Docker and port 8080 (override with `PORT=...`).
