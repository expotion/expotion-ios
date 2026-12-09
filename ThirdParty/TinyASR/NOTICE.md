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

## Silero VAD

The bundled voice activity model is [Silero VAD](https://github.com/snakers4/silero-vad),
distributed upstream under the MIT License.

```text
MIT License

Copyright (c) 2020-present Silero Team

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
