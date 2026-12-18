# Лабораторная работа 6

Работа с Docker и Docker Compose

Выполнил: Самир Альхну

Проект состоит из трёх частей: `backend` — REST API на FastAPI с PostgreSQL, `java` — приложение на Spring Boot, `nginx` — nginx, собираемый из исходников, вместе с билдом фронта. В работе я запустил готовый контейнер nginx, посмотрел его логи и параметры, написал три Dockerfile, сравнил два способа сборки и поднял всё одним стеком через Docker Compose.

Окружение: Windows 11 и Docker Desktop, движок работает в WSL2. Команды запускал из PowerShell в папке проекта. Docker 29.9.3, Compose v5.7.0. Отдельного дистрибутива Linux и `jq` на хосте нет, поэтому `jq` работает в контейнере `ghcr.io/jqlang/jq`, а вывод `docker inspect` приходит ему по пайпу.

Что сделано по пунктам задания:

| № | Пункт задания | Команды | Скриншот |
|---|---|---|---|
| 1 | Окружение | `docker version`, `docker compose version` | `docker-version.png` |
| 2 | Контейнер nginx `alpine3.20`, порт 8000, фоновый режим | `docker run -d --name alhnu-my-nginx -p 8000:80 nginx:alpine3.20` | `nginx-run.png` |
| 3 | Приветственная страница | `curl.exe http://localhost:8000` | `nginx-page.png` |
| 4 | Логи приложения | `docker logs alhnu-my-nginx` | `nginx-logs.png` |
| 5 | Инспектирование контейнера через `jq` | `docker inspect ... \| docker run --rm -i ghcr.io/jqlang/jq` | `inspect-jq.png` |
| 6 | Dockerfile для Python | `docker build -t user-backend backend` | `backend-build.png` |
| 7 | Dockerfile для Java, обычная сборка | `docker build -t javaapp:huge -f plain.Dockerfile .` | `java-plain-build.png` |
| 8 | Dockerfile для Java, multi-stage | `docker build -t javaapp:slim -f multi-stage.Dockerfile .` | `java-multistage-build.png` |
| 9 | Сравнение образов | `docker images javaapp`, `curl` к обоим контейнерам | `java-images.png` |
| 10 | Compose: сервисы `api`, `db`, `nginx` | `docker compose up -d --build` | `compose-up.png` |
| 11 | Проверка стека | `docker compose ps`, `curl http://localhost` | `compose-check.png`, `compose-stable.png` |

## Окружение

![docker version и docker compose version](img/docker-version.png)

Версии клиента и сервера совпадают, 29.9.3. Сервер работает на `linux/amd64`, ядро `6.18.58.1-microsoft-standard-WSL2`: контейнеры выполняются в виртуальной машине WSL2, Windows только передаёт команды демону.

## Контейнер nginx

```
docker run -d --name alhnu-my-nginx -p 8000:80 nginx:alpine3.20
```

`-d` запускает контейнер в фоновом режиме, `--name` задаёт имя, `-p 8000:80` пробрасывает порт 8000 хоста на 80 порт контейнера. Образа локально не было, Docker скачал `nginx:alpine3.20` с Docker Hub и напечатал ID созданного контейнера.

![docker run и docker ps](img/nginx-run.png)

`docker ps` показывает `alhnu-my-nginx` со статусом `Up` и портом `0.0.0.0:8000->80/tcp`.

