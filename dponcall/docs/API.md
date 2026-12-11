# API «Диспансер на связи»

Все примеры сняты curl-ом с живых серверов проекта:

- **http://localhost:8123** — демо-сервер с базой `server/data/dponcall.sqlite`
  (только GET-запросы, ничего не меняющие);
- **http://localhost:8199** — временный сервер с базой в памяти (`--db :memory:`),
  тот же сид `20261210`; на нём сняты POST/PUT-примеры, чтобы не менять демо-данные.
  Сервер уже остановлен, ответы приведены как запись формата.

Базовые вещи, общие для всех запросов:

- **авторизация** — заголовок `Authorization: Bearer <token>`. Токен выдаёт
  `POST /api/auth/login` и живёт, пока его не удалит `logout` или очистка
  localStorage;
- **токен в query** — `?access_token=<token>` работает там, где заголовок послать
  нельзя: `GET /api/events` (EventSource) и ссылки на PDF. Реально сервер
  принимает query-токен на любом методе (в коде ограничение «только GET»
  закомментировано, но не реализовано);
- **ошибки** — всегда JSON `{"error": "<текст>", "status": <код>}`;
- **CORS** — `access-control-allow-origin: *`, `OPTIONS` отдаёт `204`;
- **время** — ISO-8601 в UTC (`2026-12-10T14:10:06.400610Z`), на экране и в PDF
  приводится к местной зоне;
- **роли** — `patient`, `curator`, `doctor`. Куратор видит только закреплённых за
  ним пациентов: чужой `patient_id` → `403`.

Получение токена (эталон для всех примеров ниже):

```bash
curl -s -X POST http://localhost:8123/api/auth/login \
  -H 'content-type: application/json' \
  -d '{"login":"curator1","password":"demo"}'
```

---

## Служебные

### GET /api/health

Без авторизации.

```bash
curl -s http://localhost:8123/api/health
```

```json
{"ok":true,"time":"2026-12-10T14:24:16.260675Z"}
```

### GET /api/meta

Без авторизации. Экран входа читает её первой: название учреждения, SLA обзвона,
кнопки демо-доступов, дисклеймер.

```bash
curl -s http://localhost:8123/api/meta
```

```json
{
  "org": "Кардиологический диспансер",
  "sla_minutes": 60,
  "demo_accounts": [
    {"role": "curator", "login": "curator1", "name": "Ирина Соколова"},
    {"role": "curator", "login": "curator2", "name": "Павел Громов"},
    {"role": "doctor", "login": "doctor2", "name": "Андрей Логинов"},
    {"role": "doctor", "login": "doctor1", "name": "Ольга Ветрова"},
    {"role": "patient", "login": "alekseeva.a", "name": "Алексеева Анна Анатольевна"},
    {"role": "patient", "login": "vinogradov.e", "name": "Виноградов Эдуард Владимирович"}
  ],
  "disclaimer": "Приложение фиксирует значения и сравнивает их с порогами врача. Не является диагностикой."
}
```

Пациентских аккаунтов здесь только двое — `repository.usersByRole(Role.patient).take(2)`.
Полный список (26) сервер печатает в stdout при сидировании; логин = транслит
фамилии + `.` + первая буква имени (`golubeva.l`, `ivanova.n`, `kozlov.v`, …).

---

## Аутентификация

### POST /api/auth/login

Роли: без авторизации. Тело: `login` (приводится к нижнему регистру), `password`.

```bash
curl -s -X POST http://localhost:8123/api/auth/login \
  -H 'content-type: application/json' \
  -d '{"login":"curator1","password":"demo"}'
```

```json
{
  "token": "e4193a99da73c8419dd6dd689b273fde6b25d3519bfeae13",
  "user": {
    "id": "u_cur_1",
    "login": "curator1",
    "role": "curator",
    "name": "Ирина Соколова",
    "phone": "+79270000001",
    "district": "1"
  },
  "server_time": "2026-12-10T14:27:51.607051Z"
}
```

Пациентский токен дополнительно содержит `patient_id` — по нему сервер определяет,
чей дневник отдавать:

```json
{
  "token": "57c757acb0be92cc488a78a02e2dda57aadf8cbfaf92e3cc",
  "user": {
    "id": "u_pt_22", "login": "alekseeva.a", "role": "patient",
    "name": "Алексеева Анна Анатольевна", "phone": "+79271065877",
    "patient_id": "p_22", "district": "6"
  },
  "server_time": "2026-12-10T14:30:09.861572Z"
}
```

Ошибки:

```text
{"error":"Укажите логин и пароль","status":400}   # пустой login или password
{"error":"Логин не найден","status":401}
{"error":"Неверный пароль","status":401}
```

### POST /api/auth/logout

Роли: все. Токен берётся из заголовка или из `access_token`.

```bash
curl -s -X POST "http://localhost:8123/api/auth/logout" -H "authorization: Bearer $TOK"
```

```json
{"ok":true}
```

После этого тот же токен больше не принимается (`401`).

