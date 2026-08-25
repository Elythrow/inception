#!/bin/bash
set -e

WP_PATH=/var/www/html

MYSQL_PASSWORD=$(cat /run/secrets/db_password)
WP_ADMIN_PASSWORD=$(cat /run/secrets/wp_admin_password)
WP_USER_PASSWORD=$(cat /run/secrets/wp_user_password)

until mariadb -h "${MYSQL_HOST}" -u "${MYSQL_USER}" -p"${MYSQL_PASSWORD}" -e "SELECT 1;" &>/dev/null; do
    echo "[wp] waiting for mariadb..."
    sleep 2
done
echo "[wp] mariadb is up"

if [ ! -f ${WP_PATH}/wp-config.php ]; then
    echo "[wp] downloading core"
    wp core download --allow-root --path=${WP_PATH}
    wp config create --allow-root --path=${WP_PATH} \
        --dbname="${MYSQL_DATABASE}" \
        --dbuser="${MYSQL_USER}" \
        --dbpass="${MYSQL_PASSWORD}" \
        --dbhost="${MYSQL_HOST}"
fi

if ! wp core is-installed --allow-root --path=${WP_PATH}; then
    echo "[wp] installing core"
    wp core install --allow-root --path=${WP_PATH} \
        --url="https://${DOMAIN_NAME}" \
        --title="${WP_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="${WP_ADMIN_EMAIL}" \
        --skip-email
fi

if ! wp user get "${WP_USER}" --allow-root --path=${WP_PATH} &>/dev/null; then
    echo "[wp] creating user"
    wp user create --allow-root --path=${WP_PATH} \
        "${WP_USER}" "${WP_USER_EMAIL}" \
        --role=author --user_pass="${WP_USER_PASSWORD}"
fi

chown -R www-data:www-data ${WP_PATH}
echo "[wp] ready"

exec php-fpm8.2 -F