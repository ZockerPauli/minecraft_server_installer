# Minecraft Server Installer

One Bash script that sets up a ready-to-run Minecraft server on Linux: **Vanilla**, **Spigot**, **Forge**, **NeoForge**, **Fabric** or a whole **modpack**, with the right Java included. No root needed, no Java to install, no config files to edit.

```bash
wget https://raw.githubusercontent.com/ZockerPauli/minecraft_server_installer/main/minecraft_server_install.sh
chmod +x minecraft_server_install.sh
./minecraft_server_install.sh
```

The script asks a few questions (each with a default, just press Enter), installs everything and offers to start the server.

To get new versions later, no need to download it again: run `./minecraft_server_install.sh --self-update` ([more](#updating-the-installer)).

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [Installing a server](#installing-a-server)
- [The server folder](#the-server-folder)
- [Starting and connecting](#starting-and-connecting)
- [Mods and plugins](#mods-and-plugins)
- [Modpacks](#modpacks)
- [Updating](#updating)
- [Worlds](#worlds)
- [Backups](#backups)
- [When the server crashes](#when-the-server-crashes)
- [Java versions](#java-versions)
- [Limitations](#limitations)

## Features

- **Every server type**: Vanilla, Spigot (plugins), Forge, NeoForge and Fabric (mods), any release version
- **Modpacks** from Modrinth (search or link) or as a file or download link, including CurseForge server packs
- **Mods and plugins** from [Modrinth](https://modrinth.com), picked in a search browser right in the terminal or loaded from a list file; mods they need are added automatically
- **Brings its own Java**, matching the Minecraft version, without touching your system
- **Tools in every server folder**: start, update (server, mods and modpacks), back up, switch or restore worlds, manage mods, explain crashes
- **Crash diagnosis**: after a crash you see the likely reason, the suspected mods and what to try
- **Optimized start**: [Aikar's flags](https://mcflags.emc.gs), auto-restart after crashes, protection against crash loops
- **Shows how to connect** from this PC, your network and the internet, and offers to open the firewall port

## Requirements

- Linux (x86_64 or ARM, e.g. Raspberry Pi 4/5) with `bash` and `tar`
- `wget`, plus `jq` for mods/modpacks and `unzip` for modpacks. If one is missing, the script offers to install it (Arch, Debian/Ubuntu, Fedora, openSUSE; needs `sudo` once)
- Run it as your normal user. Root works, but is not recommended.

## Installing a server

### Guided setup

Run the script without options and choose from menus:

```
╭─ Minecraft Server Installer ─────────────────────────────────────────╮
│ Vanilla · Spigot · Forge · NeoForge · Fabric                         │
│ ● Server › Version › Setup › Install › Done                          │
╰──────────────────────────────────────────────────────────────────────╯

  ? Which server do you want?
     1  Vanilla  - the official Minecraft server
     2  Spigot   - supports plugins
     3  Forge    - supports mods
     4  NeoForge - supports mods, modern Forge fork (1.20.2+)
     5  Fabric   - supports mods, lightweight
     6  Modpack  - a whole modpack from Modrinth or CurseForge
    › Number [1]
```

The header shows where you are. Then you pick the version from a list and answer the setup questions:

```
  ? Do you accept the Minecraft EULA? [y/N]
  ? Install into a separate folder (fabric-1.21.4/)? [Y/n]
  ? How much RAM should the server use? (e.g. 4G or 512M) [8G]
  ? Restart the server automatically after a crash? [Y/n]
  ? Add admins? (players who may use all commands) [y/N]
  ? Change server settings? (port, max players, MOTD, game mode, difficulty, seed) [y/N]
  ? Add mods? (search Modrinth or load a list file) [y/N]
```

- **RAM**: the suggestion is half of your PC's memory (1G to 8G).
- **Admins**: names are checked with Mojang. A name that is not found (e.g. a typo) can be retyped.
- **Server settings** and **mods** are only asked for in detail if you answer yes. Spigot asks for plugins instead of mods; Vanilla has neither.

### Command line

| Option                 | What it does                                                              |
|------------------------|---------------------------------------------------------------------------|
| *(none)*               | Guided setup                                                              |
| `--vanilla <version>`  | Official Minecraft server                                                 |
| `--spigot <version>`   | Spigot server (plugins)                                                   |
| `--forge <version>`    | Forge server (mods), recommended Forge build                              |
| `--neoforge <version>` | NeoForge server (mods), newest stable build, Minecraft 1.20.2+            |
| `--fabric <version>`   | Fabric server (mods), newest stable loader, Minecraft 1.14+               |
| `--modpack [pack]`     | A modpack: Modrinth link or name, `.mrpack`/`.zip` file or download link. Without a pack: search |
| `--mods <list file>`   | Mods/plugins from a [list file](#list-files), together with a server type |
| `--list <type>`        | All versions of `vanilla`, `spigot`, `forge`, `neoforge` or `fabric`      |
| `--self-update`        | Updates the installer to the newest version from GitHub                    |
| `-h`, `--help`         | Help                                                                      |

```bash
./minecraft_server_install.sh --list fabric
./minecraft_server_install.sh --spigot 1.21.4
./minecraft_server_install.sh --fabric 1.21.4 --mods my-mods.txt
./minecraft_server_install.sh --modpack https://modrinth.com/modpack/skyblock-plus
```

The setup questions are asked either way.

## The server folder

Each server lives in its own folder (e.g. `fabric-1.21.4/`) with everything it needs:

| File                      | What it is for                                                          |
|---------------------------|-------------------------------------------------------------------------|
| `start.sh`                | Starts the server. Works from any folder                                |
| `update.sh`               | Updates the server, its mods or its modpack ([Updating](#updating))     |
| `backup.sh`               | Backs up the world ([Backups](#backups))                                |
| `worlds.sh`               | Switches, restores or creates worlds ([Worlds](#worlds))                 |
| `update-tools.sh`         | Gets the newest version of these tools ([Updating the installer](#updating-the-installer)) |
| `diagnose.sh`             | Explains the last crash ([When the server crashes](#when-the-server-crashes)) |
| `mods.sh`                 | Adds or removes mods/plugins (not for Vanilla)                          |
| `mods.txt` / `plugins.txt`| The list of installed mods, editable and reusable ([List files](#list-files)) |
| `java-<version>/`         | The server's own Java                                                   |

## Starting and connecting

At the end of the install you get a summary, how to connect, and the offer to start the server right away:

```
╭─ ✔ Fabric 1.21.4 installed ──────────────────────────────────────────╮
│ Folder         /home/you/fabric-1.21.4                               │
│ Java           21  ·  RAM 4G  ·  Auto-restart on                     │
│ Mods           5 (list in mods.txt)                                  │
│ Tools          start.sh  update.sh  backup.sh  worlds.sh  diagnose.sh  mods.sh │
╰──────────────────────────────────────────────────────────────────────╯

╭─ How to connect ─────────────────────────────────────────────────────╮
│ Minecraft → Multiplayer → Add Server                                 │
│ This PC        localhost                                             │
│ Same network   192.168.1.42                                          │
│ Internet       203.0.113.7                                           │
│                forward port 25565 (TCP) in your router first         │
╰──────────────────────────────────────────────────────────────────────╯
```

- To start it later: `./start.sh` in the server folder. Stop it with `stop` in its console or Ctrl+C.
- Your public IP is looked up at [ipify.org](https://www.ipify.org). If `ufw` or `firewalld` is active, the installer offers to open the port.
- RAM, auto-restart and Aikar's flags can be changed at the top of `start.sh`:

```bash
ram="4G"                # how much memory the server may use, e.g. 4G or 512M
auto_restart=true       # restart 10 seconds after a crash (Ctrl+C cancels)
optimized_flags=true    # Aikar's flags for smoother performance
```

## Mods and plugins

Forge, NeoForge and Fabric servers get **mods**, Spigot servers **plugins**, all from [Modrinth](https://modrinth.com). Answer yes to "Add mods?" during the setup, or run `./mods.sh` in the server folder later. The browser opens:

```
╭─ Mods · Fabric 1.21.4 ───────────────────────────────────────────────╮
│ Selected (2)  Lithium, Chunky                                        │
╰──────────────────────────────────────────────────────────────────────╯

  Search: perf                                              1-10 of 312

    [✔] Lithium                    150M  No-compromises game logic opt…
  ▸ [ ] FerriteCore                174M  Memory usage optimizations
    [ ] spark                       48M  A performance profiler for Mi…

  ↑↓ move  Space add/remove  / search  ←→ page  L list file  Esc clear search  Enter done
```

| Key            | In the browser                                                            |
|----------------|---------------------------------------------------------------------------|
| ↑ ↓            | Move                                                                      |
| Space          | Add or remove the mod                                                     |
| /              | Search (opens with your current search, to change it)                    |
| ← →            | Previous / next page                                                      |
| L              | Load a [list file](#list-files)                                           |
| Esc, Backspace | Clear the search. Esc without a search: done                              |
| Enter          | Done                                                                      |

In text fields (search, file names, links): **Esc** cancels, **Ctrl+U** clears, **Tab** completes file paths.

- Only mods that work on a server are shown, most popular first.
- Mods a chosen mod needs (e.g. Fabric API) are added automatically. Every download is checked against Modrinth's checksum.
- At the end you see which mods **players also need** in their own game (e.g. Create).

### When a mod is not available

Before anything is downloaded, every mod (and every mod it needs) is checked for your Minecraft version. If something is missing, you choose what to do:

```
╭─ 1 mod doesn't work with NeoForge 26.1 ──────────────────────────────╮
│ ✖ MezzConfig               no version for 26.1                       │
│   ↳ needed by Just Enough Items (JEI)                                │
╰──────────────────────────────────────────────────────────────────────╯
  ? What do you want to do?
     1  Use Minecraft 26.1.2 instead  (all your mods are available)
     2  Leave out Just Enough Items (JEI)
     3  Install MezzConfig for 26.1.2 anyway  (may not work)
     4  Go back to the mods browser
```

### List files

A list file names mods, one per line, as a Modrinth link, ID or name. `#` starts a comment:

```
# My survival server
lithium
https://modrinth.com/mod/ferrite-core
Chunky
Simple Voice Chat
```

Use it with `--mods my-mods.txt`, with **L** in the browser, or with `./mods.sh my-mods.txt`. The mods appear ticked in the browser, so you can check them first. Names take the best search match. Mods that don't exist, aren't available for your version or only work in the game are listed.

Every server keeps its mods in **`mods.txt`** (`plugins.txt` for Spigot) in this format, so you can copy it to set up another server with the same mods.

### Changing mods later

- **`./mods.sh`** opens the browser with the installed mods ticked. Untick to remove, tick to add, then restart the server.
- **Or by hand**: `start.sh` compares `mods.txt` with the `mods/` folder before every start and fills the gaps:

| You…                                          | On the next start                                              |
|-----------------------------------------------|----------------------------------------------------------------|
| add a line to `mods.txt`                      | the mod is downloaded, plus the mods it needs                  |
| put a jar from Modrinth into `mods/`          | it is recognized and added to `mods.txt`                       |
| put a jar that is not on Modrinth into `mods/`| it is left alone                                               |
| delete a jar but keep its line                | the mod is downloaded again                                    |
| delete a line but keep its jar                | the line is written back                                       |
| delete both                                   | the mod is gone                                                |

When nothing changed, this check takes no time and needs no internet. If Modrinth can't be reached, the server starts anyway.

## Modpacks

```bash
./minecraft_server_install.sh --modpack                                      # search Modrinth
./minecraft_server_install.sh --modpack https://modrinth.com/modpack/<name>  # a Modrinth pack
./minecraft_server_install.sh --modpack ~/Downloads/ServerFiles-1.0.zip      # a downloaded server pack
```

Or choose **Modpack** in the guided setup. The pack browser works like the mod browser: **Enter** installs the highlighted pack, **F** takes a file or download link. For Modrinth packs you then choose the pack version.

### CurseForge packs

CurseForge only lets apps read its site with a personal API key, so the installer can't search CurseForge. Instead:

1. **Paste the CurseForge page link**: the installer looks for the same pack on Modrinth and offers the matches.
2. **Or use the server pack**: on the pack's CurseForge page open *Files*, pick a version, download the **Server Pack** and give the installer the file (or its direct download link).

The normal player pack zip works too, but its mods can't be downloaded without CurseForge's API: the server gets the loader and configs, and the mods to download yourself are listed in `mods-to-download.txt`. The installer offers to use the server pack instead, and `update.sh` can switch to it later.

### How a pack is set up

The installer looks at what the pack contains:

- **Modrinth packs (`.mrpack`)**: every server mod is downloaded and checked, the configs copied, the exact loader version installed.
- **Server packs**: the files are copied and the installer sets up the exact loader build the pack was made for. It finds the build in the pack's `variables.txt`, start scripts (e.g. `NEOFORGE_VERSION=21.1.265`), installer, `libraries/` or `minecraftinstance.json`. If none of them names it, it is detected from the mods and you are asked for the build.
- **Packs that must start with their own script** (e.g. ServerStarter, which downloads the mods on the first start): the pack's script is used, with this folder's Java and the RAM from `start.sh`.

In every case the server gets the installer's tools, Java and auto-restart. The pack's Java settings and the server settings its start script would write (e.g. `allow-flight=true`, `max-tick-time`, the skyblock world type) are kept. The pack's own scripts stay in the folder; one called `start.sh` is renamed to `pack-start.sh`.

**Maps that come with the pack.** Some packs ship custom maps, often in `saves/` where only the game finds them; a server only loads its `world` folder. The installer finds every world the pack ships (any folder with a `level.dat`), shows each with its in-game name, and lets you choose one of them or a new world. A new world uses the pack's world type if it sets one (e.g. *Skyblock* from `skyblockbuilder:skyblock`), and the Setup screen shows that type. The chosen map is copied to `world/` and is yours from then on: pack updates never touch it. All of the pack's maps are also kept unchanged in `pack-maps/`, so you can start another world from one later with [`worlds.sh`](#worlds).

Players need the same pack version in their launcher (Modrinth App, Prism Launcher, CurseForge app). Extra mods on top of the pack can be added with `./mods.sh`.

## Updating

```bash
./update.sh
```

- **Servers**: choose a newer Minecraft version or build. Modded servers keep their Minecraft version by default, because mods are made for one version. Mods are updated to versions for the new Minecraft version; a mod that has none yet is moved to `mods-disabled/`, and you're asked first.
- **Modpacks**: choose a newer pack version (packs from a file ask for the new file or link). The pack's mods and configs are replaced.
- A world backup is offered first. Your world, `server.properties`, admins, your own files and the settings in `start.sh` are kept.
- The server must be stopped. Going back to an older Minecraft version is possible but warned about, because it can break the world.

`update.sh` also refreshes the server's tools. For servers made with an old version of the installer that have no `update.sh`, run the installer inside the server folder: it offers to add one.

### Updating the installer

New features arrive on GitHub; you don't have to download the script again:

```bash
./minecraft_server_install.sh --self-update   # the installer itself
./update-tools.sh                             # the tools in a server folder (update.sh, worlds.sh, mods.sh, ...)
```

Both download the newest version, check that it arrived whole, and replace the old files. The server, its world and its settings are not touched; `start.sh` and `backup.sh` are rewritten by the next `./update.sh`. Each screen also shows a note in its header when a newer version is out (looked up in a few seconds at the start; nothing is installed without you asking).

For contributors: raise `script_version` at the top of the script with every change pushed to GitHub. Copies only offer a version as an update when it is newer than their own, so a copy you changed locally is never "updated" back without asking.

## Worlds

```bash
./worlds.sh
```

Manages the server's worlds while the server is stopped. It lists:

- **Worlds**: every world folder in the server folder, with its size and when it was last played. The one the server plays is marked.
- **Maps from the modpack**: the maps the pack came with (`pack-maps/`).
- **Backups**: everything in `backups/`, with date, version and size.

Pick a number to act on an entry, or a letter:

| Choice              | What happens                                                                                                          |
|---------------------|-----------------------------------------------------------------------------------------------------------------------|
| A world             | Play it, or delete it                                                                                                 |
| A pack map          | Start a new world from a fresh copy of it (asks for a name)                                                           |
| A backup            | Restore it in place of the current world, or as a separate world (asks for a name); or delete it                      |
| `n`                 | Create a new world: offers a backup of the current one, asks for a name (Enter: `world-2`, ...) and a seed. The server generates it on its next start, with the pack's world type if it sets one |
| `b`                 | Back up the current world now                                                                                         |

Switching only changes `level-name` in `server.properties`; the other worlds stay as folders, so you can switch back any time. Before the current world is replaced, a backup is offered.

## Backups

```bash
./backup.sh
```

Packs the world (with Nether and End) into `backups/`, named with date and version, e.g. `2026-12-12_21-44-33_fabric-1.21.4.tar.gz`. The newest 3 are kept; change `keep=3` at the top of `backup.sh` for more. If the server is running, it warns you, because a backup while saving can be incomplete.

To restore one, use [`worlds.sh`](#worlds). By hand: stop the server, delete the world folders and run `tar -xzf backups/<file>` in the server folder.

## When the server crashes

After a crash, `start.sh` explains it before restarting. `./diagnose.sh` shows the same for the last crash at any time:

```
╭─ The server crashed (exit code 1) ───────────────────────────────────╮
│ ✖ My Extra Mod (myextra) requires Flywheel 1.0.0 or above            │
│ ✖ Currently, flywheel is not installed                               │
│ Suspect    My Extra Mod  · myextra-1.0.jar  · added with mods.sh     │
│ Changed    + myextra-1.0.jar                                         │
│            (mods added + or removed − since the last good start)     │
│ Report     crash-reports/crash-2026-12-12_22.10.03-server.txt        │
╰──────────────────────────────────────────────────────────────────────╯

  What you can try
    • You added My Extra Mod yourself: remove it with ./mods.sh and start again.
```

- **Recognized causes**: missing or wrong mod dependencies, duplicate mods, client-only mods, mixin errors, out of memory, a mod that needs a newer Java, port already in use, watchdog freezes, damaged world data, the EULA, Java itself crashing. Anything else: the crash report's description and first error.
- **Suspects** show where each mod came from: *from the pack*, *added with mods.sh* or *added by you*. In a modpack, mods you added yourself are the most likely cause.
- **Changed** lists the mods added or removed since the server last started successfully.
- **Crash loops**: after 3 crashes within 2 minutes of starting, auto-restart stops.

## Java versions

Each server gets its own Java ([Eclipse Temurin](https://adoptium.net)) in `java-<version>/`:

| Minecraft          | Java |
|--------------------|------|
| 1.16.5 and older   | 8    |
| 1.17 – 1.20.4      | 17   |
| 1.20.5 – 1.21.x    | 21   |
| 26.1 and newer     | 25   |

## Limitations

- Only full releases, no snapshots.
- Fabric needs Minecraft 1.14+, NeoForge 1.20.2+. If a version has no stable NeoForge yet, the newest beta is used (you're told).
- Old Spigot versions (e.g. 1.12) create their config files on the first start.
- CurseForge can't be searched (see [CurseForge packs](#curseforge-packs)). Quilt modpacks are not supported.
