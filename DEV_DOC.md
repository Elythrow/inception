# Developer Documentation

How to set up, build, and work on this project. For day-to-day usage, see `USER_DOC.md`.

---

## 1. Prerequisites

| Requirement | Notes |
|---|---|
| A virtual machine | Required by the subject. Debian 12 (bookworm) or later. |
| Docker Engine | Installed from Docker's official repository, not Debian's. |
| Docker Compose v2+ | The `docker compose` CLI plugin, **not** the deprecated `docker-compose` Python binary. |
| `make` | `sudo apt install make` |

### Installing Docker on Debian

```bash
# remove any distro-packaged versions first
sudo apt remove -y docker.io docker-compose docker-doc podman-docker containerd runc

sudo apt update
sudo apt install -y ca-certificates curl gnupg

sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

sudo usermod -aG docker $USER
sudo systemctl enable --now docker
```

Log out and back in for the group change to apply, then verify:

```bash
docker compose version
docker run hello-world     # must work without sudo
```

> Being in the `docker` group is equivalent to root access on the host, since any
> member can bind-mount the host filesystem into a container. Acceptable on a
> disposable VM; not something to do on a shared machine.

---

## 2. Repository layout

```
.
├── Makefile
├── USER_DOC.md
├── DEV_DOC.md
├── .gitignore
├── secrets/                          # NOT committed
│   ├── db_password.txt
│   ├── db_root_password.txt
│   ├── wp_admin_password.txt
│   └── wp_user_password.txt
└── srcs/
    ├── .env                          # NOT committed
    ├── docker-compose.yml
    ├── bonus/
    │   └── static-site/
    │       ├── Dockerfile
    │       └── site/index.html
    └── requirements/
        ├── mariadb/
        │   ├── Dockerfile
        │   ├── conf/50-server.cnf
        │   └── tools/init.sh
        ├── nginx/
        │   ├── Dockerfile
        │   └── conf/default.conf
        └── wordpress/
            ├── Dockerfile
            ├── conf/www.conf
            └── tools/init.sh
```

---

## 3. Setting up from scratch

### 3.1 Host preparation

```bash
mkdir -p /home/gbazin/data/wordpress /home/gbazin/data/mariadb
echo "127.0.0.1 gbazin.42.fr" | sudo tee -a /etc/hosts
```

The data directories must exist before the first `make`. A bind mount to a missing
path fails with a misleading error.

### 3.2 Configuration — `srcs/.env`

Non-sensitive settings only. No passwords in this file.

```ini
MYSQL_DATABASE=wordpress
MYSQL_USER=wpuser
MYSQL_HOST=mariadb
DOMAIN_NAME=gbazin.42.fr
WP_TITLE=Inception
WP_ADMIN_USER=gbazin
WP_ADMIN_EMAIL=gbazin@student.42.fr
WP_USER=editor
WP_USER_EMAIL=editor@student.42.fr
```

`MYSQL_HOST=mariadb` is the Compose service name. Docker's embedded DNS resolves it to
the container's address on the `inception` network.

`WP_ADMIN_USER` must not contain `admin`, `Admin`, `administrator`, or similar. This is
an explicit subject requirement.

### 3.3 Secrets

One password per file, created at the repository root:

```bash
mkdir -p secrets
printf 'change_me_db'        > secrets/db_password.txt
printf 'change_me_root'      > secrets/db_root_password.txt
printf 'change_me_wp_admin'  > secrets/wp_admin_password.txt
printf 'change_me_wp_user'   > secrets/wp_user_password.txt
```

Use `printf`, not `echo`. A trailing newline becomes part of the password and produces
authentication failures that are hard to distinguish from a wrong password.

Compose declares them and mounts them per service:

```yaml
secrets:
  db_password:
    file: ../secrets/db_password.txt
  db_root_password:
    file: ../secrets/db_root_password.txt
  wp_admin_password:
    file: ../secrets/wp_admin_password.txt
  wp_user_password:
    file: ../secrets/wp_user_password.txt
```

Paths are relative to `docker-compose.yml`, which lives in `srcs/` — hence `../`.

Inside a container each secret appears as a file under `/run/secrets/`, and the init
scripts read it into a shell variable:

```bash
MYSQL_PASSWORD=$(cat /run/secrets/db_password)
```

The difference from an environment variable is demonstrable:

```bash
docker exec -it mariadb cat /run/secrets/db_password   # prints the password
docker exec -it mariadb env | grep -i pass             # prints nothing
```

