# minecraft_server_installer

A Bash script that sets up a ready-to-run **Spigot** Minecraft server on Linux with one command.

```bash
sudo ./minecraft_server_install.sh -spigot 1.20.4
```

## Features

- **One-command Spigot install** for any version available on the getbukkit CDN
- **Checks the version first**, before it changes anything on your system
- **Installs Java automatically** (headless OpenJDK 21 or newer)
- **Installs `wget` for you** if it is missing
- **Optional separate folder**: put the server in `spigot-<version>/` or in the current directory
- **EULA prompt**: asks you to accept the Minecraft EULA and writes `eula.txt` for you
- **Generates the config files** (`server.properties`, `spigot.yml`, …) so you can edit them before the first start
- **Creates a `start.sh`** with sensible RAM defaults
- **Fixes file ownership**: the files are owned by your user, not root, so you can run the server without `sudo`
- **Safe to re-run**: overwrites its own files instead of adding duplicate lines

## Supported systems

| Distribution | Java package              | Notes                                  |
|--------------|---------------------------|----------------------------------------|
| Arch Linux   | `jre-openjdk-headless`    | Runs `pacman -Syu` (Arch requires it)  |
| Ubuntu       | `openjdk-21-jre-headless` | 22.04 or newer                         |
| Debian       | `openjdk-21-jre-headless` | 13 (trixie) or newer                   |

## Usage

```bash
chmod +x minecraft_server_install.sh
sudo ./minecraft_server_install.sh [option] [version]
```

| Option            | Description                              |
|-------------------|------------------------------------------|
| `-help`           | Shows the help menu                      |
| `-spigot <version>` | Installs a Spigot server of that version |
| `-forge`          | 🚧 Not implemented yet                   |

### What happens during an install

1. Checks your distribution and that the script runs as root
2. Checks that the requested Spigot version exists
3. Asks whether to install into a separate folder
4. Asks you to accept the Minecraft EULA
5. Installs Java
6. Downloads the server jar and generates the config files
7. Writes `start.sh` and gives the files to your user

## Starting the server

```bash
cd spigot-1.20.4   # only if you chose a separate folder
./start.sh
```

To change the memory, edit the top of `start.sh`:

```bash
max_ram="6G"
min_ram="2G"
```

## Roadmap

- [ ] Forge server support