![curl http://localhost:8000](img/nginx-page.png)

По адресу `http://localhost:8000` отдаётся приветственная страница nginx. Я запросил её через `curl.exe`, чтобы ответ был виден в терминале.

## Логи

![docker logs до и после обновления страницы](img/nginx-logs.png)

В официальном образе nginx access log и error log ведутся в `/dev/stdout` и `/dev/stderr`, поэтому их читает `docker logs`. Сначала я вывел последнюю строку: один `GET /` с кодом 200 от предыдущего запроса. Затем снова запросил страницу и повторил вывод с двумя строками: появился второй `GET /` с новым временем. Каждое обновление страницы добавляет в лог одну строку.

## Инспектирование контейнера

`docker inspect` возвращает массив с одним объектом: всё, что Docker знает о контейнере. Нужные поля я нашёл по полному выводу, дальше выбирал их через jq:

- `.[0].Created` — время создания контейнера;
- `.[0].Config.Env[]` с `select(startswith("NGINX_VERSION"))` — версия nginx из переменной окружения образа;
- `.[0].NetworkSettings.Networks.bridge.IPAddress` — адрес в сети `bridge`.

![docker inspect и jq](img/inspect-jq.png)

Контейнер создан `2026-12-18T00:45:19Z`, nginx версии `1.27.3`, IP-адрес `172.17.0.3`. Флаг `-r` убирает кавычки из строк вывода jq. Слово `NGINX_VERSION` я передал в jq через `--arg k`: кавычки внутри аргумента внешней программы из PowerShell теряются, а так фильтр остаётся без кавычек.

## Dockerfile для Python

```dockerfile
FROM python:3.12

WORKDIR /app

# Файлы pdm: описание проекта и лок-файл с зафиксированными версиями
COPY pyproject.toml pdm.lock ./

# Исходный код приложения
COPY src ./src
COPY README.md ./

# Зависимости и само приложение
RUN pip install --no-cache-dir pdm \
    && pdm install --prod

# pdm ставит пакеты в .venv внутри проекта
ENV PATH="/app/.venv/bin:$PATH"

ENTRYPOINT ["python", "-m", "user_backend"]
```

Инструкции идут в порядке из задания. Базовый образ `python:3.12`. Первыми копируются файлы pdm, за ними исходники. `pdm install --prod` ставит зависимости с версиями из `pdm.lock` и само приложение, dev-зависимости не трогает. pdm создаёт для проекта виртуальное окружение `.venv`, поэтому я добавил его `bin` в `PATH`: иначе `python` из образа не видит fastapi и sqlalchemy. `ENTRYPOINT` записан в exec-форме: `python` становится процессом с PID 1 и получает сигналы напрямую.

Одна правка вне Dockerfile. `README.md` шаблона был в кодировке Windows-1251, а pdm при установке читает readme как UTF-8, и сборка падала с `UnicodeDecodeError`. Пересохранил файл в UTF-8, содержимое то же.

![docker build и размер образа user-backend](img/backend-build.png)

Образ `user-backend` весит 1.78 ГБ. Основную часть занимает базовый `python:3.12` на Debian, слой с зависимостями и приложением — 115 МБ.

## Dockerfile для Java

Приложение собирается Maven'ом в jar. Первый Dockerfile обычный: сборка и запуск в одном образе (`java/plain.Dockerfile`).

```dockerfile
FROM maven:3.8.5-openjdk-17-slim

WORKDIR /app

COPY pom.xml ./
COPY src ./src

RUN mvn clean package -DskipTests

RUN cp /app/target/*.jar app.jar

ENTRYPOINT ["java", "-jar", "app.jar"]
```

Второй — multi-stage (`java/multi-stage.Dockerfile`).

```dockerfile
FROM maven:3.8.5-openjdk-17-slim AS build

WORKDIR /app

COPY pom.xml ./
COPY src ./src

RUN mvn clean package -DskipTests

FROM eclipse-temurin:17.0.14_7-jre-jammy

WORKDIR /app

COPY --from=build /app/target/*.jar app.jar

ENTRYPOINT ["java", "-jar", "app.jar"]
```

Каждая инструкция `FROM` начинает новую стадию. Стадия `build` повторяет обычную сборку до `RUN mvn clean package`. Дальше начинается второй образ `eclipse-temurin:17.0.14_7-jre-jammy`, в нём только JRE. `COPY --from=build` переносит из первой стадии один jar. Maven, JDK, исходники и `.m2` со скачанными зависимостями во второй образ не попадают. Финальным получается образ последней стадии.

Теги поставил `javaapp:huge` и `javaapp:slim`: имя репозитория в Docker должно быть в нижнем регистре, вариант `javaApp` из README команда `docker build` отвергает.

![сборка javaapp:huge из plain.Dockerfile](img/java-plain-build.png)

![сборка javaapp:slim из multi-stage.Dockerfile](img/java-multistage-build.png)

Оба образа я запускал и сравнивал:

| Параметр | `javaapp:huge` | `javaapp:slim` |
|---|---|---|
| Dockerfile | `plain.Dockerfile` | `multi-stage.Dockerfile` |
| Базовый образ | `maven:3.8.5-openjdk-17-slim` | `eclipse-temurin:17.0.14_7-jre-jammy` |
| Число стадий | 1 | 2 |
| Что внутри | Maven, JDK 17, `.m2` (72 МБ), `target` (22 МБ), `app.jar` | JRE 17 и `app.jar` (22 МБ) |
| Размер | 892 МБ | 415 МБ |
| Ответ на `GET /api/v1/system` | JSON с данными системы | тот же JSON |

Разница 477 МБ, `slim` меньше в 2.15 раза. Приложение в образах одно и то же: оба контейнера на запрос `GET /api/v1/system` вернули одинаковый JSON.

![docker images javaapp, запросы к обоим контейнерам, docker ps](img/java-images.png)

## Docker Compose

```yaml
services:
  api:
    build: ./backend
    networks:
      - frontend
      - backend
    ports:
      - "8080:8080"
    env_file:
      - backend/.env
    depends_on:
      db:
        condition: service_healthy

  db:
    image: postgres:17
    networks:
      - backend
    volumes:
      - postgres_data:/var/lib/postgresql/data
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: devopsLabs
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres -d devopsLabs"]
      interval: 5s
      timeout: 3s
      retries: 10

  nginx:
    build: ./nginx
    networks:
      - frontend
    ports:
      - "80:80"
    volumes:
      - ./nginx/dist:/public
    depends_on:
      - api

networks:
  frontend:
  backend:

volumes:
  postgres_data:
```

| Сервис | Образ или сборка | Сети | Порт хоста | Тома и монтирования | Переменные окружения |
|---|---|---|---|---|---|
| `api` | `build: ./backend` | `frontend`, `backend` | 8080 → 8080 | нет | из файла `backend/.env` |
| `db` | `postgres:17` | `backend` | нет | том `postgres_data` → `/var/lib/postgresql/data` | `POSTGRES_USER`, `POSTGRES_PASSWORD`, `POSTGRES_DB` |
| `nginx` | `build: ./nginx` | `frontend` | 80 → 80 | bind mount `./nginx/dist` → `/public` | нет |

Сервисы описаны так:

- `api` собирается из `backend/Dockerfile`, состоит в обеих сетях и публикует порт 8080. Переменные окружения берёт из `backend/.env` (копия `.env.example`): адрес базы `db`, пользователь, пароль и имя базы.
- `db` — образ `postgres:17`, только в сети `backend`. Данные лежат в томе `postgres_data`, который подключён к `/var/lib/postgresql/data`.
- `nginx` собирается из `nginx/Dockerfile`, сидит в сети `frontend` и публикует порт 80. Билд фронта приходит через bind mount: каталог `./nginx/dist` с хоста внутри контейнера становится `/public`.

Сети разделены по смыслу. `frontend` — то, что видно прокси: `api` и `nginx`. `nginx.conf` проксирует `/api/v1` на `api:8080`, имя сервиса Compose превращает в DNS-имя внутри сети. `backend` — `api` и `db`. База не видна ни фронту, ни хосту: у `db` нет `ports`. `api` единственный состоит в обеих сетях.

Три места вышли за рамки задания, без них стек не работал.

1. Healthcheck у `db` и `depends_on` с условием `service_healthy` у `api`. Без условия `api` стартовал раньше PostgreSQL и падал: `__main__.py` при запуске создаёт таблицы и не может подключиться. С условием Compose ждёт ответа `pg_isready` и только потом запускает `api`.

2. Версия образа базы. У `postgres` без тега сейчас версия 19, там данные лежат в `/var/lib/postgresql/<версия>/docker`, и образ отказывается стартовать с томом на `/var/lib/postgresql/data`. Задание требует именно этот путь, поэтому взял `postgres:17`.

3. Правка кода шаблона в `backend/src/user_backend/db/session.py`. `api` падал на старте с `ModuleNotFoundError: No module named 'psycopg'`. Адрес базы был записан как `postgresql://...`, а SQLAlchemy 2.1, зафиксированная в `pdm.lock`, по такой схеме ждёт драйвер `psycopg` третьей версии. В зависимостях проекта стоит `psycopg2-binary`. Заменил схему на `postgresql+psycopg2://`.

![docker compose up -d --build](img/compose-up.png)

Стек поднялся одной командой: Compose собрал образы, создал сети `lab6_frontend` и `lab6_backend`, том `lab6_postgres_data` и три контейнера. `db` сначала прошёл healthcheck, за ним запустились `api` и `nginx`.

![docker compose ps и запросы к стеку](img/compose-check.png)

Все три сервиса в статусе `Up`, у базы `(healthy)`. `curl http://localhost/api/v1/users/` вернул `[]`: пустой список пользователей из базы. Запрос прошёл цепочкой: nginx в сети `frontend`, дальше `api`, дальше PostgreSQL в сети `backend`. POST-запрос создал пользователя и вернул его номер `1`, значит запись легла в том `lab6_postgres_data`. Главная страница отдаётся с кодом 200 и типом `text/html`.

![docker compose ps через три минуты после запуска](img/compose-stable.png)

Через три минуты контейнеры те же, в `STATUS` у всех `Up 2–3 minutes`. Перезапусков нет: у сервисов нет `restart`, а упавший контейнер был бы виден как `Exited`.

![docker network ls и docker volume ls](img/compose-networks.png)

`docker network ls` показывает обе сети проекта с драйвером `bridge`, `docker volume ls` — том `lab6_postgres_data`. Останавливается стек командой `docker compose down`: она удаляет контейнеры и сети, том остаётся, пока не добавить флаг `-v`.
