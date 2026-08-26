COMPOSE = docker compose -f srcs/docker-compose.yml

all:
	@mkdir -p /home/gbazin/data/mariadb /home/gbazin/data/wordpress 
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