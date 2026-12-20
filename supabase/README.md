# Сервер «Моя семья» (Supabase)

1. Supabase -> ваш проект -> Authentication -> Sign In / Providers -> включить **Allow anonymous sign-ins** -> Save.
2. Supabase -> SQL Editor -> New query -> вставить весь файл `schema.sql` -> Run. Должно быть «Success. No rows returned». Повторный запуск безопасен.
3. Проверка с компьютера: `bash supabase/test_api.sh` (curl). Локальная проверка логики и RLS на эмуляции Postgres: `cd supabase/test && npm i && node test.mjs`.

Приложение опрашивает сервер каждые 4 секунды (realtime не нужен). Ключ в приложении publishable (публичный по замыслу), service_role не используется.

## v0.3.0: звонки и голосовые сообщения
4. Supabase -> SQL Editor -> New query -> вставить весь файл `schema_calls.sql` -> Run. Файл добавочный, повторный запуск безопасен. Без него звонки и голосовые сообщения не работают (приложение покажет понятную ошибку).
5. Проверка логики и RLS на эмуляции Postgres: `cd supabase/test && node test_calls.mjs`. Проверка боевого сервера: `bash supabase/test_api.sh`.

Звонки: WebRTC, только голос, сигналы через таблицу `call_signals` (опрос раз в секунду во время звонка, раз в 3 секунды в ожидании). Серверы STUN публичные (Google, Cloudflare), TURN нет, поэтому за строгим NAT или у некоторых мобильных операторов звонок может не соединиться. Входящий звонок виден только при открытом приложении (push-уведомлений нет).
Голосовые сообщения: запись AAC хранится в таблице `voice_clips` (base64, до 90 секунд), доступна только членам семьи.
