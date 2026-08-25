#!/bin/bash
set -e

until mariadb -h "${MYSQL_HOST}" -u "${MYSQL_USER}" -p"${MYSQL_PASSWORD}" -e "SELECT 1;" &>/dev/null; do
    echo "[wp] waiting for mariadb..."
    sleep 2
done
echo "[wp] mariadb is up"

if [ ! -f /var/www/html/wp-config.php ]; then
    echo "[wp] installing wordpress"
    wp core download --allow-root --path=/var/www/html

    wp config create --allow-root --path=/var/www/html \
        --dbname="${MYSQL_DATABASE}" \
        --dbuser="${MYSQL_USER}" \
        --dbpass="${MYSQL_PASSWORD}" \
        --dbhost="${MYSQL_HOST}"

    wp core install --allow-root --path=/var/www/html \
        --url="https://${DOMAIN_NAME}" \
        --title="${WP_TITLE}" \
        --admin_user="${WP_ADMIN_USER}" \
        --admin_password="${WP_ADMIN_PASSWORD}" \
        --admin_email="${WP_ADMIN_EMAIL}" \
        --skip-email

    wp user create --allow-root --path=/var/www/html \
        "${WP_USER}" "${WP_USER_EMAIL}" \
        --role=author --user_pass="${WP_USER_PASSWORD}"

    chown -R www-data:www-data /var/www/html
    echo "[wp] install complete"
else
    echo "[wp] already installed, skipping"
fi

exec php-fpm8.2 -F