Secrets are never baked into an image layer and never appear in `docker inspect`.

### 3.4 `.gitignore`

Must exist before the first commit:

```
srcs/.env
secrets/
```

Verify with `git status` that neither appears. Committed credentials fail the project,
and because Git keeps history, removing the file in a later commit is not sufficient —
the history has to be rewritten or the repository recreated.

---

## 4. Building and running

```bash
make          # build + start mandatory services, detached
make bonus    # same, plus the static-site container
make down     # stop and remove containers, keep volumes
make re       # rebuild from scratch
make clean    # down + remove volumes (destroys data)
make fclean   # clean + prune all unused images and cache
```

The Makefile wraps Compose:

```makefile
COMPOSE = docker compose -f srcs/docker-compose.yml

all:
	$(COMPOSE) up -d --build

bonus:
	$(COMPOSE) --profile bonus up -d --build

down:
	$(COMPOSE) --profile bonus down

clean:
	$(COMPOSE) --profile bonus down -v

fclean: clean
	docker system prune -af

re: fclean bonus

.PHONY: all bonus down re clean fclean
```

> Recipe lines must be indented with real tabs. Spaces produce
> `missing separator. Stop.` Check with `cat -A Makefile`.

The `static-site` service is declared with `profiles: ["bonus"]`, so it is skipped
unless the profile is activated. This lets the mandatory stack be demonstrated on its
own. Because of that, `nginx` must not list `static-site` in `depends_on`, and the
proxy block resolves the hostname at request time instead of at startup:

```nginx
location /resume/ {
    resolver 127.0.0.11 valid=10s;
    set $static_upstream http://static-site:3000;
    proxy_pass $static_upstream/;
    proxy_set_header Host $host;
}
```

`127.0.0.11` is Docker's embedded DNS resolver. Putting the URL in a variable defers
the lookup, so NGINX starts cleanly when the bonus container is absent and returns 502
on that path only.

---

## 5. Managing containers and volumes

### Inspection

```bash
docker ps                     # running containers
docker ps -a                  # including stopped ones
docker images                 # no image may be tagged :latest
docker network inspect srcs_inception
docker volume ls
```

### Logs

```bash
docker logs mariadb
docker logs -f wordpress
docker compose -f srcs/docker-compose.yml logs -f
```

### Shell access

```bash
docker exec -it wordpress bash
docker exec -it mariadb mysql -u wpuser -p
```

### Inspecting an image without running it

Useful when a container exits immediately and you need to confirm what was actually
baked in, rather than what is on disk:

```bash
docker run --rm --entrypoint cat srcs-wordpress /usr/local/bin/init.sh
docker run --rm --entrypoint ls  srcs-mariadb  -A /var/lib/mysql
```

An image only reflects the files present at build time. After editing a Dockerfile,
config, or script, rebuild — and use `--no-cache` if a cached layer may be stale:

```bash
docker compose -f srcs/docker-compose.yml build --no-cache mariadb
```

### Resetting completely

```bash
make fclean
sudo rm -rf /home/gbazin/data/mariadb/* /home/gbazin/data/wordpress/*
make
```

The manual `rm` is required: Compose removes the volume definitions, but the underlying
files are bind-mounted host directories that Docker did not create and will not delete.

---

## 6. Where data lives and how it persists

Two named volumes are declared with a bind driver, so the data physically lives on the
host under `/home/gbazin/data`, as the subject requires:

```yaml
volumes:
  mariadb_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: /home/gbazin/data/mariadb

  wordpress_data:
    driver: local
    driver_opts:
      type: none
      o: bind
      device: /home/gbazin/data/wordpress
```

| Volume | Host path | Mounted in | Contents |
|---|---|---|---|
| `mariadb_data` | `/home/gbazin/data/mariadb` | `mariadb:/var/lib/mysql` | Database files |
| `wordpress_data` | `/home/gbazin/data/wordpress` | `wordpress:/var/www/html`, `nginx:/var/www/html` | WordPress core, themes, uploads |

`wordpress_data` is mounted in **both** WordPress and NGINX. PHP-FPM executes the PHP
files while NGINX serves static assets and resolves `SCRIPT_FILENAME` paths, so both
containers must see the same filesystem. Mounting it in only one produces a site with
broken assets or blanket 404s.

### How persistence actually works

Containers are disposable; the volumes are not. Both init scripts are written to be
idempotent, so a restart reuses existing data instead of overwriting it.

`mariadb/tools/init.sh` initialises only when the data directory is empty:

