FROM debian:bookworm

RUN apt-get update && apt-get install -y python3 \
    && rm -rf /var/lib/apt/lists/*

COPY site/ /var/www/static/

WORKDIR /var/www/static
EXPOSE 3000
CMD ["python3", "-m", "http.server", "3000"]