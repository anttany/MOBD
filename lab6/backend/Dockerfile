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
