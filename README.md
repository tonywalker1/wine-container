# wine-container

OCI container for Wine (or CodeWeavers' CrossOver) using Buildah and Podman.

Many old but useful Windows apps are poorly maintained or no longer patched. Others, while newer, are potentially
buggy or have security issues. One solution is to run those apps in a container. That is the point of this project.

## Goals

* Use rootless Podman, so that a breakout lands in an unprivileged user namespace.
* All data is written to a volume (or a host directory you name) and, except the sockets for graphics and audio, the
  container has no access to the host's filesystem. See [Sandbox](#sandbox) for exactly what is shared.
* Support CodeWeavers' CrossOver in addition to Wine.

## Breaking Changes in v3.0

v3.0 confines the running container to what a Windows GUI app needs. If you used an earlier release, read
[Upgrading from v2](#upgrading-from-v2).

* The container runs as your user rather than as root, and the home directory is `/home/wine` instead of `/root`.
* X11 and the D-Bus session bus are no longer shared; Wayland is the default display. `--x11` brings X11 back.
* Unknown options and stray arguments are errors instead of being ignored with a warning.
* `build_wine_container -d` is deprecated and does nothing: `run_wine_container` creates the volume when it first
  needs it.

## Requirements

* [Podman](https://podman.io/) 5.3 or later, with [passt](https://passt.top/) 2024_08_14 or later for the default
  pasta network. Debian 13 and current Fedora meet both.
* [Buildah](https://buildah.io/), for building images.
* A Wayland session for GUI apps (or X11 with `--x11`), and PipeWire's `pipewire-pulse` or PulseAudio for sound.

## Installation

The scripts find their library through symlinks, so clone the repository anywhere and link the two scripts onto your
`PATH`:

```shell
git clone https://github.com/tonywalker1/wine-container.git ~/src/wine-container
ln -s ~/src/wine-container/build_wine_container ~/src/wine-container/run_wine_container ~/.local/bin/
```

## Quick Start

Build an image, then run an app from it:

```shell
build_wine_container -n crappy-app
run_wine_container -d crappy-home -n crappy-app -- wine "/home/wine/Downloads/crappy app.exe"
```

The build creates an OCI image named *crappy-app*; image names must be lowercase. The run starts the app in a new
container from that image, with a volume named *crappy-home* as its home directory, created on first use.
Everything after `--` is the command and its arguments, passed through unchanged, so paths with spaces work. The
older `-r "command"` form still works but splits on whitespace. With no command, you get a bash shell in the
container.

Both scripts describe every option with `--help`.

## Building Images

### Wine Source

| Source      | Description                        | Use Case                                         |
|-------------|------------------------------------|--------------------------------------------------|
| `debian`    | Debian's packaged Wine (default)   | Stable, well-tested, older versions              |
| `winehq`    | Latest Wine from WineHQ repository | Newest features, latest compatibility            |
| `crossover` | CodeWeavers CrossOver (commercial) | Professional support, specific app compatibility |

```shell
# Debian's Wine on the latest Debian (Wine 10 on Debian 13)
build_wine_container -n crappy-app

# The latest stable Wine from WineHQ
build_wine_container --wine-source winehq -n crappy-app

# CrossOver, from the DEB package you downloaded from CodeWeavers
build_wine_container --wine-source crossover --crossover-pkg ~/Downloads/crossover_25.0.0-1.deb -n crappy-app
```

For CrossOver, a `license.txt` and `license.sig` next to the package are copied into the image as well.

The WineHQ signing key is pinned by fingerprint in [build_wine_container](build_wine_container): the build stops if
the downloaded key file holds any other primary key.

### Debian Version

```shell
build_wine_container --debian-version latest      # default; currently Debian 13 (trixie)
build_wine_container --debian-version trixie      # Debian 13
build_wine_container --debian-version bookworm    # Debian 12
```

Bookworm's regular security support ended in July 2026; it now receives Debian LTS updates until June 2028. Its own
Wine is 8.0, which cannot draw through Wayland, so with `--wine-source debian` it needs `--x11`. Bullseye and buster
are not offered: both are past the end of all Debian support.

### Customizing the Image

`--firefox` adds Firefox ESR, for apps that open links or show web content.

For anything else, `--extra` runs a script of yours after Wine is installed and before the image is committed. It runs
on the host, as you, and gets the working container's name as its first argument; it changes the image through
`buildah`. Start from [extra_script_example.sh](extra_script_example.sh). The `extra/` directory is ignored by git,
so you can keep your scripts there:

```shell
mkdir -p extra
cp extra_script_example.sh extra/crappy-app.sh
build_wine_container -e extra/crappy-app.sh -n crappy-app
```

### Keeping Images Up to Date

An image is a snapshot. Each build pulls the base image if the registry has a newer one and installs every pending
Debian update, but nothing updates an image after it is built, so rebuild regularly with the same options. The rebuild
replaces the image and leaves the home volume, and with it the Wine prefix and installed apps, untouched.

The previous image is deleted after the new one is committed. `--keep` keeps it, untagged; `podman image prune`
removes such images later.

## Running Apps

### The Home Directory

`-d` names the volume mounted at `/home/wine`, which holds the Wine prefix (`.wine`) and everything the app writes.
Rootless Podman stores it in `~/.local/share/containers/storage/volumes/<name>/_data`, owned by you, so you can copy,
rename, or delete files there from the host.

To keep the home directory in a host directory instead, pass an absolute path to `-d`. Add further directories with
`-m`, for example a read-only directory of installers:

```shell
run_wine_container -d "$HOME/WineApps/crappy-app" \
    -m "$HOME/Downloads/installers:/mnt/installers:ro" \
    -n crappy-app -- wine /mnt/installers/setup.exe
```

`-m` takes Podman's `--volume` syntax, so a source that is not a path (no leading `/` or `.`) names a volume instead.
Mount extra directories outside `/home/wine`: Podman creates a mountpoint nested in the home directory as a
subordinate UID, leaving a directory you can remove only through `podman unshare`.

On first use of a new prefix, Wine offers to download Wine Mono and Wine Gecko, which some apps need for .NET and
HTML. That requires network access.

When the command exits, the container waits for Wine's server to exit too, because that is when it writes the
registry to the prefix; ending the container sooner loses every registry change since its last periodic save. The
server exits a few seconds after the last Windows program does, so a program that leaves something running in the
background keeps the container alive until that ends as well.

### One Container per Home

Only one container runs at a time for each home volume or directory. Wine shares one server between every program
using a prefix, and finds it through a socket in `/tmp`, which is private to each container; a second container on the
same home would start a second server, and the two would overwrite each other's registry changes. So a second
`run_wine_container` with the same `-d` stops with an error naming the running container. To run another program
alongside the first, run it in that container:

```shell
podman exec -it wine-0123456789ab wine "C:\\path\\to\\other.exe"
```

The name is `wine-` and twelve hex digits derived from the home, so it stays the same from run to run. The program
runs with the options the first container was started with; its network, mounts and display cannot be changed from
the second command line, which is why `run_wine_container` refuses rather than joining the running container itself.

### CrossOver

CrossOver keeps its bottles in `~/.cxoffice`, so they too live in the home volume. Start CrossOver's own interface, or
run a program in a bottle directly:

```shell
run_wine_container -d crappy-home -n crappy-app -- /opt/cxoffice/bin/crossover
run_wine_container -d crappy-home -n crappy-app -- /opt/cxoffice/bin/wine --bottle MyBottle "C:\\path\\to\\app.exe"
```

CrossOver 25 and earlier may need `--x11`; CrossOver 26 improved its Wayland support.

### Desktop Launchers

`run_wine_container` allocates a terminal only when it has one, so it also works from a desktop entry. For example,
`~/.local/share/applications/crappy-app.desktop`:

```ini
[Desktop Entry]
Type=Application
Name=Crappy App
Exec=/home/you/.local/bin/run_wine_container -d crappy-home -n crappy-app -- wine "/home/wine/.wine/drive_c/Program Files/Crappy/app.exe"
Terminal=false
```

`Exec` does not expand `~` or variables, so give absolute paths.

### NTSync

Wine 11 and later can do Windows synchronization in the kernel through `/dev/ntsync`, which speeds up some
multi-threaded apps and games. It needs Linux 6.14 or later, Wine from `--wine-source winehq` (Debian 13's own Wine is
10.0), and the `ntsync` module loaded (`sudo modprobe ntsync`, or list it in `/etc/modules-load.d/`). Then pass
`--ntsync`:

```shell
run_wine_container -d crappy-home -n crappy-app --ntsync -- wine app.exe
```

It is off by default because the driver is new and widens the kernel interface the app can reach.

## Sandbox

`run_wine_container` gives the container only what a Windows GUI app needs.

| Shared with the container              | Notes                                                              |
|----------------------------------------|--------------------------------------------------------------------|
| The home volume or directory (`-d`)    | Mounted at `/home/wine`                                            |
| Directories given with `-m`            | Use `:ro` for anything the app should not change                   |
| The Wayland socket                     | When `WAYLAND_DISPLAY` is set                                      |
| The PulseAudio socket (`pulse/native`) | Playback and recording; `--no-audio` to omit (see below)           |
| `/dev/dri`                             | GPU rendering                                                      |
| `/dev/ntsync`                          | Only with `--ntsync`                                               |
| The network, through pasta             | `--network MODE` to change, `--no-network` to omit                 |

Not shared, deliberately:

* **The D-Bus session bus.** Through `systemd --user` it can start any command on the host as you, which would void
  the sandbox. Wine does not need it.
* **The X11 socket**, unless you pass `--x11`. Every X11 client can read the keyboard and screen of every other
  client on the same server. Wine 10 and later draw through Wayland when no `DISPLAY` is set; use `--x11` only for
  older Wine (Debian 12's Wine 8.0, older CrossOver) or an app that fails under Wayland.
* **PipeWire's native socket.** It exposes every audio and video node, microphones and screen-capture streams
  included.

The PulseAudio socket is narrower than PipeWire's but is not playback-only. A PulseAudio client can list and record
from every audio source: the microphones, and the monitor of each output, which carries whatever the desktop is
playing. On a Debian 13 host with pipewire-pulse, a container given the socket listed both microphones and both
output monitors, and `parec` recorded three seconds from a monitor: 529,200 bytes, exactly 44.1kHz stereo 16-bit.
Pass `--no-audio` to any app that does not need sound.
* **The rest of `$XDG_RUNTIME_DIR`.** The container gets a private, empty runtime directory holding only the sockets
  above; the host's holds keyring, SSH and GPG agent sockets.
* **Input and USB devices** (`/dev/input`, hidraw, `/dev/bus/usb`). The compositor delivers keyboard and mouse input
  over Wayland. Passing input devices would let the app read every keystroke on the host.

The container runs as your user (`--userns=keep-id`), with every capability dropped (`--cap-drop=all`) and
`no-new-privileges`, and is removed when it exits. The image's system files belong to the container's root, a
subordinate UID, so the app cannot change them.

The network runs in its own namespace. Host services bound only to `127.0.0.1` are not reachable from the container;
services bound to all interfaces are, through `host.containers.internal`, just as they are from your LAN. To hide the
host's services as well while keeping internet access:

```shell
run_wine_container --network pasta:--map-guest-addr,none -n crappy-app -- wine app.exe
```

### SELinux

SELinux's `container_t` policy does not let a container connect to the Wayland or PulseAudio sockets, so on SELinux
systems `run_wine_container` runs the container with `--security-opt label=disable`. The other layers above still
apply; only SELinux's separation of this container from the rest of your session is lost. Restoring it takes a policy
written for these sockets, for example one generated with [udica](https://github.com/containers/udica), which this
project does not ship.

### Checking the Sandbox

Check what the container can see from inside it rather than trusting the flags:

```shell
run_wine_container -n crappy-app -- bash -c \
    'grep -E "^(CapEff|CapBnd|NoNewPrivs)" /proc/self/status; ls /dev; ls -A "$XDG_RUNTIME_DIR"; cut -d" " -f5 /proc/self/mountinfo'
```

On a Debian 13 host with Wayland, PipeWire and an AMD GPU, the output reads as follows: no capabilities,
`no-new-privileges` set, only `dri` beyond the standard devices, only the two sockets in the runtime directory, and
no host paths mounted besides the home volume and those sockets (the `/proc` and `/sys` entries are podman masking
them):

```text
CapEff:	0000000000000000
CapBnd:	0000000000000000
NoNewPrivs:	1
core
dri
fd
full
mqueue
null
ptmx
pts
random
shm
stderr
stdin
stdout
tty
urandom
zero
pulse
wayland-0
/run/.containerenv
/home/wine
/dev/shm
/etc/hosts
/etc/resolv.conf
/etc/hostname
/dev/dri/renderD128
/dev/dri/card0
/run/user/1000/wayland-0
/run/user/1000/pulse/native
/
/proc
/sys
/dev
/dev/pts
/dev/mqueue
/run/user/1000
/sys/fs/cgroup
/dev/null
/dev/zero
/dev/full
/dev/tty
/dev/random
/dev/urandom
/proc/acpi
/proc/kcore
/proc/keys
/proc/timer_list
/sys/devices/virtual/powercap
/sys/firmware
/sys/devices/virtual/powercap
/proc/asound
/proc/bus
/proc/fs
/proc/irq
/proc/sys
/proc/sysrq-trigger
```

## Troubleshooting

* **`Warning: no display server detected`.** `WAYLAND_DISPLAY` is unset or its socket is missing, as under `ssh` or
  `sudo`. Run from your desktop session, or pass `--x11` on an X11 session.
* **The app starts but draws nothing, or windows misbehave.** Try `--x11`; Wine's Wayland driver is younger than its
  X11 driver.
* **No sound.** `run_wine_container` warns when `$XDG_RUNTIME_DIR/pulse/native` is missing. On PipeWire systems,
  install and enable `pipewire-pulse`.
* **Slow 3D.** Check that `/dev/dri` exists on the host and that you can open its `renderD*` nodes; otherwise Wine
  falls back to rendering on the CPU.
* **`invalid image name`.** Image names must be lowercase; volume names need not be.
* **Leftover `*-working-container` entries in `buildah containers`.** Releases before v3.0 left the working
  container behind when a build failed. Remove each with `buildah rm NAME`.

## Upgrading

### Upgrading from v2

Earlier releases ran as root and mounted the volume at `/root`. The same volume now appears at `/home/wine`, so the
Wine prefix (`.wine`) carries over without changes, and file ownership already matches your user. Wine keeps per-user
files under `drive_c/users/<name>`, so settings an app stored under `drive_c/users/root` must be moved to
`drive_c/users/<your user name>`.

Rebuild your images: v3.0 images set a UTF-8 locale (`LANG=C.UTF-8`), without which Wine cannot handle non-ASCII
file names.

### Upgrading from v1

v2.0 dropped Fedora-based images in favor of Debian, choosing the Wine source instead of the base OS. With 32-bit
Wine and Mesa, a Debian image is ~2.5GB with Debian's Wine and ~3.1GB with WineHQ's, against ~4.2GB for Fedora.
If you need Fedora, use the [v1 tag](https://github.com/tonywalker1/wine-container/tree/v1), which marks the last
commit of v1. v1 is retired and receives no fixes:

```shell
git clone -b v1 https://github.com/tonywalker1/wine-container.git
```

The v1 options were removed, and passing one is an error:

| v1 Option             | Replacement                                    | Notes                                      |
|-----------------------|------------------------------------------------|--------------------------------------------|
| `--base fedora`       | `--wine-source winehq`                         | Provides same Wine versions, smaller image |
| `--base debian`       | `--wine-source debian`                         | The default                                |
| `--base <custom-uri>` | Not supported                                  | Use `--debian-version` for version control |
| `--crossover FILE`    | `--wine-source crossover --crossover-pkg FILE` | DEB packages only                          |

## Platforms

This project should work on any recent Linux distribution that meets the [requirements](#requirements). It is used on
Fedora (Silverblue and Kinoite) and Debian 13.

## Contributing

I would love suggestions, fixes, documentation, examples, and other contributions. See
[CONTRIBUTING](CONTRIBUTING.md) and [CODE_OF_CONDUCT](CODE_OF_CONDUCT.md) for details.

See [CONTRIBUTORS](CONTRIBUTORS.md) for a list of contributors.