### GET /api/auth/me

Роли: все. Проверка сессии при старте приложения.

```bash
curl -s http://localhost:8123/api/auth/me -H "authorization: Bearer $TOK"
```

```json
{
  "user": {"id": "u_cur_1", "login": "curator1", "role": "curator",
           "name": "Ирина Соколова", "phone": "+79270000001", "district": "1"},
  "server_time": "2026-12-10T14:27:51.679368Z"
}
```

Для роли `patient` добавляется блок `patient` — полная карточка учёта.

Без токена / с протухшим:

```text
{"error":"Нужна авторизация","status":401}
```

---

## Пациент

Все три эндпоинта — только для роли `patient`; пациент работает со своими данными,
`patient_id` сервер берёт из токена.

### GET /api/patient/bootstrap

Один запрос на вход: карточка, план врача, дневник за 60 дней (до 200 записей),
последние 20 сигналов. Клиент кладёт ответ в localStorage как офлайн-кэш.

```bash
curl -s http://localhost:8123/api/patient/bootstrap -H "authorization: Bearer $TOK_PATIENT"
```

```json
{
  "patient": {"id": "p_22", "fio": "Алексеева Анна Анатольевна", "birth_date": "1957-11-04T00:00:00.000Z",
              "sex": "F", "card_no": "402877", "icd10": "E11",
              "diagnosis": "Сахарный диабет 2 типа", "risk_group": 1, "district": "6",
              "phone": "+79271065877", "curator_id": "u_cur_2", "doctor_id": "u_doc_2",
              "curator_name": "Павел Громов", "doctor_name": "Андрей Логинов",
              "next_visit_at": "2026-12-16T14:18:06.400610Z", "on_account_since": "2026-02-14T14:18:06.400610Z",
              "preset": "diabetes", "smp_calls_30d": 0, "smp_calls_prev_30d": 2},
  "plan": {
    "preset": "diabetes",
    "settings": [
      {"metric": "glucose",
       "rule": {"warn_low": 3.9, "crit_low": 3.3, "crit_high": 11.1, "warn_high": 7.8},
       "target_low": 4.5, "target_high": 7.8, "enabled": true}
    ],
    "updated_by_name": "Андрей Логинов"
  },
  "measurements": [
    {"id": "m_hoya3xyuhjmy582w", "patient_id": "p_22", "client_id": "c_hoya3xyuhkto7hw0",
     "type": "bp", "systolic": 130.0, "diastolic": 79.0, "pulse": 70.0,
     "taken_at": "2026-12-10T15:12:00.000Z", "created_at": "2026-12-10T15:12:00.000Z",
     "zone": "green", "exceedances": [], "synced": true, "source": "manual"}
    /* … ещё 38 … */
  ],
  "alerts": [ /* … 3 сигнала, те же поля, что в GET /api/alerts … */ ],
  "server_time": "2026-12-10T14:30:09.881999Z"
}
```

### POST /api/patient/measurements

Приём записи дневника. Тело:

| Поле | Обязательно | Примечание |
| --- | --- | --- |
| `client_id` | **да** | генерируется на устройстве (`c_…`). Идемпотентность: повтор не создаёт дубль |
| `type` | да | `bp` \| `glucose` (неизвестное значение → `bp`) |
| `systolic`, `diastolic`, `pulse` | для `bp` | `systolic` + `diastolic` обязательны, иначе «Запись пустая» |
| `glucose` | для `glucose` | |
| `context_id` | нет | `headache`, `chest`, `dyspnea`, `dizzy`, `meds_skipped`, `morning` / `fasting`, `after_meal`, `sweets`, `insulin`, `shaky` |
| `note` | нет | текст пациента |
| `taken_at` | нет | ISO-8601 UTC; по умолчанию «сейчас». Не может быть в будущем (+5 мин допуск) |
| `source` | нет | `manual` (по умолчанию) \| `widget` |

Значения зажимаются в пределы ввода (`MetricType.inputRange`: САД 60–260, ДАД
35–160, ЧСС 30–200, глюкоза 1.0–35.0) — это защита от опечатки, а не медицинская
оценка. Пример: `999` пришло → в БД легло `260`.

Успех — `201`, сервер вернул запись с посчитанной зоной, объект `evaluation` и
(если сигнал создан) `alert`:

```bash
curl -s -X POST http://localhost:8199/api/patient/measurements \
  -H "authorization: Bearer $TOK_PATIENT" -H 'content-type: application/json' \
  -d '{"client_id":"c_docs_demo_1796913048","type":"bp","systolic":205,"diastolic":120,
       "pulse":88,"context_id":"headache","taken_at":"2026-12-10T14:30:48.000Z"}'
```