```bash
if [ ! -d /var/lib/mysql/mysql ]; then
    mysql_install_db --user=mysql --datadir=/var/lib/mysql
    # ... create database, user, grants via mysqld --bootstrap
fi
exec mysqld --user=mysql --console
```

`wordpress/tools/init.sh` checks three conditions independently — core files present,
core installed, second user present — so any mix of fresh files and an existing
database converges to the correct state.

The practical consequence: **once initialised, changing `.env` or a secret has no
effect on the existing data.** Credentials are fixed at first launch. Changing them
requires `make clean` plus deleting the host directories.

---

## 7. Design constraints

Each of these is a subject requirement, and each is the reason for a specific line in
the configuration.

**No process may daemonise.** Every container's main process runs in the foreground as
PID 1, started with `exec` so it replaces the shell rather than becoming its child:
`exec mysqld --user=mysql --console`, `exec php-fpm8.2 -F`, `nginx -g "daemon off;"`.
A container whose main process forks into the background exits immediately. Hacks such
as `tail -f /dev/null` or an infinite sleep loop are explicitly forbidden.

Verify with `docker exec -it <container> ps aux` — the service must be PID 1. In the
`wordpress` container the PHP-FPM *master* runs as root at PID 1 and the workers drop
to `www-data`; that is correct.

**No `latest` tag.** Base images are pinned (`FROM debian:bookworm`), and no service
declares an `image:` key — Compose derives names from the project and service, avoiding
an implicit `:latest`. Confirm with `docker images`.

**NGINX is the only entry point.** It is the only service publishing a host port, and
only 443, with `ssl_protocols TLSv1.2 TLSv1.3;`. There is no port 80. MariaDB and
PHP-FPM listen only on the internal `inception` network.

**PHP-FPM listens on TCP 9000, not a Unix socket.** Debian's default pool config uses
`/run/php/php8.2-fpm.sock`, which another container cannot reach. `conf/www.conf` sets
`listen = 9000` so `fastcgi_pass wordpress:9000` works across the network.

**`depends_on` is not a readiness check.** It orders container *startup*, not service
availability. MariaDB takes 30–60 seconds to initialise on first launch, so the
WordPress init script polls until the database actually answers:

```bash
until mariadb -h "${MYSQL_HOST}" -u "${MYSQL_USER}" -p"${MYSQL_PASSWORD}" -e "SELECT 1;" &>/dev/null; do
    echo "[wp] waiting for mariadb..."
    sleep 2
done
```

Without this loop the stack fails on the first `up` and appears to work on the second —
the classic symptom of a missing readiness wait.

**Anonymous MariaDB users are removed.** `mysql_install_db` creates `''@'localhost'`,
which matches any username and takes precedence over `'wpuser'@'%'` for local socket
connections, producing confusing access-denied errors. The init SQL deletes them:
`DELETE FROM mysql.user WHERE User='';`

---

## 8. Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Container exits immediately, no logs | The init script reached its end. Confirm the last line is the `exec ...` and that the *image* contains it: `docker run --rm --entrypoint cat <image> /usr/local/bin/init.sh \| tail -1`. |
| `value is NULL for a ZEND_INI_PARSER_ENTRY` at line 1 | The first line of `www.conf` is not `[www]`. Usually a stray fence marker from copy-paste. |
| `Found option without preceding group ... at line: 1` | Same problem in `50-server.cnf`; line 1 must be `[mysqld]`. |
| `host not found in upstream` | NGINX resolves upstream names at startup and the target container does not exist. Check `depends_on`, or use the `resolver` + variable form. |
| `Access denied` for a user that exists | Either a trailing newline in the secret file, or the database was initialised with older credentials. |
| Changes to a script have no effect | The image was not rebuilt. Rebuild, with `--no-cache` if needed. |
| `mapping values are not allowed in this context` | YAML indentation — tabs, or two lines joined during paste. Validate with `docker compose config`. |
| `missing separator` from make | Spaces instead of tabs in a recipe line. |
| `invalid reference format` | A line-continuation backslash pasted onto a single line. |

### Useful checks before a review

```bash
git status                                   # .env and secrets/ must not appear
docker images                                # no :latest
docker exec -it mariadb ps aux | head -3     # mysqld is PID 1
docker exec -it wordpress ps aux | head -3   # php-fpm master is PID 1
docker exec -it mariadb env | grep -i pass   # empty: secrets are not env vars
curl -kI https://gbazin.42.fr                # 200 OK
make down && make                            # data survives a restart
```
