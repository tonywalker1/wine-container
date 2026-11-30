# wine-container

OCI Container for Wine (or Codeweaver's Crossover) using Buildah and Podman.

Many old but useful Windows apps are probably poorly maintained or patched.
Others that, while newer, are potentially buggy or have security issues. One
solution is to run those apps in a container. That is the point of this project.

## 🚨 Breaking Changes in v2.0

> **Fedora-based images are no longer supported. If you need that, please use
the [v1 branch](https://github.com/tonywalker1/wine-container/tree/v1).**

This version introduces significant changes to simplify maintenance and reduce complexity:

### Key Changes

- **Debian-only base images** (Fedora support removed)
- **Wine source selection** instead of base OS selection (e.g., Debian vs WineHQ)
- **Smaller container images** (~2.6GB with 32-bit Wine and Mesa, vs ~4.2GB for Fedora)
- **Simplified command-line interface**

### Rationale

- **Image size**: Debian images are ~40% smaller than Fedora equivalents
- **Consistency**: Single base OS reduces complexity and maintenance burden
- **Wine versions**: WineHQ repository provides the latest Wine versions on a stable Debian base
- **Performance**: Smaller images mean faster downloads and less storage usage

## Goals

* Use Podman (rootless) to limit breakout attacks.
* All data is written to a volume (or a host directory you name) and, except
  the sockets for graphics and audio, the containers have no access to the
  underlying filesystem. See [Sandbox](#sandbox) for exactly what is shared.
* Allow Windows apps to be orchestrated as a part of a collection of containers.
* Support Codeweaver's Crossover in addition to Wine.

## Wine Source Options

Choose your Wine installation source based on your needs:

| Source      | Description                        | Use Case                                         |
|-------------|------------------------------------|--------------------------------------------------|
| `debian`    | Debian's packaged Wine (default)   | Stable, well-tested, older versions              |
| `winehq`    | Latest Wine from WineHQ repository | Newest features, latest compatibility            |
| `crossover` | CodeWeavers Crossover (commercial) | Professional support, specific app compatibility |

## Documentation and Usage

Building and running are facilitated by two scripts: *build_wine_container*
and *run_wine_container*. Each script offers help in the usual way, for example:

```shell
build_wine_container --help
```

### Basic Usage

```shell
# Default: Debian Wine on latest Debian
build_wine_container -d CrappyHomeVolume -f -n CrappyWindowsApp

# Latest Wine version
build_wine_container --wine-source winehq -d CrappyHomeVolume -f -n CrappyWindowsApp

# Specific Debian version with WineHQ
build_wine_container --wine-source winehq --debian-version bookworm -d CrappyHomeVolume -n CrappyWindowsApp

# Crossover (requires DEB package)
build_wine_container --wine-source crossover --crossover-pkg /path/to/crossover.deb -d CrappyHomeVolume -n CrappyWindowsApp
```

Then run your application:

```shell
run_wine_container -d CrappyHomeVolume -n CrappyWindowsApp -- wine "/path/to/crappy app.exe"
```

The build creates a volume named *CrappyHomeVolume* and an OCI image named
*CrappyWindowsApp*; the run command starts the app in a new container from that
image. Everything after `--` is the command and its arguments, passed through
unchanged, so paths with spaces work. The older `-r "command"` form still works
but splits on whitespace.

To keep the home directory in a host directory instead of a volume, pass an
absolute path to `-d`. Add further directories with `-m`, for example a
read-only directory of installers:

```shell
run_wine_container -d "$HOME/WineApps/home" \
    -m "$HOME/Downloads/installers:/mnt/installers:ro" \
    -n CrappyWindowsApp -- wine /mnt/installers/setup.exe
```

Mount extra directories outside `/home/wine`: podman creates a mountpoint
nested in the home directory as a subordinate UID, leaving a directory you can
remove only through `podman unshare`.

### Debian Version Selection

You can specify which Debian version to use as the base:

```shell
# Use latest Debian (default)
build_wine_container --debian-version latest

# Use specific stable release
build_wine_container --debian-version trixie      # Debian 13
build_wine_container --debian-version bookworm    # Debian 12
```

Bullseye and buster are no longer offered: both are past the end of Debian's
security support.

## Sandbox

`run_wine_container` gives the container only what a Windows GUI app needs.

| Shared with the container                     | Notes                                               |
|-----------------------------------------------|-----------------------------------------------------|
| The home volume or directory (`-d`)           | Mounted at `/home/wine`                             |
| Directories given with `-m`                   | Use `:ro` for anything the app should not change    |
| The Wayland socket                            | When `WAYLAND_DISPLAY` is set                       |
| The PulseAudio socket (`pulse/native`)        | Served by pipewire-pulse on PipeWire systems; `--no-audio` to omit |
| `/dev/dri`                                    | GPU rendering                                       |
| The network, through pasta                    | `--network MODE` to change, `--no-network` to omit  |

Not shared, deliberately:

* **The D-Bus session bus.** Through `systemd --user` it can start any command
  on the host as you, which would void the sandbox. Wine does not need it.
* **The X11 socket**, unless you pass `--x11`. Every X11 client can read the
  keyboard and screen of every other client on the same server. Wine 9 and later
  draw through Wayland when no `DISPLAY` is set; use `--x11` only for older Wine
  (for example `--debian-version bookworm`) or an app that fails under Wayland.
* **PipeWire's native socket.** It exposes every audio and video node,
  microphones and screen-capture streams included.
* **The rest of `$XDG_RUNTIME_DIR`.** The container gets a private, empty
  runtime directory holding only the sockets above; the host's holds keyring,
  SSH and GPG agent sockets.
* **Input and USB devices** (`/dev/input`, hidraw, `/dev/bus/usb`). The
  compositor delivers keyboard and mouse input over Wayland. Passing input
  devices would let the app read every keystroke on the host.

The container runs as your user (`--userns=keep-id`), with every capability
dropped (`--cap-drop=all`) and `no-new-privileges`, and is removed when it
exits.

The network runs in its own namespace. Host services bound only to `127.0.0.1`
are not reachable from the container; services bound to all interfaces are,
through `host.containers.internal`, just as they are from your LAN. To hide the
host's services as well while keeping internet access:

```shell
run_wine_container --network pasta:--map-guest-addr,none -n CrappyWindowsApp -- wine app.exe
```

### SELinux

SELinux's `container_t` policy does not let a container connect to the Wayland
or PulseAudio sockets, so on SELinux systems `run_wine_container` runs the
container with `--security-opt label=disable`. The other layers above still
apply; only SELinux's separation of this container from the rest of your
session is lost. Restoring it takes a policy written for these sockets, for
example one generated with [udica](https://github.com/containers/udica), which
this project does not ship.

### Checking the sandbox

Check what the container can see from inside it rather than trusting the flags:

```shell
run_wine_container -n CrappyWindowsApp -- bash -c \
    'grep -E "^(CapEff|CapBnd|NoNewPrivs)" /proc/self/status; ls /dev; ls -A "$XDG_RUNTIME_DIR"; cut -d" " -f5 /proc/self/mountinfo'
```

## Migration Guide

### From v1.x Fedora Usage

```shell
# OLD (v1.x): Fedora with newer Wine
build_wine_container --base fedora

# NEW (v2.x): Debian with WineHQ (equivalent functionality, smaller image)
build_wine_container --wine-source winehq --debian-version latest
```

### From v1.x Debian Usage

```shell
# OLD (v1.x): Debian base
build_wine_container --base debian

# NEW (v2.x): Explicit Debian Wine (same functionality)
build_wine_container --wine-source debian --debian-version latest
```

### From v1.x Crossover Usage

```shell
# OLD (v1.x): Crossover
build_wine_container --crossover /path/to/crossover.deb

# NEW (v2.x): Crossover as wine source
build_wine_container --wine-source crossover --crossover-pkg /path/to/crossover.deb
```

## Deprecated Options

The following options are deprecated and have been removed:

| Deprecated Option     | Replacement                                    | Notes                                      |
|-----------------------|------------------------------------------------|--------------------------------------------|
| `--base fedora`       | `--wine-source winehq`                         | Provides same Wine versions, smaller image |
| `--base debian`       | `--wine-source debian --debian-version latest` | More explicit                              |
| `--crossover`         | `--wine-source crossover --crossover-pkg`      | Unified interface                          |
| `--base <custom-uri>` | Not supported                                  | Use `--debian-version` for version control |

**Note**: Only Crossover DEB packages are supported (RPM support removed with Fedora).

## Volume Storage

The volume is stored on the container host
in ```~/.local/share/containers/storage/volumes/$HOME_VOLUME/_data``` and is
mounted at `/home/wine` in the container. The build script automatically makes
this directory writable from the user that launched Podman, so you can
copy/rename/delete files from the host.

### Upgrading from earlier v2 releases

Earlier releases ran as root and mounted the volume at `/root`. The same volume
now appears at `/home/wine`, so the Wine prefix (`.wine`) carries over without
changes, and file ownership already matches your user. Wine keeps per-user
files under `drive_c/users/<name>`, so settings an app stored under
`drive_c/users/root` must be moved to `drive_c/users/<your user name>`.

## Platforms

This project should work correctly on any recent Linux distribution. I currently
use Fedora (Silverblue and Kinoite), so this is well-tested.

## Dependencies

* [Buildah](https://buildah.io/)
* [Podman](https://podman.io/)

## Contributing

I would love suggestions, fixes, documentation, examples, and other
contributions. See [CONTRIBUTING](CONTRIBUTING.md)
and [CODE_OF_CONDUCT](CODE_OF_CONDUCT.md)
for details.

See [CONTRIBUTORS](CONTRIBUTORS.md) for a list of contributors.

## Legacy Version

**Need Fedora support?** Use
the [v1 branch](https://github.com/tonywalker1/wine-container/tree/v1) which maintains the original functionality:

```shell
git clone -b v1 https://github.com/tonywalker1/wine-container.git
```

The v1 branch will receive critical bug fixes but no new features.