```json
{
  "measurement": {
    "id": "m_hoyagif1otr2sd50", "patient_id": "p_05", "client_id": "c_docs_demo_1796913048",
    "type": "bp", "systolic": 205.0, "diastolic": 120.0, "pulse": 88.0, "context_id": "headache",
    "taken_at": "2026-12-10T14:30:48.000Z", "created_at": "2026-12-10T14:30:48.938571Z",
    "zone": "red",
    "exceedances": [
      {"metric": "bpSystolic", "zone": "red", "value": 205.0, "bound": "≥ 170"},
      {"metric": "bpDiastolic", "zone": "red", "value": 120.0, "bound": "≥ 110"}
    ],
    "synced": true, "source": "manual"
  },
  "evaluation": { "zone": "red", "exceedances": [ /* те же два отклонения */ ] },
  "alert": {
    "id": "al_hoyagif246y0yzx3", "patient_id": "p_05",
    "patient_fio": "Голубева Людмила Александровна", "patient_phone": "+79271012548",
    "measurement_id": "m_hoyagif1otr2sd50", "zone": "red", "headline": "АД 205/120",
    "reading_type": "bp", "created_at": "2026-12-10T14:30:48.938571Z",
    "exceedances": [ /* … */ ], "status": "new_alert",
    "last_event_at": "2026-12-10T14:30:48.938571Z", "context": "головная боль",
    "patient_district": "5", "risk_group": 3, "was_offline": false,
    "events": [
      {"id": "ev_hoyagif28ddu7sxv", "alert_id": "al_hoyagif246y0yzx3", "kind": "created",
       "created_at": "2026-12-10T14:30:48.938571Z", "actor_name": "Автоматически",
       "note": "САД 205 вне границы ≥ 170 мм рт. ст. — порог установил врач; ДАД 120 вне границы ≥ 110 мм рт. ст. — порог установил врач"}
    ]
  },
  "server_time": "2026-12-10T14:30:48.938571Z"
}
```

**Повтор из офлайн-очереди** — тот же `client_id`. Ответ `200`, поле `duplicated`,
никакого второго сигнала:

```bash
curl -s -X POST http://localhost:8199/api/patient/measurements \
  -H "authorization: Bearer $TOK_PATIENT" -H 'content-type: application/json' \
  -d '{"client_id":"c_docs_demo_1796913048","type":"bp","systolic":205,"diastolic":120,"pulse":88}'
```

```json
{
  "measurement": { "id": "m_hoyagif1otr2sd50", "client_id": "c_docs_demo_1796913048",
                   "zone": "red", "synced": true, "source": "manual", "…": "…" },
  "duplicated": true,
  "server_time": "2026-12-10T14:31:15.860373Z"
}
```

**Жёлтая зона: сигнал не чаще одного в сутки.** Первый жёлтый — `alert` есть;
второй в течение суток — зона та же, `alert: null`:

```bash
# 148/94 → {"zone":"yellow","alert id":"al_hoyarztlfucu8l9q"}
# 150/95 через минуту → {"zone":"yellow","alert id":null}
# 182/100 сразу после → {"zone":"red","alert id":"al_hoyarzuhln9ztby4"}
```

**Поздняя запись из офлайна.** Если `taken_at` старше момента сервера больше чем
на 20 минут, сервер помечает `source: "offline"` (в сигнале будет
`was_offline: true`):

```bash
curl -s -X POST http://localhost:8199/api/patient/measurements \
  -H "authorization: Bearer $TOK_PATIENT" -H 'content-type: application/json' \
  -d "{\"client_id\":\"c_offl_$RANDOM\",\"type\":\"bp\",\"systolic\":128,\"diastolic\":80,
       \"taken_at\":\"$(date -u -d '3 hours ago' +%Y-%m-%dT%H:%M:%S.000Z)\"}"
# → {"zone":"green","source":"offline"}
```

Ошибки:

```text
{"error":"Нет client_id","status":400}
{"error":"Запись пустая","status":400}          # для bp нет systolic или diastolic
{"error":"Время записи в будущем","status":400}
{"error":"Роль «Куратор» не имеет доступа","status":403}
```

### GET /api/patient/measurements

Параметры: `from`, `to` (ISO-8601), `type` (`bp`|`glucose`), `limit` (по умолчанию
300). Сортировка — `taken_at DESC`.

```bash
curl -s "http://localhost:8123/api/patient/measurements?type=glucose&limit=2" \
  -H "authorization: Bearer $TOK_PATIENT"
```

```json
{
  "measurements": [
    {"id": "m_hoya3xyrc259583q", "patient_id": "p_22", "client_id": "c_hoya3xyrc4t1j2rp",
     "type": "glucose", "glucose": 6.1, "context_id": "fasting",
     "taken_at": "2026-12-03T02:35:00.000Z", "created_at": "2026-12-03T02:35:00.000Z",
     "zone": "green", "exceedances": [], "synced": true, "source": "manual"},
    {"id": "m_hoya3xyqvoria6b9", "patient_id": "p_22", "client_id": "c_hoya3xyqvp3lzkn7",
     "type": "glucose", "glucose": 6.1, "context_id": "fasting",
     "taken_at": "2026-11-30T02:26:00.000Z", "created_at": "2026-11-30T02:26:00.000Z",
     "zone": "green", "exceedances": [], "synced": true, "source": "manual"}
  ],
  "server_time": "2026-12-10T14:30:09.910883Z"
}
```

