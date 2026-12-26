<p align="center">
  <a href="https://expotion.tech/">
    <img src="docs/expotion-logo.png" width="112" height="112" alt="Expotion logo">
  </a>
</p>

# Expotion for iOS

**English** · [Русский](README.ru.md)

Expotion is an open-source food diary for iOS. Search for foods by name or barcode, log portions, track calories and macros, and follow changes in your weight. [Use Expotion on the web](https://expotion.tech/).

## Building your own version

- Use a distinct name and icon when distributing an unofficial build. Keep the Expotion name and website link in your [attribution notice](NOTICE.md).
- Review the [license](LICENSE) before distributing a modified build. GPL requires you to make the corresponding source available to recipients.
- See the [security policy](SECURITY.md) for private vulnerability reporting.

## Quick build guide

### 1. Get the source

```bash
git clone https://github.com/expotion/expotion-ios.git
cd expotion-ios
```

### 2. Set up Xcode

Install [rustup](https://rustup.rs/) and prepare the on-device speech engine for the simulator:

```bash
rustup toolchain install 1.91.1 --profile minimal
./scripts/prepare-tinyasr.sh iphonesimulator
```

Install [Xcode](https://developer.apple.com/xcode/) with an iOS 26 or newer SDK and the iOS and watchOS simulator runtimes. The iPhone build includes the `ExpotionWatch` companion app for watchOS 10 or later. Open `ExpCalc.xcodeproj`, select the `ExpCalc` scheme and choose an iPhone simulator. Press **Run**.

To build a simulator app from the terminal:

```bash
xcodebuild -project ExpCalc.xcodeproj -scheme ExpCalc \
  -configuration Debug -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build
```

## Device builds and API configuration

- Run `./scripts/prepare-tinyasr.sh iphoneos` before building for a physical iPhone. See [tinyasr setup and attribution](ThirdParty/TinyASR/NOTICE.md).
- On an iPhone, select your development team in **Signing & Capabilities** and use bundle identifiers owned by that team. Apply the signing settings to any included extensions as well.
- The client uses the Expotion API for sign-in and diary sync. The API client is in [`ExpCalc/App/API.swift`](ExpCalc/App/API.swift). Use a test account when checking features that modify your diary.

## FAQ

**Where can I try Expotion without Xcode?** [Open the web app](https://expotion.tech/app).

**Where do I send changes?** Start a branch from `dev` and open a pull request into `dev`. See [Contributing](CONTRIBUTING.md) for testing and review. The maintainer is [@izumitellur](https://github.com/izumitellur).

## License

The iOS source code is available under [GNU GPL version 3 or any later version](LICENSE). See [NOTICE.md](NOTICE.md) for attribution and branding.
