# Asterism
Client patch for Stella Sora, designed to work with the [Astralis server emulator](https://git.xeondev.com/nyan/astralis).

## Contents
- [Getting started](#getting-started)
- [Requirements](#requirements)
- [Prebuilt binary](#prebuilt-binary)
- [Steps to compile](#steps-to-compile)
- [Usage](#usage)
- [License](#license)

## Requirements
To build from source you need:

- [Git](https://git-scm.com/): so you can clone the repo.
- Zig `0.16.0`, you can use [zvm](https://git.xeondev.com/nyan/zvm) or install it manually:
	- [Windows](https://ziglang.org/download/0.16.0/zig-x86_64-windows-0.16.0.zip)
	- [Linux](https://ziglang.org/download/0.16.0/zig-x86_64-linux-0.16.0.tar.xz)

The patch should be compatible with any version of the game, if it stops
working open a new issue or report it in the [Reversed Rooms Discord server](https://discord.xeondev.com/).

## Getting started

Asterism is the client-side part of the setup. It does not provide a server by
itself. If you are using it with [Astralis](https://git.xeondev.com/nyan/astralis),
start the servers first, then choose one of these options:

- [Prebuilt binary](#prebuilt-binary) if you want to download Asterism directly.
- [Steps to compile](#steps-to-compile) if you want to build it yourself.

Once you have `StellaSora.patched.exe`, follow the [usage instructions](#usage)
to place and run it.

## Prebuilt binary
The prebuilt binary is available from the [release page](https://git.xeondev.com/nyan/asterism/releases).

## Steps to compile
```sh
git clone https://git.xeondev.com/nyan/asterism.git
cd asterism
zig build -Doptimize=ReleaseSafe
```

The compiled binary will be inside `zig-out/bin/`.

## Usage
Move `StellaSora.patched.exe` to the game directory, after you run it the game
traffic will be redirected to your local server, you can also rename it to just
`StellaSora.exe`, but the recommendation is to keep the original executable so
you can run the game normally to update it to a newer version.

## License
This repository was made public in the hopes that it will be useful. However,
it comes with no warranty whatsoever (expressed or implied). It's licensed
under [GNU Affero General Public License v3](LICENSE).
# launcher
