# ДЗ 1. ETL: World Bank API → PostgreSQL

Ноутбук получает экономические данные из REST API Всемирного банка,
обрабатывает их и загружает в PostgreSQL, запущенный через Docker Compose.

## Источник данных

World Bank Indicators API, набор World Development Indicators.
API публичный, ключ доступа не требуется. [Документация](https://datahelpdesk.worldbank.org/knowledgebase/articles/889392).

Источник выбран, поскольку содержит реальные экономические временные ряды и позволяет показать получение JSON, обработку пропусков и преобразование типов.

Загружаются показатели 10 стран за 2000–2024 годы:
Россия (`RUS`), США (`USA`), Китай (`CHN`), Индия (`IND`), Германия (`DEU`), Франция (`FRA`), Великобритания (`GBR`), Япония (`JPN`), Бразилия (`BRA`) и ЮАР (`ZAF`).

| Показатель | Код | Единица |
| --- | --- | --- |
| ВВП на душу населения | `NY.GDP.PCAP.CD` | Текущие доллары США |
| Рост реального ВВП | `NY.GDP.MKTP.KD.ZG` | % за год |
| Инфляция потребительских цен | `FP.CPI.TOTL.ZG` | % за год |

Объём итоговой выборки — 750 строк: 10 стран × 25 лет × 3 показателя.
Extract получает полную историю показателей, Transform отбирает страны и годы.
При выполнении получено 52 668 исходных наблюдений, из них отобрано 750.

### Endpoint и схема источника

Пример запроса одного показателя:

```text
https://api.worldbank.org/v2/country/all/indicator/NY.GDP.PCAP.CD?format=json&per_page=20000
```

Ответ состоит из объекта метаданных (`page`, `pages`, `per_page`, `total`, `sourceid`) и массива наблюдений. Первая страница используется по умолчанию, последующие запрашиваются через `page=2..pages`. Количество полученных строк сверяется с `total`, источник — с `sourceid=2`.

Используемые поля наблюдения:

| Поле JSON | Тип | Значение |
| --- | --- | --- |
| `countryiso3code` | string | Код страны |
| `country.value` | string | Название страны |
| `indicator.id` | string | Код показателя |
| `indicator.value` | string | Название показателя |
| `date` | string | Год |
| `value` | number или null | Значение показателя |

Пример наблюдения из ответа API:

```json
{
  "indicator": {"id": "NY.GDP.PCAP.CD", "value": "GDP per capita (current US$)"},
  "country": {"id": "RU", "value": "Russian Federation"},
  "countryiso3code": "RUS",
  "date": "2024",
  "value": 14961.8974609375,
  "unit": "",
  "obs_status": "",
  "decimal": 1
}
```

## Целевая таблица

PostgreSQL, таблица `economics.indicators`.

| Поле | Тип PostgreSQL |
| --- | --- |
| `country_code` | `VARCHAR(3) NOT NULL` |
| `country_name` | `TEXT NOT NULL` |
| `indicator_code` | `TEXT NOT NULL` |
| `indicator_name` | `TEXT NOT NULL` |
| `year` | `SMALLINT NOT NULL` |
| `value` | `DOUBLE PRECISION`, допускает `NULL` |

Первичный ключ: `(country_code, indicator_code, year)`.
Схема и таблица создаются автоматически через `init/init.sql` при первом запуске БД.

## Архитектура

```mermaid
flowchart LR
    API[World Bank REST API] --> E[Extract: JSON и пагинация]
    E --> T[Transform: страны, годы, типы]
    T --> L[Load: UPSERT]
    L --> DB[(PostgreSQL)]
```

Transform раскрывает вложенные поля, отбирает страны и период, преобразует год в целое число, значения в числа с поддержкой пропусков. Пропуски записываются как SQL `NULL`. Отрицательная инфляция и отрицательный рост ВВП допустимы.

Load выполняет пакетный `INSERT ... ON CONFLICT DO UPDATE` в одной транзакции. Повторный запуск обновляет записи без создания дублей. Есть обработка ошибок API и БД, таймауты запросов и логирование этапов. Пароли читаются из `.env`.

## Структура проекта

```text
DE-HW1/
├── README.md
├── etl-result-screenshot.png
├── .gitignore
├── .env.example
├── docker-compose.yml
├── init/
│   └── init.sql
├── notebooks/
│   └── etl.ipynb
└── requirements.txt
```

## Как запустить

Потребуются Docker с Compose и Python 3.12 или новее.
Команды рассчитаны на macOS/Linux. На Linux при необходимости используйте `sudo` перед командами `docker compose`.

1. Клонируйте репозиторий:

   ```bash
   git clone https://github.com/lyricsred/DE-HW1.git
   cd DE-HW1
   ```

2. Создайте конфигурацию:

   ```bash
   cp .env.example .env
   ```

   Задайте свой `POSTGRES_PASSWORD`. При занятом порте измените `POSTGRES_PORT`.
   `.env`, `.venv/`, `.secrets/`, `__pycache__/` и `data/` исключены из репозитория.

3. Запустите БД:

   ```bash
   docker compose up -d --wait --wait-timeout 120
   docker compose ps
   ```

   Ожидается статус `healthy`. Данные сохраняются в именованном volume.
   До первой загрузки целевая таблица пуста.

4. Подготовьте Python-окружение. Команда `python3` должна указывать на Python 3.12 или новее, при необходимости замените её на `python3.14`:

   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   python -m pip install -r requirements.txt
   jupyter lab notebooks/etl.ipynb
   ```

5. В Jupyter выберите Kernel → Restart Kernel and Run All Cells.
   В последней ячейке появятся `SELECT COUNT(*)` и первые пять строк из PostgreSQL.
   Повторите полный запуск: при исходных параметрах количество строк должно остаться 750.
   Сохраните выполненный ноутбук.

6. Для проверки через терминал:

   ```bash
   docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT COUNT(*) FROM economics.indicators;"'
   ```

Для остановки с сохранением данных:

```bash
docker compose down
```

## Результат выполнения

Полный пайплайн проверен на Linux с PostgreSQL 15 в Docker.
После повторного запуска в таблице остаётся 750 строк.
Фактические результаты сохранены в `notebooks/etl.ipynb`.

Скриншот вывода последней ячейки:

![Результат выполнения ETL в Jupyter](etl-result-screenshot.png)
