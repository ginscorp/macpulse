# MacPulse

[English](README.md)

![Нативные панели нагрузки, памяти, батареи и сети в строке меню.](docs/assets/hero-ru.png)

[Локальная сборка](#локальная-сборка) · [Скриншоты](#скриншоты) · [Исходный выпуск](https://github.com/ginscorp/macpulse/releases/tag/v0.1.10-build.52)

MacPulse — нативный монитор процессора, памяти, дисков, батареи и сети в строке меню macOS. Версия **0.1.10 (сборка 52)** умеет автоматически выбирать активный Wi-Fi или Ethernet и поддерживает ручной выбор. Использует Swift, AppKit, SwiftUI, Objective-C и C.

## Возможности

- Смотрите нагрузку, память, диски, температуру и батарею из строки меню.
- Открывайте отдельные панели с короткой историей и подробностями.
- Выбирайте активный сетевой интерфейс автоматически или вручную.

## Локальная сборка

На Apple silicon с macOS 14+ и установленными инструментами командной строки Xcode соберите приложение в новой папке:

```sh
python3 tools/build.py /tmp/macpulse-local-build
open /tmp/macpulse-local-build/MacPulse.app
```

Приложение получает локальную подпись. В публичном выпуске доступны архивы исходников. При запросе публичного IP приложение может обратиться к ipwho.is. Для показа идентификаторов сети Wi-Fi macOS может запросить доступ к геопозиции. Доступность показателей зависит от оборудования и системы. Локальная сборка не нотариализована Apple.

## Скриншоты

Кадры показывают реальный интерфейс на вымышленных данных.

<table>
<tr>
<td align="center" width="50%"><strong>Нагрузка CPU и GPU</strong><br><br><a href="docs/assets/cpu.png"><img src="docs/assets/cpu.png" width="360" alt="Нагрузка CPU и GPU"></a></td>
<td align="center" width="50%"><strong>Состояние и заряд батареи</strong><br><br><a href="docs/assets/battery.png"><img src="docs/assets/battery.png" width="360" alt="Состояние и заряд батареи"></a></td>
</tr>
<tr>
<td align="center" width="50%"><strong>Использование и давление памяти</strong><br><br><a href="docs/assets/memory.png"><img src="docs/assets/memory.png" width="360" alt="Использование и давление памяти"></a></td>
<td align="center" width="50%"><strong>Трафик и выбор сетевого интерфейса</strong><br><br><a href="docs/assets/network.png"><img src="docs/assets/network.png" width="360" alt="Трафик и выбор сетевого интерфейса"></a></td>
</tr>
</table>

## Лицензия и участие

[Лицензия MIT](LICENSE) · [Уведомления сторонних авторов](THIRD_PARTY_NOTICES.md) · [AGENTS.md](AGENTS.md)
