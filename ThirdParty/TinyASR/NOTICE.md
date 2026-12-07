# tinyasr in Expotion iOS

Expotion iOS builds and links [tinyasr](https://github.com/dkaraush/tinyasr) by
Dmytro Karaush at revision [e4faba5](https://github.com/dkaraush/tinyasr/tree/e4faba513ab85def7327b09df39feb0edb06e3d6).
The same revision supplies the Russian model and the Silero voice activity model.
The tinyasr code and model files in the upstream repository are distributed under
GPL-3.0-or-later. See the accompanying license and upstream repository.

The build script in the Expotion iOS source tree specifies how to fetch and
compile the exact revision used by the app.

## Local setup

With Xcode and rustup installed, run these commands from the repository root:

```sh
rustup toolchain install 1.91.1 --profile minimal
./scripts/prepare-tinyasr.sh iphonesimulator
./scripts/prepare-tinyasr.sh iphoneos
```

Prepare only the platform you intend to build. Generated files are kept in
`.build/tinyasr`. The recognition model ships with the app and can be loaded
without a network connection.
