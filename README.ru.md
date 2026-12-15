# MacPulse

[English](README.md) · **0.1.10 · сборка 61** · Apple silicon · macOS 14+

Монитор в строке меню Mac показывает загрузку процессора и памяти, активность дисков, трафик, температуры и заряд батареи.

- Смотри скорость загрузки и отправки в Мбит/с и МБ/с. Сравнивай пики со средним за 30 секунд текущего трафика.
- Переключай скорость и объём операций каждого физического диска. Проверяй ATA SMART по запросу, если диск и переходник поддерживают его.
- Сравнивай общее время на батарее с работой без сна. Меняй порядок разделов, тему и размер сводки.

<p align="center"><a href="docs/assets/hero-ru.png"><img src="docs/assets/hero-ru.png" width="346" alt="Обзор"></a></p>

## Сборка и запуск

В выпуск входят исходники. Установи Python 3 и Xcode Command Line Tools. Из папки распакованных исходников выполни команды, указав новый путь для сборки.

```sh
python3 tools/build.py /tmp/macpulse-61
open /tmp/macpulse-61/MacPulse.app
```

Скрипт компилирует Swift, Objective-C и C, локально подписывает приложение и проверяет подпись. Нотариальной проверки Apple нет. Нажми на пульс в строке меню. Esc возвращает из подробностей в сводку.

## Сравнение с тестом скорости

В «Сети» выбери основное подключение и начни замер за 30 секунд. Дождись первого отсчёта и запусти тест скорости. Меню можно закрыть. Замер учитывает локальный трафик и простои до первого отсчёта через 30 секунд или позже. Сравни пики загрузки и отправки отдельно.

## Приватность и оборудование

Проверка внешнего IP включена по умолчанию. При открытом меню MacPulse может обращаться к ipwho.is, и сервис видит твой IP. Это можно отключить в настройках. Для имени Wi-Fi и BSSID может потребоваться разрешение на геолокацию. История остаётся в памяти. Набор датчиков зависит от оборудования. Запрос SMART может разбудить спящий диск.

## Разделы

Настоящий интерфейс с вымышленными показателями. Нажми на изображение, чтобы увеличить.

<table>
<tr><td width="50%" valign="top"><strong>Скорость сети и пики</strong><br><br><a href="docs/assets/network-ru.png"><img src="docs/assets/network-ru.png" width="356" alt="Скорость сети и пики"></a></td><td width="50%" valign="top"><strong>Физические диски</strong><br><br><a href="docs/assets/disks-ru.png"><img src="docs/assets/disks-ru.png" width="356" alt="Физические диски"></a></td></tr>
<tr><td width="50%" valign="top"><strong>Батарея</strong><br><br><a href="docs/assets/battery-ru.png"><img src="docs/assets/battery-ru.png" width="356" alt="Батарея"></a></td><td width="50%" valign="top"><strong>CPU и GPU</strong><br><br><a href="docs/assets/cpu-ru.png"><img src="docs/assets/cpu-ru.png" width="356" alt="CPU и GPU"></a></td></tr>
</table>

[Память](docs/assets/memory-ru.png) · [MIT](LICENSE) · [Stats](THIRD_PARTY_NOTICES.md) · [AGENTS.md](AGENTS.md)