---

## Куратор: сигналы

### GET /api/alerts

Роли: `curator` (только свои пациенты), `doctor` (все).

| Параметр | Значение |
| --- | --- |
| `open` | `1`/`true` — только `new_alert` и `in_call` |
| `zone` | `red` \| `yellow` \| `green`; `all` или пустое — все. Нераспознанное значение трактуется как `red` |
| `district` | фильтр по участку |
| `q` | подстрока по ФИО или номеру карты |
| `limit` | по умолчанию 100 |

Сортировка — `created_at DESC`.

```bash
curl -s "http://localhost:8123/api/alerts?open=1&limit=100" -H "authorization: Bearer $TOK"
```

```json
{
  "alerts": [
    {
      "id": "al_hoya3x6fapox7zgn",
      "patient_id": "p_05",
      "patient_fio": "Голубева Людмила Александровна",
      "patient_phone": "+79271012548",
      "measurement_id": "m_hoya3x6eqvpj0xi8",
      "zone": "red",
      "headline": "АД 174/105",
      "reading_type": "bp",
      "created_at": "2026-12-10T14:10:06.400610Z",
      "exceedances": [
        {"metric": "bpSystolic", "zone": "red", "value": 174.0, "bound": "≥ 170"},
        {"metric": "bpDiastolic", "zone": "yellow", "value": 105.0, "bound": "≥ 90"}
      ],
      "status": "new_alert",
      "assigned_name": "Ирина Соколова",
      "last_event_at": "2026-12-10T14:10:06.400610Z",
      "context": "утро",
      "patient_district": "5",
      "risk_group": 3,
      "was_offline": false,
      "events": []
    }
    /* … всего 3 открытых у curator1: ещё yellow «АД 142/89» и red «Глюкоза 14,4» … */
  ],
  "now": "2026-12-10T14:28:26.311186Z",
  "sla_minutes": 60
}
```

Обратите внимание: в списке `events` пустой — таймлайн отдаёт только
`GET /api/alerts/<id>`. `now` нужен клиенту, чтобы считать просрочку SLA по
серверному времени, а не по часам браузера.

### GET /api/alerts/&lt;id&gt;

Роли: `curator` (свой), `doctor`. Возвращает сигнал с полным таймлайном плюс
измерение, карточку пациента и план врача — всё, что нужно для карточки обзвона.

```bash
curl -s http://localhost:8123/api/alerts/al_hoya3x6fapox7zgn -H "authorization: Bearer $TOK"
```

```json
{
  "alert": {
    "id": "al_hoya3x6fapox7zgn", "patient_id": "p_05",
    "patient_fio": "Голубева Людмила Александровна", "patient_phone": "+79271012548",
    "measurement_id": "m_hoya3x6eqvpj0xi8", "zone": "red", "headline": "АД 174/105",
    "reading_type": "bp", "created_at": "2026-12-10T14:10:06.400610Z",
    "exceedances": [ /* САД red ≥170, ДАД yellow ≥90 */ ],
    "status": "new_alert", "assigned_name": "Ирина Соколова",
    "last_event_at": "2026-12-10T14:10:06.400610Z", "context": "утро",
    "patient_district": "5", "risk_group": 3, "was_offline": false,
    "events": [
      {"id": "ev_hoya3x6g4rxcgg4q", "alert_id": "al_hoya3x6fapox7zgn", "kind": "call_attempt",
       "created_at": "2026-12-10T05:54:00.000Z", "actor_name": "Ирина Соколова"},
      {"id": "ev_hoya3x6gizb3f7k7", "alert_id": "al_hoya3x6fapox7zgn", "kind": "reached",
       "created_at": "2026-12-10T05:56:00.000Z", "actor_name": "Ирина Соколова"},
      {"id": "ev_hoya3x6gwwl47z6x", "alert_id": "al_hoya3x6fapox7zgn", "kind": "advice",
       "created_at": "2026-12-10T05:59:00.000Z", "actor_name": "Ирина Соколова",
       "note": "Напомнили принять препарат и измерить через час"},
      {"id": "ev_hoya3x6fq3xgqfhm", "alert_id": "al_hoya3x6fapox7zgn", "kind": "created",
       "created_at": "2026-12-10T14:10:06.400610Z", "actor_name": "Автоматически",
       "note": "САД 174 вне границы ≥ 170 мм рт. ст. — порог установил врач; ДАД 105 выше/ниже границы ≥ 90 мм рт. ст. — порог установил врач"}
    ]
  },
  "measurement": {
    "id": "m_hoya3x6eqvpj0xi8", "patient_id": "p_05", "client_id": "c_hoya3x6eqxtlbjsa",
    "type": "bp", "systolic": 174.0, "diastolic": 105.0, "pulse": 78.0, "context_id": "morning",
    "taken_at": "2026-12-10T14:10:06.400610Z", "created_at": "2026-12-10T14:10:06.400610Z",
    "zone": "red", "exceedances": [ /* … */ ], "synced": true, "source": "manual"
  },
  "patient": {
    "id": "p_05", "fio": "Голубева Людмила Александровна", "birth_date": "1970-12-02T00:00:00.000Z",
    "sex": "F", "card_no": "400548", "icd10": "I10", "diagnosis": "Гипертоническая болезнь",
    "risk_group": 3, "district": "5", "phone": "+79271012548",
    "curator_id": "u_cur_1", "doctor_id": "u_doc_1",
    "curator_name": "Ирина Соколова", "doctor_name": "Ольга Ветрова",
    "next_visit_at": "2027-01-19T14:18:06.400610Z", "on_account_since": "2026-02-15T14:18:06.400610Z",
    "preset": "hypertension", "smp_calls_30d": 2, "smp_calls_prev_30d": 4
  },
  "plan": {
    "preset": "hypertension",
    "settings": [
      {"metric": "bpSystolic", "rule": {"warn_low": 105.0, "crit_low": 95.0, "crit_high": 170.0, "warn_high": 135.0},
       "target_low": 110.0, "target_high": 134.0, "enabled": true},
      {"metric": "bpDiastolic", "rule": {"warn_low": 60.0, "crit_low": 50.0, "crit_high": 110.0, "warn_high": 90.0},
       "target_low": 70.0, "target_high": 89.0, "enabled": true},
      {"metric": "pulse", "rule": {"warn_low": 50.0, "crit_low": 45.0, "crit_high": 130.0, "warn_high": 100.0},
       "target_low": 55.0, "target_high": 90.0, "enabled": true}
    ],
    "updated_at": "2026-09-04T14:18:06.400610Z", "updated_by_name": "Ольга Ветрова",
    "comment": "Ужесточены цели после перенесённого криза."
  }
}
```

