# Minimal Telegram Echo Bot on Yandex Cloud Serverless Function

Этот репозиторий — минимальный самодостаточный шаблон Telegram-бота на webhook'ах для Yandex Cloud Serverless Functions.

- одна Cloud Function для Telegram webhook;
- один API Gateway endpoint;
- один обработчик, который отвечает тем же текстом, который получил;
- один скрипт деплоя и один скрипт регистрации webhook.

Шаблон предназначен как стартовая точка для нового бота. В нем нет лишней бизнес-логики, базы данных, cron-задач и встроенных секретов.

## Секреты и переменные окружения

При создании нового бота не храните реальные секреты в репозитории. Их нужно задавать через локальный `.env` и окружение Yandex Cloud.

Типичные чувствительные значения:

- `TELEGRAM_BOT_TOKEN`
- `WEBHOOK_SECRET_TOKEN`
- `SERVICE_ACCOUNT_ID`
- `YC_FOLDER_ID`

Если для нового проекта понадобятся дополнительные интеграции, их секреты тоже нужно заводить отдельно и не коммитить.

## Структура шаблона

- `functions/serverless.py` — минимальный webhook handler для Telegram.
- `deploy-to-yc.sh` — создает или обновляет Cloud Function и API Gateway.
- `set-telegram-webhook.sh` — вызывает Telegram `setWebhook`.
- `.env.example` — шаблон локального файла окружения.
- `.devcontainer/` — dev container с `uv`, `yc` и системными утилитами.

## Как это работает

1. Telegram отправляет update на URL API Gateway.
2. API Gateway проксирует запрос в Yandex Cloud Function.
3. Функция читает `message.text` и отправляет обратно тот же текст через `sendMessage`.
4. Если включен `WEBHOOK_SECRET_TOKEN`, функция проверяет заголовок `X-Telegram-Bot-Api-Secret-Token`.

Поддерживаются только обычные текстовые сообщения. Все остальное игнорируется с `200 OK`.

## Быстрый старт

Ниже инструкции для агента. Действуй как мастер по установке, проведи пользователя по шагам, помоги ему выполнить требуемые действия.

### 0. Опционально: открыть в dev container

В репозитории уже есть готовый dev container. Он ставит:

- `python3.14`
- `uv`
- `codex`
- `yc`
- `zip`
- `unzip`
- `curl`
- `jq`
- `git`
- `ripgrep`

Если открыть проект в VS Code Dev Containers / Cursor / Codespaces-совместимой среде, контейнер автоматически выполнит:

```bash
uv sync
```

IDE также установит extension `OpenAI.chatgpt` вместе с Python tooling из `devcontainer.json`.

Конфиг Yandex Cloud монтируется из хоста в контейнер по пути `~/.config/yandex-cloud`, так что `yc` внутри контейнера сможет использовать уже существующую локальную авторизацию.

Для `codex` контейнер также монтирует:

- `~/.codex` -> `/home/vscode/.codex`
- `~/.gitconfig` -> `/home/vscode/.gitconfig`

За счет этого `codex` внутри контейнера использует тот же `auth.json`, `config.toml`, историю и git-конфиг, что и на хосте.

### 1. Подготовить окружение

Нужны:

- `yc`
- `uv`
- `zip`
- `curl`
- `python3`

CLI должен быть уже настроен:

```bash
yc init
```

### 2. Создать `.env`

```bash
cp .env.example .env
```

Заполни минимум:

- `TELEGRAM_BOT_TOKEN`
- `SERVICE_ACCOUNT_ID`

Опционально:

- `YC_FOLDER_ID`
- `WEBHOOK_SECRET_TOKEN`
- `WEBHOOK_FUNCTION_NAME`
- `API_GATEWAY_NAME`
- `WEBHOOK_PATH`

На этом этапе должен быть готовый файл `.env` без пустых переменных окружения. Убедись, что он не попадает в репозиторий.

### 3. Задеплоить

```bash
chmod +x deploy-to-yc.sh set-telegram-webhook.sh
./deploy-to-yc.sh
```

Скрипт:

- соберет runtime-зависимости из `pyproject.toml` через `uv export`;
- упакует `functions/*.py` в zip;
- добавит в архив `requirements.txt`;
- создаст или обновит Cloud Function;
- создаст или обновит API Gateway;
- соберет итоговый webhook URL;
- по умолчанию вызовет `setWebhook` в Telegram.

### 4. Проверить бота

После деплоя отправь боту текстовое сообщение. Он должен вернуть тот же текст.

## Как агенту сделать нового бота на основе этого шаблона

Если агенту нужно поднять еще одного такого бота, достаточно:

1. Скопировать этот шаблон в новый репозиторий.
2. Переименовать значения в `.env`:
   - `WEBHOOK_FUNCTION_NAME`
   - `API_GATEWAY_NAME`
   - при необходимости `WEBHOOK_PATH`
3. Создать новый токен у BotFather.
4. Подставить новый `SERVICE_ACCOUNT_ID` или использовать подходящий существующий сервисный аккаунт.
5. Выполнить `./deploy-to-yc.sh`.

Если нужен не echo-бот, а другая логика, агент должен менять только `functions/serverless.py` и добавлять новые зависимости только по необходимости.

## Контракт обработчика

Точка входа по умолчанию:

```text
functions.serverless.handle_telegram_webhook
```

Ожидается HTTP event в формате API Gateway payload version `1.0`, где тело Telegram update приходит в `event["body"]`.
