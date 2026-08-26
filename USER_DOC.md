# User Documentation

This document explains how to run and use the Inception infrastructure. It is aimed at
an end user or administrator, not at a developer modifying the project. For setup and
development details, see `DEV_DOC.md`.

---

## 1. What this stack provides

The project runs a small self-hosted WordPress website inside Docker containers. Each
service runs in its own container, built from a custom Dockerfile — no pre-built
application images are pulled from Docker Hub.

| Service | Role | Reachable from |
|---|---|---|
| `nginx` | Web server and TLS endpoint. The only way into the infrastructure. | Host, port **443** |
| `wordpress` | WordPress + PHP-FPM. Generates the pages. | Internal network only |
| `mariadb` | Database. Stores posts, users, settings. | Internal network only |
| `static-site` *(bonus)* | A separate static resume page, served through NGINX. | Internal network only |

Only NGINX publishes a port to the host, and only **443** over **TLSv1.2 / TLSv1.3**.
The database and the PHP application are not reachable from outside the Docker network.

```
                    ┌─────────────────────────────────────────┐
   browser          │  docker network: inception              │
   :443 ──── TLS ───┼──▶ nginx ──▶ wordpress:9000 ──▶ mariadb  │
                    │        └───▶ static-site:3000           │
                    └─────────────────────────────────────────┘
```

---

## 2. Before first use

Two things must be true on the host machine.

**The domain must resolve.** The site answers only for its configured domain name.
Add it to `/etc/hosts` once:

```bash
echo "127.0.0.1 gbazin.42.fr" | sudo tee -a /etc/hosts
```

**The data directories must exist**, since the volumes are bind-mounted there:

```bash
mkdir -p /home/gbazin/data/wordpress /home/gbazin/data/mariadb
```

---

## 3. Starting and stopping

All commands are run from the repository root, where the `Makefile` is.

| Command | What it does |
|---|---|
| `make` | Build the images and start the mandatory stack (nginx, wordpress, mariadb). |
| `make bonus` | Same, plus the static site container. |
| `make down` | Stop and remove the containers. **Data is kept.** |
| `make re` | Full rebuild from scratch. |
| `make clean` | Stop the containers and remove the Docker volumes. |
| `make fclean` | `clean`, plus remove all unused images and build cache. |

The first `make` takes a few minutes: it installs packages, downloads WordPress, and
initialises the database. Later starts take a few seconds.

> **Warning — `make clean` and `make fclean` destroy the database and the WordPress
> files.** Every post, page, and uploaded image is lost. Use `make down` for normal
> shutdowns.

---

## 4. Accessing the site

| What | Address |
|---|---|
| Website | `https://gbazin.42.fr` |
| Admin panel | `https://gbazin.42.fr/wp-admin` |
| Static resume *(bonus)* | `https://gbazin.42.fr/resume/` |

**About the certificate warning.** The TLS certificate is self-signed, so the browser
will warn that the connection is not trusted. This is expected — a certificate for a
local domain cannot be signed by a public authority. Choose *Advanced* and proceed.

The site is served over HTTPS only. There is no port 80 and no HTTP-to-HTTPS redirect,
by design: 443 is the single entry point.

---

## 5. Credentials

### Where they live

Credentials are split in two, and neither part is committed to Git.

**Passwords** are stored one per file in the `secrets/` directory at the repository
root, and are mounted into the containers at runtime at `/run/secrets/`:

| File | Used for |
|---|---|
| `secrets/db_password.txt` | The database user WordPress connects with |
| `secrets/db_root_password.txt` | The MariaDB root account |
| `secrets/wp_admin_password.txt` | The WordPress administrator |
| `secrets/wp_user_password.txt` | The second (non-admin) WordPress user |

**Non-secret settings** — usernames, database name, domain, site title — are in
`srcs/.env`.

To read a password, print the file:

```bash
cat secrets/wp_admin_password.txt
```

### Two accounts exist

The WordPress administrator username is set by `WP_ADMIN_USER` in `srcs/.env`. A second
account with the `author` role is created from `WP_USER`. The administrator name
deliberately does not contain the word *admin*.

### Changing a password

Editing a secret file is **not** enough on its own. The database and the WordPress
install are created on first launch and keep the values they were given then, so the
services must be reinitialised:

```bash
# 1. edit the secret file, with no trailing newline:
printf 'my_new_password' > secrets/db_password.txt

# 2. destroy the existing data
make clean
sudo rm -rf /home/gbazin/data/mariadb/* /home/gbazin/data/wordpress/*

# 3. rebuild
make
```

> The `printf` form matters. `echo` appends a newline, which becomes part of the
> password and causes login failures that look like the password is simply wrong.

To change only the WordPress admin password without losing the site, use the admin
panel instead: **Users → Profile → Set New Password**.

---

## 6. Checking that everything is running

### Are the containers up?

```bash
docker ps
```

You should see `nginx`, `wordpress`, and `mariadb` (plus `static-site` if you used
`make bonus`), all with status `Up`. A container that keeps restarting will show
`Restarting` — check its logs.

### Does the site answer?

```bash
curl -kI https://gbazin.42.fr
```

`HTTP/1.1 200 OK` means the full chain works: TLS terminated, request passed to
PHP-FPM, page rendered from the database. The `-k` flag tells curl to accept the
self-signed certificate.

### Is the database reachable?

```bash
docker exec -it mariadb mysql -u wpuser -p -e "SHOW DATABASES;"
```

Enter the password from `secrets/db_password.txt`. The `wordpress` database should be
listed.

### Reading logs

```bash
docker logs nginx
docker logs wordpress
docker logs mariadb
docker compose -f srcs/docker-compose.yml logs -f   # all services, live
```

A healthy `wordpress` container ends with `[wp] ready` and then goes quiet — PHP-FPM
logs nothing when it is working normally. A healthy `mariadb` ends with a line about
being ready for connections.

### Does data survive a restart?

```bash
make down
make
```

Reload the site. Posts published before the restart must still be there. If they are
not, the volumes are not persisting correctly.

---

## 7. Common problems

| Symptom | Likely cause |
|---|---|
| Browser cannot find the site | The `/etc/hosts` entry is missing. |
| Certificate warning | Expected. The certificate is self-signed. |
| `502 Bad Gateway` | The `wordpress` container is not running. Check `docker logs wordpress`. |
| `502` on `/resume/` only | The stack was started with `make`, not `make bonus`. |
| `Error establishing a database connection` | MariaDB is still starting, or credentials were changed without reinitialising. |
| Site is empty after a restart | `make clean` or `make fclean` was used instead of `make down`. |

MariaDB takes around 30–60 seconds to initialise on the very first launch. During that
time WordPress waits for it and logs `[wp] waiting for mariadb...`. This is normal and
resolves on its own.
