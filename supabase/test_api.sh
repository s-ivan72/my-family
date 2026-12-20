#!/usr/bin/env bash
# Проверка сервера через curl. Запускать ПОСЛЕ применения schema.sql и включения анонимного входа.
# Создаёт двух анонимных пользователей, семью, вход по коду, обмен сообщениями и координатами.
set -u
U="https://fpscwdqevfeqpctzzlfb.supabase.co"
K="sb_publishable_hlAQoxDFcDBVB2QFaGrUAg_LOPc_OWr"
J='Content-Type: application/json'
signup(){ curl -s -X POST "$U/auth/v1/signup" -H "apikey: $K" -H "$J" -d '{}'; }
A=$(signup); B=$(signup); C=$(signup)
tok(){ echo "$1" | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])'; }
uid(){ echo "$1" | python3 -c 'import sys,json;print(json.load(sys.stdin)["user"]["id"])'; }
TA=$(tok "$A") || { echo "Анонимный вход не работает: $A"; exit 1; }; TB=$(tok "$B"); TC=$(tok "$C"); UB=$(uid "$B")
rpc(){ curl -s -X POST "$U/rest/v1/rpc/$2" -H "apikey: $K" -H "Authorization: Bearer $1" -H "$J" -d "$3"; }
rest(){ curl -s -X "$2" "$U/rest/v1/$3" -H "apikey: $K" -H "Authorization: Bearer $1" -H "$J" -H "Prefer: ${5:-return=representation}" ${4:+-d "$4"}; }
echo "1) A создаёт семью:"; F=$(rpc "$TA" create_family '{"p_family_name":"Тест","p_user_name":"Иван"}'); echo "$F"
FID=$(echo "$F" | python3 -c 'import sys,json;print(json.load(sys.stdin)["family_id"])'); CODE=$(echo "$F" | python3 -c 'import sys,json;print(json.load(sys.stdin)["invite_code"])')
echo "2) B входит по коду:"; rpc "$TB" join_family "{\"p_code\":\"$CODE\",\"p_user_name\":\"Елена\"}"; echo
echo "3) C с неверным кодом (ожидается family_not_found):"; rpc "$TC" join_family '{"p_code":"ZZZZZZ","p_user_name":"Чужой"}'; echo
echo "4) A пишет сообщение:"; rest "$TA" POST messages "{\"family_id\":\"$FID\",\"sender_name\":\"Иван\",\"body\":\"привет\"}"; echo
echo "5) B читает чат (ожидается 1 сообщение):"; rest "$TB" GET "messages?family_id=eq.$FID&select=sender_name,body"; echo
echo "6) C читает чат (ожидается []):"; rest "$TC" GET "messages?family_id=eq.$FID&select=body"; echo
echo "7) C пишет в чужую семью (ожидается ошибка RLS):"; rest "$TC" POST messages "{\"family_id\":\"$FID\",\"sender_name\":\"X\",\"body\":\"хак\"}"; echo
echo "8) B отправляет координаты:"; rest "$TB" POST "locations?on_conflict=family_id,user_id" "{\"family_id\":\"$FID\",\"user_id\":\"$UB\",\"lat\":56.01,\"lng\":92.89,\"battery\":80}" 'resolution=merge-duplicates,return=representation'; echo
echo "9) A читает участников и координаты:"; rest "$TA" GET "family_members?family_id=eq.$FID&select=display_name"; echo; rest "$TA" GET "locations?family_id=eq.$FID&select=lat,lng,battery"; echo
# ---- Звонки и голосовые сообщения (нужен schema_calls.sql) ----
echo "10) B -> A: сигнал звонка (offer):"; CALL=$(python3 -c 'import uuid;print(uuid.uuid4())'); UA=$(uid "$A")
rest "$TB" POST call_signals "{\"family_id\":\"$FID\",\"call_id\":\"$CALL\",\"to_user\":\"$UA\",\"type\":\"offer\",\"payload\":\"{}\"}" return=minimal; echo "(пусто = успех)"
echo "11) A видит входящий offer (ожидается 1 запись):"; rest "$TA" GET "call_signals?to_user=eq.$UA&select=type,from_user"; echo
echo "12) C читает сигналы (ожидается []):"; rest "$TC" GET "call_signals?select=type"; echo
echo "13) C шлёт сигнал в чужую семью (ожидается ошибка RLS):"; rest "$TC" POST call_signals "{\"family_id\":\"$FID\",\"call_id\":\"$CALL\",\"to_user\":\"$UA\",\"type\":\"offer\"}"; echo
echo "14) B подделывает отправителя (ожидается ошибка RLS):"; rest "$TB" POST call_signals "{\"family_id\":\"$FID\",\"call_id\":\"$CALL\",\"from_user\":\"$UA\",\"to_user\":\"$UB\",\"type\":\"offer\"}"; echo
echo "15) server_time:"; rpc "$TA" server_time '{}'; echo
echo "16) A отправляет голосовое (clip + сообщение kind=voice):"; VID=$(python3 -c 'import uuid;print(uuid.uuid4())')
rest "$TA" POST voice_clips "{\"id\":\"$VID\",\"family_id\":\"$FID\",\"duration_ms\":1000,\"data\":\"AAAA\"}" return=minimal
rest "$TA" POST messages "{\"id\":\"$VID\",\"family_id\":\"$FID\",\"sender_name\":\"Иван\",\"body\":\"1000\",\"kind\":\"voice\"}" return=minimal; echo "(пусто = успех)"
echo "17) B читает голосовое (ожидается 1 запись):"; rest "$TB" GET "voice_clips?id=eq.$VID&select=duration_ms"; echo
echo "18) C читает голосовое (ожидается []):"; rest "$TC" GET "voice_clips?id=eq.$VID&select=duration_ms"; echo
echo "Готово. Тестовые анонимные пользователи и семья остались в базе (можно удалить в Table Editor)."
