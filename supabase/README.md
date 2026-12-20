# Сервер «Моя семья» (Supabase)

1. Supabase -> ваш проект -> Authentication -> Sign In / Providers -> включить **Allow anonymous sign-ins** -> Save.
2. Supabase -> SQL Editor -> New query -> вставить весь файл `schema.sql` -> Run. Должно быть «Success. No rows returned». Повторный запуск безопасен.
3. Проверка с компьютера: `bash supabase/test_api.sh` (curl). Локальная проверка логики и RLS на эмуляции Postgres: `cd supabase/test && npm i && node test.mjs`.

Приложение опрашивает сервер каждые 4 секунды (realtime не нужен). Ключ в приложении publishable (публичный по замыслу), service_role не используется.