Ошибки:

```text
{"error":"Сигнал не найден","status":404}
{"error":"Пациент закреплён за другим куратором","status":403}
```

> В демо-таймлайне выше действия куратора (05:54–05:59) идут раньше события
> `created` (14:10). Это артефакт сида: `_stageLiveAlerts` подтягивает время
> сигнала и события `created`, а ранее сгенерированные «исторические» действия не
> сдвигает. На живых данных (сигнал создан приложением, действия добавлены
> куратором) порядок корректный.

### POST /api/alerts/&lt;id&gt;/events

Роли: `curator` (свой), `doctor`. Тело: `kind` (обязательно) и `note` (не
обязательно). Пишет событие в `alert_events` и переводит сигнал в новый статус по
правилу `_statusForKind`.

| `kind` | Что фиксирует | Статус после |
| --- | --- | --- |
| `call_attempt` | набор номера | `in_call` |
| `no_answer` | не дозвонились | `in_call` |
| `reached` | пациент на связи | `in_call` |
| `advice` | дана памятка | `in_call` |
| `comment` | комментарий | `in_call` |
| `routed_doctor` | передан врачу | `routed` |
| `extra_visit` | внеочередной приём | `routed` |
| `routed_smp` | передан в СМП | `routed` |
| `ambulance` | вызвана скорая | `routed` |
| `resolved` | сигнал закрыт | `resolved` (пишется `resolved_at`) |
| `false_alarm` | ложное срабатывание | `false_alarm` (пишется `resolved_at`) |

Первое же действие назначает куратора (`assigned_to`, `assigned_name`), `note`
становится `outcome`, если передан.

```bash
curl -s -X POST http://localhost:8199/api/alerts/al_hoyaot42vzalm496/events \
  -H "authorization: Bearer $TOK" -H 'content-type: application/json' \
  -d '{"kind":"reached","note":"Пациент на связи, АД 190/110"}'
```

Ответ — обновлённый сигнал целиком (здесь показаны меняющиеся поля и таймлайн):

```json
{
  "alert": {
    "id": "al_hoyaot42vzalm496", "headline": "АД 198/116", "zone": "red",
    "status": "in_call", "assigned_name": "Ирина Соколова",
    "last_event_at": "2026-12-10T14:41:48.631843Z",
    "outcome": "Пациент на связи, АД 190/110",
    "events": [
      {"kind": "created",       "actor_name": "Автоматически"},
      {"kind": "call_attempt",  "actor_name": "Ирина Соколова"},
      {"kind": "reached",       "actor_name": "Ирина Соколова"}
    ]
  }
}
```

Дальше по сценарию:

```bash
-d '{"kind":"routed_doctor","note":"Сообщено кардиологу Ветровой"}'
# → {"status":"routed","resolved_at":"2026-12-10T14:41:48.653234Z","outcome":"Сообщено кардиологу Ветровой"}

-d '{"kind":"resolved","note":"Внеочередной приём на завтра"}'
# → {"status":"resolved","resolved_at":"2026-12-10T14:41:48.673564Z","outcome":"Внеочередной приём на завтра"}
```

