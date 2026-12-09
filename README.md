# Конспект

iOS-приложение на SwiftUI. Сканирует страницы, распознаёт текст через Apple Vision и делает краткие выжимки локальной моделью. Конспекты хранятся в SwiftData.

## Запуск

Откройте `Konspekt.xcodeproj` и запустите схему `Konspekt`. Минимальная версия приложения — iOS 17. Для MLX нужен физический iPhone с iOS 18 или новее. Модель загружается в настройках.

После изменения `project.yml` или добавления Swift-файлов выполните `xcodegen generate`.

## Проверка

```sh
xcodebuild test -scheme Konspekt -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
bash scripts/iphone-cli.sh DEVICE_UDID model-prompt mlx-community/Qwen3.5-2B-4bit 'Что такое KV-кэш?'
```

CLI, встроенные бенчмарки и команды для проверки OCR лежат в [Konspekt/Debug](Konspekt/Debug). Release исключает эти файлы из сборки. Тесты и замеры XCTest запускаются отдельно из `KonspektTests`.

[CLI](scripts/iphone-cli.sh) · [Хостинг весов](docs/model-hosting.md) · [Замеры GPU на iPhone 15 Pro](benchmarks/iphone-15-pro/duty-cycle-2026-12-08/README.md)
