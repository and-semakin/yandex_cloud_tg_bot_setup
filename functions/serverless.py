import base64, json, os
from typing import Any
from telegram import Bot, Update


def handle_telegram_webhook(event: dict[str, Any], context: Any) -> dict[str, Any]:
    del context
    if os.getenv("WEBHOOK_SECRET_TOKEN") and (event.get("headers") or {}).get("X-Telegram-Bot-Api-Secret-Token") != os.getenv("WEBHOOK_SECRET_TOKEN"):
        return {"statusCode": 401, "body": '{"ok":false,"error":"Unauthorized"}'}
    body = event["body"]
    if event.get("isBase64Encoded"):
        body = base64.b64decode(body).decode()
    bot = Bot(os.environ["TELEGRAM_BOT_TOKEN"])
    update = Update.de_json(body if isinstance(body, dict) else json.loads(body), bot)
    if update and update.effective_chat and update.effective_message and update.effective_message.text:
        bot.send_message(chat_id=update.effective_chat.id, text=update.effective_message.text)
    return {"statusCode": 200, "body": '{"ok":true}'}