Ошибки: `404` (нет сигнала), `403` (чужой пациент; пациенту роль не разрешена —
`{"error":"Роль «Пациент» не имеет доступа","status":403}`).

---

## Когорта и карточка пациента

### GET /api/patients

Роли: `curator` (свои), `doctor` (свои — фильтр по `doctor_id`).
Параметры: `district`, `q` (ФИО / номер карты / телефон), `limit` (200).
Сортировка: сначала красные открытые сигналы, затем группа риска, затем ФИО.

```bash
curl -s "http://localhost:8123/api/patients?limit=200" -H "authorization: Bearer $TOK"
```

```json
{
  "patients": [
    {
      "id": "p_05", "fio": "Голубева Людмила Александровна",
      "birth_date": "1970-12-02T00:00:00.000Z", "sex": "F", "card_no": "400548",
      "icd10": "I10", "diagnosis": "Гипертоническая болезнь", "risk_group": 3,
      "district": "5", "phone": "+79271012548",
      "curator_id": "u_cur_1", "doctor_id": "u_doc_1",
      "curator_name": "Ирина Соколова", "doctor_name": "Ольга Ветрова",
      "next_visit_at": "2027-01-19T14:18:06.400610Z", "on_account_since": "2026-02-15T14:18:06.400610Z",
      "preset": "hypertension", "smp_calls_30d": 2, "smp_calls_prev_30d": 4,
      "entries_7d": 9, "days_with_entry_7d": 6, "adherence": 0.8571428571428571,
      "last_taken_at": "2026-12-10T14:10:06.400610Z",
      "open_alerts": 1, "red_alerts": 1,
      "avg_systolic_14d": 167.8, "avg_glucose_14d": null,
      "entered_today": true, "dropped_out": false
    }
    /* … у curator1 13 пациентов, у doctor1 — 11 … */
  ],
  "server_time": "2026-12-10T14:29:10.112056Z"
}
```

Поля строки: `entries_7d` / `days_with_entry_7d` / `adherence` — за последние 7
суток; `open_alerts` — `new_alert` + `in_call`; `red_alerts` — из них красные;
`avg_*_14d` — средние за 14 суток; `dropped_out` — нет записей 3 и более дней.

### GET /api/patients/&lt;id&gt;

Роли: `curator` (свой), `doctor`. Параметр `days` (по умолчанию 30).

```bash
curl -s "http://localhost:8123/api/patients/p_05?days=30" -H "authorization: Bearer $TOK"
```

Ответ — шесть блоков:

```json
{
  "patient": { "…": "та же карточка, что выше" },
  "plan": { "preset": "hypertension", "settings": ["…"], "updated_by_name": "Ольга Ветрова" },
  "measurements": [ /* до 1000 записей за период, те же поля, что в дневнике */ ],
  "alerts": [ /* до 100 сигналов за период */ ],
  "kpi": {
    "entries": 28, "days_with_entry": 19, "period_days": 31,
    "adherence": 0.6129032258064516, "green_share": 0.0, "red_events": 11,
    "avg_systolic": 167.71428571428572, "avg_diastolic": 100.75, "avg_glucose": null,
    "at_target": false, "morning_avg_systolic": 172.0
  },
  "week": { "…": "строка когорты (как в GET /api/patients) для этого пациента" }
}
```

### PUT /api/patients/&lt;id&gt;/plan

Только `doctor`. Тело — объект `ThresholdPlan` целиком (замена, не PATCH-подобное
дообновление):

```bash
curl -s -X PUT http://localhost:8199/api/patients/p_05/plan \
  -H "authorization: Bearer $TOK_DOCTOR" -H 'content-type: application/json' \
  -d '{
    "preset": "hypertension",
    "comment": "Цель ужесточена после криза",
    "settings": [
      {"metric": "bpSystolic",
       "rule": {"warn_low": 105, "crit_low": 95, "crit_high": 165, "warn_high": 135},
       "target_low": 110, "target_high": 130, "enabled": true},
      {"metric": "bpDiastolic",
       "rule": {"warn_low": 60, "crit_low": 50, "crit_high": 105, "warn_high": 90},
       "target_low": 70, "target_high": 85, "enabled": true}
    ]
  }'
```

```json
{
  "plan": {
    "preset": "hypertension",
    "settings": [
      {"metric": "bpSystolic",
       "rule": {"warn_low": 105.0, "crit_low": 95.0, "crit_high": 165.0, "warn_high": 135.0},
       "target_low": 110.0, "target_high": 130.0, "enabled": true},
      {"metric": "bpDiastolic",
       "rule": {"warn_low": 60.0, "crit_low": 50.0, "crit_high": 105.0, "warn_high": 90.0},
       "target_low": 70.0, "target_high": 85.0, "enabled": true}
    ],
    "updated_at": "2026-12-10T14:41:48.722351Z",
    "updated_by_name": "Ольга Ветрова",
    "comment": "Цель ужесточена после криза"
  },
  "patient": { "id": "p_05", "fio": "Голубева Людмила Александровна", "…": "…" }
}
```

