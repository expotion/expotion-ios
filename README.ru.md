<p align="center">
  <a href="https://expotion.tech/">
    <img src="docs/expotion-logo.png" width="112" height="112" alt="Логотип Expotion">
  </a>
</p>

# Expotion для iOS

[English](README.md) · **Русский**

Expotion — дневник питания для iOS с открытым исходным кодом. Находи продукты по названию или штрихкоду, записывай порции, следи за калориями, КБЖУ и изменением веса. [Открыть Expotion в браузере](https://expotion.tech/).

## Сборка своей версии

- Если распространяешь неофициальную сборку, используй своё название и иконку. Сохрани название Expotion и ссылку на сайт в [уведомлении об авторстве](NOTICE.md).
- Перед распространением изменённой сборки прочитай [лицензию](LICENSE). По GPL нужно предоставить получателям доступ к соответствующему исходному коду.
- О том, как сообщить об уязвимости приватно, читай в [политике безопасности](SECURITY.md).

## Быстрая сборка

### 1. Скачай исходники

```bash
git clone https://github.com/expotion/expotion-ios.git
cd expotion-ios
```

### 2. Настрой Xcode

Установи [rustup](https://rustup.rs/) и подготовь движок распознавания речи для симулятора.

```bash
rustup toolchain install 1.91.1 --profile minimal
./scripts/prepare-tinyasr.sh iphonesimulator
```

Установи [Xcode](https://developer.apple.com/xcode/) с SDK iOS 26 или новее и симуляторами iOS и watchOS. Сборка для iPhone включает [приложение для Apple Watch](docs/architecture.md#apple-watch) с поддержкой watchOS 10 и новее. Открой `ExpCalc.xcodeproj`, выбери схему `ExpCalc` и симулятор iPhone. Нажми **Run**.

Собрать приложение для симулятора можно и из терминала.

```bash
xcodebuild -project ExpCalc.xcodeproj -scheme ExpCalc \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## Сборка на iPhone и настройки API

- Перед сборкой на iPhone выполни `./scripts/prepare-tinyasr.sh iphoneos`. Подробнее в [описании tinyasr](ThirdParty/TinyASR/NOTICE.md).
- Для запуска на iPhone выбери свою команду разработчика в **Signing & Capabilities** и используй идентификаторы приложений, доступные этой команде. Настрой подпись и для расширений, если они входят в сборку.
- Для входа и синхронизации дневника приложение использует API Expotion. Клиент API находится в [`ExpCalc/App/API.swift`](ExpCalc/App/API.swift). Для проверки действий, которые меняют дневник, используй тестовый аккаунт.

## Частые вопросы

**Где попробовать Expotion без Xcode?** [Открой веб-приложение](https://expotion.tech/app).

**Куда отправлять правки?** Создай ветку от `dev` и открой pull request в `dev`. Порядок проверки описан в [правилах участия](CONTRIBUTING.md). Мейнтейнер — [@izumitellur](https://github.com/izumitellur).

## Лицензия

Исходный код iOS-приложения доступен по [GNU GPL версии 3 или любой более поздней версии](LICENSE). Условия указания первоисточника и использования символики описаны в [NOTICE.md](NOTICE.md).