`updated_at` и `updated_by_name` сервер проставляет сам из сессии, их не надо
присылать. Пороги применяются к следующим записям; уже созданные сигналы не
пересчитываются.

Валидация (`400`):

```text
{"error":"САД: красная граница не может быть ниже жёлтой","status":400}
{"error":"САД: нижняя жёлтая граница не может быть ниже красной","status":400}
{"error":"САД: целевой коридор перевёрнут","status":400}
{"error":"Роль «Куратор» не имеет доступа","status":403}
{"error":"Пациент не найден","status":404}
```

---

## KPI и отчёты

### GET /api/kpi

Роли: `curator` (своя когорта), `doctor`. Параметр `days` — по умолчанию 30,
зажимается в 7…180.

```bash
curl -s "http://localhost:8123/api/kpi?days=30" -H "authorization: Bearer $TOK"
```

```json
{
  "period_days": 30,
  "patients_total": 13,
  "adherence_avg": 0.8021978021978021,
  "regular_record_keepers": 0.9230769230769231,
  "at_target_share": 0.16666666666666666,
  "at_target_count": 2,
  "red_alerts": 18,
  "yellow_alerts": 131,
  "open_red_alerts": 2,
  "overdue_alerts": 1,
  "red_per_100_patient_days": 4.615384615384616,
  "median_call_minutes": 59.0,
  "call_within_sla_share": 0.5,
  "smp_calls_30d": 5,
  "smp_calls_prev_30d": 8,
  "smp_delta": -0.375,
  "offline_share": 0.0023584905660377358,
  "alerts_by_day": [ {"day": "2026-12-10T00:00:00.000Z", "value": 2.0} /* 30 точек */ ],
  "adherence_by_day": [ {"day": "2026-12-10T00:00:00.000Z", "value": 0.7692307692307693} /* 30 */ ],
  "avg_systolic_by_day": [ {"day": "2026-12-10T00:00:00.000Z", "value": 153.45454545454547} /* 30 */ ]
}
```

Формулы — [KPI.md](KPI.md). Для `doctor1` те же поля, но `patients_total: 26` —
KPI считается по всей когорте (фильтр по врачу в расчёт не передаётся).

### GET /api/patients/&lt;id&gt;/report.pdf

Роли: `curator` (свой), `doctor`. Параметр `days` (30, 7…180). Токен — в query.

```bash
curl -s -D - -o report.pdf \
  "http://localhost:8123/api/patients/p_05/report.pdf?days=30&access_token=$TOK"
```

```text
HTTP/1.1 200 OK
content-type: application/pdf; charset=utf-8
content-disposition: inline; filename="report_400548_30d.pdf"
content-length: 36184
```

(3 страницы A4; `content-length` меняется от запуска к запуску, потому что в шапке
печатаются дата формирования и текущие границы порогов.)

Содержание отчёта описано в
[ARCHITECTURE.md](ARCHITECTURE.md#pdf). Имя файла — `report_<номер_карты>_<days>d.pdf`
(не-latin-символы из номера вырезаются).

### GET /api/kpi/report.pdf

Роли: `curator`, `doctor`. Сводка когорты: таблица KPI + список пациентов с
открытыми сигналами.

```bash
curl -s -D - -o cohort.pdf "http://localhost:8123/api/kpi/report.pdf?days=30&access_token=$TOK"
```

```text
HTTP/1.1 200 OK
content-type: application/pdf; charset=utf-8
content-disposition: inline; filename="cohort_30d.pdf"
content-length: 20099
```

---

## GET /api/events — SSE

Роли: все (нужна авторизация, роль в фильтре). Токен — только в query,
EventSource заголовок послать не может.

```bash
TOK=$(curl -s -X POST http://localhost:8123/api/auth/login \
        -H 'content-type: application/json' \
        -d '{"login":"curator1","password":"demo"}' | python3 -c 'import sys,json;print(json.load(sys.stdin)["token"])')
curl -N "http://localhost:8123/api/events?access_token=$TOK"
```

Формат ответа:

```text
HTTP/1.1 200 OK
content-type: text/event-stream; charset=utf-8
cache-control: no-cache, no-transform
connection: keep-alive
x-accel-buffering: no
transfer-encoding: chunked
```

Кадры, которые публикует сервер:

```text
: connected

event: measurement.created
data: {"patient_id":"p_05","measurement":{ …Measurement целиком… }}

event: alert.created
data: {"id":"al_…","patient_id":"p_05","headline":"АД 205/120","zone":"red",
       "status":"new_alert","exceedances":[ … ],"events":[ … ]}

event: alert.updated
data: { …Alert целиком, со свежим статусом… }

event: plan.updated
data: {"patient_id":"p_05","plan":{ …ThresholdPlan… }}

: ping
```

`: ping` — каждые 25 с, чтобы промежуточные прокси не закрыли соединение.

Фильтрация: куратору уходят только события по его пациентам (сверка
`patient.curatorId`), врачу — все. Без токена: `{"error":"Нужна авторизация","status":401}`.

**Важно про доставку.** dart:io буферизует вывод, и для SSE это отключено явно —
в `_events` стоит `shelf.io.buffer_output: false` (плюс `x-accel-buffering: no` для
прокси). Кадры доходят потоком: `: connected` сразу после подключения, событие — в
пределах секунды после действия. Почему это вообще нужно упоминать: без ключа сервер
выглядит живым (заголовки приходят), а тело не приходит никогда. Механизм и команда
проверки — [ARCHITECTURE.md](ARCHITECTURE.md#доставка-кадров-sse-починено).

---

## Статика клиента

`GET /<путь>` — собранный Flutter-клиент из `--static`, `index.html` по умолчанию.
Неизвестный API-пути путь отдаёт `index.html` (SPA-fallback), поэтому прямой вход
на `/curator`, `/patient`, `/doctor` работает:

```text
GET /            → 200 text/html
GET /curator     → 200 text/html      (index.html, клиент сам рулит маршрутом)
GET /api/unknown → 404
```

Клиент использует `PathUrlStrategy` (`app/lib/main.dart`), поэтому адрес —
обычный путь (`http://localhost:8123/curator/queue`,
`/doctor/patient/p_05`), а не `#/curator/queue`. F5 на глубокой ссылке — это
запрос статки, который и закрывает SPA-fallback.

### `Cache-Control`

Политика задаёт `staticCacheControl()` (`server/lib/src/api.dart`), значение
для пути считается чистой функцией `Api.cachePolicyFor(path)` и покрыта
тестами (`server/test/api_auth_test.dart`).

| Путь | `cache-control` | зачем |
| --- | --- | --- |
| `/api/**` (кроме SSE, у которого свой заголовок) | `no-store` | данные под авторизацией; URL списка неизменен (`?limit=200`), и закешированный 401 повторялся бы в консоли даже после починки токена |
| ошибки API (401/403/404/500), preflight `OPTIONS` | `no-store` | «призрак» ошибки вместо живого ответа |
| `/`, `/index.html`, `/main.dart.js`, `/flutter_bootstrap.js`, `/manifest.json`, SPA-fallback | `no-cache` | обязательная ревалидация: без этого вкладка исполняет старый бандл (см. ниже) |
| `/canvaskit/**`, шрифты (`.woff`, `.woff2`, `.ttf`, `.otf`), `.wasm` | `public, max-age=31536000, immutable` | меняются только вместе со сборкой |
| `/assets/**`, `/icons/**` | `public, max-age=86400` | долго, но манифесты ассетов не «на век» |

Без `Cache-Control` браузер сам выбирает «эвристическую» свежесть
([RFC 9111 §4.2.2](https://httpwg.org/specs/rfc9111.html#heuristic.freshness)) —
примерно десятую часть возраста файла по `Last-Modified` — и вообще не
обращается на сервер. Именно так выглядит «исправленный, но не приехавший» фикс:
вкладка крутит старый `main.dart.js`. `no-cache` — не «не кэшировать», а
«спросить сервер»: `shelf_static` отвечает `304` по ETag/Last-Modified, поэтому
повторная загрузка стоит не 3 МБ, а один пустой ответ.

### Как сервер достаёт токен

`Api._tokenOf`: сначала заголовок `Authorization: Bearer …`, и только если его
нет — `?access_token=` (для `EventSource` и ссылок на PDF, где заголовок
поставить нельзя). Пустая строка в `access_token` токеном **не** считается и не
перекрывает заголовок: браузер куратора шлёт `/api/patients?limit=200&access_token=`,
и это должен быть `200`, а не `401`.

Разделение кодов принципиальное: нет сессии → `401`, сессия есть, но роль не та
→ `403`. Если бы «нет прав» отдавалось 401, клиент считал бы, что вход слетел,
и выбрасывал бы на экран входа из собственного кабинета.

---

## Сводная таблица прав

| Эндпоинт | patient | curator | doctor |
| --- | --- | --- | --- |
| `GET /api/health`, `/api/meta` | ✔ | ✔ | ✔ (без токена) |
| `POST /api/auth/login`, `logout`, `GET /api/auth/me` | ✔ | ✔ | ✔ |
| `GET /api/patient/bootstrap`, `GET/POST /api/patient/measurements` | ✔ | 403 | 403 |
| `GET /api/alerts`, `/api/alerts/<id>`, `POST /api/alerts/<id>/events` | 403 | ✔ только свои | ✔ |
| `GET /api/patients`, `/api/patients/<id>` | 403 | ✔ только свои | ✔ свои |
| `PUT /api/patients/<id>/plan` | 403 | 403 | ✔ |
| `GET /api/kpi` | 403 | ✔ своя когорта | ✔ вся когорта |
| `GET /api/patients/<id>/report.pdf` | 403 | ✔ только свои | ✔ |
| `GET /api/kpi/report.pdf` | 403 | ✔ | ✔ |
| `GET /api/events` | ✔ | ✔ свои события | ✔ все события |
