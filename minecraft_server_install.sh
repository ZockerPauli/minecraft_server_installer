#!/bin/bash
# The version of this script. Raise it with every change pushed to GitHub, so copies elsewhere see the update
# (--self-update and update-tools.sh only offer a version as an update when it is newer).
script_version="2026.12.21"
url_self="https://raw.githubusercontent.com/ZockerPauli/minecraft_server_installer/main/minecraft_server_install.sh"
url_vanilla_manifest="https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
url_spigot_api="https://getbukkit.org/api/jars/spigot"
url_spigot_cdn="https://cdn.getbukkit.org/spigot"
url_forge_promos="https://files.minecraftforge.net/net/minecraftforge/forge/promotions_slim.json"
url_forge_maven="https://maven.minecraftforge.net/net/minecraftforge/forge"
url_neoforge_api="https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge"
url_neoforge_maven="https://maven.neoforged.net/releases/net/neoforged/neoforge"
url_fabric_meta="https://meta.fabricmc.net/v2/versions"
url_modrinth="https://api.modrinth.com/v2"
user_agent="minecraft_server_installer" # Modrinth asks API users to name their app
server_types="vanilla spigot forge neoforge fabric"
# Absolute path of this script, because it is copied into every server folder as update.sh and mods.sh.
script_path=$(readlink -f "${BASH_SOURCE[0]}")

# ---------------------------------------------------------------- output helpers

# Colors only when printing to a terminal, so logs and pipes stay clean. Green is the accent;
# green/yellow/red marks also mean done/warning/error.
if [[ -t 1 ]]; then
    bold=$'\e[1m' dim=$'\e[2m' red=$'\e[31m' green=$'\e[32m' yellow=$'\e[33m' accent=$'\e[32m' reset=$'\e[0m'
fi

# All output is indented by two spaces, under the header box of each screen.
step() {
    local text=$*
    [[ "$text" == *... ]] && text="${text%...}…"
    echo "  ${accent}●${reset} $text"
}
# section <title>: a heading inside a screen.
section() {
    echo "  ${accent}${bold}$*${reset}"
}
# Notes are also kept, so the last screen can repeat the ones from the install step.
note() {
    echo "  ${yellow}!${reset} $*"
    notes+=("$*")
}
error() {
    echo "  ${red}✖ $*${reset}" >&2
    exit 1
}

is_yes() {
    [[ "${1,,}" == y* ]]
}

# confirm <question> <y|n>: asks a yes/no question, Enter picks the default.
confirm() {
    local hint="[y/N]" reply
    [[ "$2" == y ]] && hint="[Y/n]"
    read -rp "  ${accent}?${reset} ${bold}$1${reset} ${dim}$hint${reset} " reply
    is_yes "${reply:-$2}"
}

# ask <question> <default>: prints the answer, Enter picks the default.
ask() {
    local reply
    read -rp "  ${accent}?${reset} ${bold}$1${reset} ${dim}[$2]${reset} " reply
    echo "${reply:-$2}"
}

# ask_valid <question> <default> <regex> <hint>: asks again until the answer matches the regex.
ask_valid() {
    local reply
    while true; do
        reply=$(ask "$1" "$2")
        [[ "$reply" =~ $3 ]] && { echo "$reply"; return; }
        echo "    ${yellow}$4${reset}" >&2
    done
}

# choose <question> <default number> <option>...: shows a numbered menu and prints the chosen number.
choose() {
    local question=$1 default=$2 reply i
    shift 2
    echo "  ${accent}?${reset} ${bold}$question${reset}" >&2
    for (( i = 1; i <= $#; i++ )); do
        printf '    %s%2d%s  %s\n' "$accent" "$i" "$reset" "${!i}" >&2
    done
    while true; do
        read -rp "    ${dim}›${reset} Number ${dim}[$default]${reset} " reply
        reply=${reply:-$default}
        if [[ "$reply" =~ ^[0-9]+$ ]] && (( reply >= 1 && reply <= $# )); then
            echo "$reply"
            return
        fi
        echo "    ${yellow}Please enter a number from 1 to $#.${reset}" >&2
    done
}

# read_line <label> [text] [paths]: a one-line text field, drawn on stderr, the answer printed on stdout.
# Enter accepts, Esc cancels (returns 1), Backspace deletes, Ctrl+U clears, and with a third argument
# Tab completes file paths.
read_line() {
    local label=$1 text=$2 paths=$3 key rest
    [[ -t 2 ]] && tput cnorm >&2
    while true; do
        printf '\r\e[K  %s %s' "$label" "$text" >&2
        if ! IFS= read -rsn1 key; then
            echo >&2
            return 1 # no more input
        fi
        case $key in
            '') break ;;
            $'\e')
                # Arrow keys and the like send Esc plus more characters: ignored. Esc alone cancels.
                if read -rsn1 -t 0.05 rest; then
                    read -rsn4 -t 0.02 rest
                    continue
                fi
                printf '\r\e[K' >&2
                return 1
                ;;
            $'\x7f'|$'\b') text=${text%?} ;;
            $'\x15') text= ;;
            $'\t') [[ -n "$paths" ]] && complete_path ;;
            *) [[ "$key" == [[:print:]] ]] && text+=$key ;;
        esac
    done
    echo >&2
    printf '%s' "$text"
}

# Completes $text (in read_line) to the longest file path all matches share, like Tab in the shell.
complete_path() {
    local matches=() prefix m
    mapfile -t matches < <(compgen -f -- "${text/#\~/$HOME}")
    (( ${#matches[@]} )) || return
    prefix=${matches[0]}
    for m in "${matches[@]}"; do
        while [[ "${m#"$prefix"}" == "$m" ]]; do
            prefix=${prefix%?}
        done
    done
    (( ${#matches[@]} == 1 )) && [[ -d "$prefix" ]] && prefix+=/
    text=$prefix
}

# ask_path <question>: asks for a file or a link (Tab completes paths). Returns 1 if cancelled with Esc.
ask_path() {
    local reply
    while true; do
        reply=$(read_line "${accent}?${reset} ${bold}$1${reset} ${dim}(Esc: back)${reset}" "" paths) || return 1
        [[ -n "$reply" ]] && break
    done
    printf '%s' "$reply"
}

# Prints the lines of stdin in columns.
print_columns() {
    local i=0 item
    while read -r item; do
        printf '  %-11s' "$item"
        (( ++i % 7 == 0 )) && echo
    done
    (( i % 7 != 0 )) && echo
    return 0
}

# ---------------------------------------------------------------- screens and boxes

# Width for boxes and lists: the terminal width, between 50 and 80 columns.
term_width() {
    local width
    width=$(tput cols 2>/dev/null)
    width=${width:-80}
    (( width > 80 )) && width=80
    (( width < 50 )) && width=50
    echo "$width"
}

strip_colors() {
    sed 's/\x1b\[[0-9;]*m//g' <<< "$1"
}

# repeat <text> <count>
repeat() {
    local spaces
    printf -v spaces '%*s' "$2" ''
    printf '%s' "${spaces// /$1}"
}

# fit <text> <width>: shortens plain text to the width, ending in "…".
fit() {
    if (( ${#1} > $2 )); then
        printf '%s…' "${1:0:$2-1}"
    else
        printf '%s' "$1"
    fi
}

# pad <text> <width>: plain text, shortened or filled up with spaces to exactly the width.
pad() {
    local text
    text=$(fit "$1" "$2")
    printf '%s%*s' "$text" $(( $2 - ${#text} )) ''
}

# box <title> <line>...: draws a rounded box across the screen; title and lines may contain colors.
# Lines that are too long lose their colors and are shortened.
box() {
    local title=" $1 " width line plain
    shift
    width=$(term_width)
    plain=$(strip_colors "$title")
    printf '%s╭─%s%s%s%s╮%s\n' "$dim" "$reset$accent$bold" "$title" "$reset$dim" "$(repeat ─ $(( width - 3 - ${#plain} )))" "$reset"
    for line in "$@"; do
        plain=$(strip_colors "$line")
        if (( ${#plain} > width - 4 )); then
            line=$(fit "$plain" $(( width - 4 )))
            plain=$line
        fi
        printf '%s│%s %s%*s %s│%s\n' "$dim" "$reset" "$line" $(( width - 4 - ${#plain} )) '' "$dim" "$reset"
    done
    printf '%s╰%s╯%s\n' "$dim" "$(repeat ─ $(( width - 2 )))" "$reset"
}

clear_screen() {
    [[ -t 1 ]] && printf '\e[H\e[2J'
}

# show_screen <current step>: clears the terminal and shows a header with the steps and where you are.
show_screen() {
    local steps=() s crumbs= subtitle
    case $mode in
        update) steps=(Version Update Done) ;;
        mods) steps=("$content_title" Done) ;;
        worlds) steps=(Worlds) ;;
        *)
            if [[ "$type" == modpack || -n "$pack_kind" ]]; then
                steps=(Server Modpack Setup)
            else
                steps=(Server Version Setup)
            fi
            [[ -n "$type" && "$type" != vanilla && "$type" != modpack && -z "$pack_kind" ]] && steps+=("$content_title")
            steps+=(Install Done)
            ;;
    esac
    for s in "${steps[@]}"; do
        [[ -n "$crumbs" ]] && crumbs+=" ${dim}›${reset} "
        if [[ "$s" == "$1" ]]; then
            crumbs+="${accent}${bold}● $s${reset}"
        else
            crumbs+="${dim}$s${reset}"
        fi
    done
    case $mode in
        update) subtitle="Updating ${bold}$name ${old_version:+$old_version → }${version:-…}${reset}" ;;
        mods) subtitle="$content_title for ${bold}$name $version${reset} ${dim}in $(fit "$PWD" 30)${reset}" ;;
        worlds) subtitle="Worlds of ${bold}${pack_title:-${name:-the server}}${pack_title:+ $pack_version_name}${reset} ${dim}in $(fit "$PWD" 40)${reset}" ;;
        *) subtitle=${type:+${bold}$name ${version:-}${reset}} ;;
    esac
    [[ -n "$pack_kind" && "$mode" != mods && "$mode" != worlds ]] && subtitle="${mode:+Updating }${bold}$pack_title${pack_version_name:+ $pack_version_name}${reset} ${dim}· $name $version${reset}"
    [[ "$type" == modpack && -z "$pack_kind" ]] && subtitle="${bold}Modpack${reset} ${dim}from Modrinth, a file or a download link${reset}"
    local extra=()
    if [[ -n "$newer_version" ]]; then
        if [[ -n "$mode" ]]; then
            extra+=("${yellow}!${reset} Installer $newer_version is out: run ${bold}./update-tools.sh${reset} to get it")
        else
            extra+=("${yellow}!${reset} Installer $newer_version is out: run ${bold}./$(basename "$0") --self-update${reset}")
        fi
    fi
    clear_screen
    box "Minecraft Server Installer" "${subtitle:-${dim}Vanilla · Spigot · Forge · NeoForge · Fabric${reset}}" "$crumbs" "${extra[@]}"
    echo
}

show_help() {
    cat <<EOF
Usage: $(basename "$0") [option] [version] [--mods <list file>]

Installs a Minecraft server into the current directory (or a new folder). Version $script_version.
It asks a few questions (EULA, folder, RAM, ...) and brings its own Java.
No root/sudo needed. Run it without options for a guided setup.

Options:
  (none)                 Guided setup: choose the server type and version from a menu
  --vanilla <version>    Install the official Minecraft server
  --spigot <version>     Install a Spigot server (plugins)
  --forge <version>      Install a Forge server (mods)
  --neoforge <version>   Install a NeoForge server (mods, 1.20.2 and newer)
  --fabric <version>     Install a Fabric server (mods, lightweight)
  --modpack [pack]       Install a modpack: Modrinth link or name, .mrpack/.zip file or download link
                         (CurseForge: the server pack file or its download link). Without a pack: search
  --mods <list file>     Pre-select mods/plugins from a list file (Modrinth links, IDs or names)
  --list <type>          Show all versions of a server type (vanilla, spigot, forge, neoforge, fabric)
  --self-update          Update this installer to the newest version from GitHub
  -h, --help             Show this help menu

In every server folder: ./start.sh, ./update.sh, ./backup.sh, ./worlds.sh (switch, restore or
create worlds), ./diagnose.sh (explains crashes), ./mods.sh (mods/plugins) and ./update-tools.sh
(gets the newest version of these tools).

Examples:
  ./$(basename "$0")
  ./$(basename "$0") --list fabric
  ./$(basename "$0") --spigot 1.21.4
  ./$(basename "$0") --fabric 1.21.4 --mods my-mods.txt
  ./$(basename "$0") --modpack https://modrinth.com/modpack/skyblock-plus
  ./$(basename "$0") --modpack ~/Downloads/ServerFiles-1.0.zip
EOF
}

# Prints the display name of a server type.
pretty() {
    [[ "$1" == neoforge ]] && echo NeoForge || echo "${1^}"
}

# ---------------------------------------------------------------- arguments

# This script is copied into every server folder as update.sh and mods.sh: under those names it works on its own folder.
case "$(basename "$0")" in
    update.sh)
        if [[ "$1" == -h || "$1" == --help ]]; then
            echo "Usage: ./update.sh"
            echo
            echo "Updates the Minecraft server in this folder to a newer build or Minecraft version."
            echo "The world, settings, admins, plugins and mods are kept (mods/plugins from Modrinth are"
            echo "updated too), and a backup is offered first."
            exit 0
        fi
        [[ -z "$1" ]] || error "update.sh has no options, just run ./update.sh"
        mode=update
        ;;
    diagnose.sh)
        if [[ "$1" == -h || "$1" == --help ]]; then
            echo "Usage: ./diagnose.sh"
            echo
            echo "Explains the last crash of the server in this folder: the reason, the suspected mods (and where"
            echo "they came from), what changed since the last good start, and what you can try."
            echo "start.sh runs it by itself after every crash."
            exit 0
        fi
        mode=diagnose
        ;;
    update-tools.sh)
        if [[ "$1" == -h || "$1" == --help ]]; then
            echo "Usage: ./update-tools.sh"
            echo
            echo "Gets the newest version of the installer from GitHub and puts it into this server folder as"
            echo "update.sh, worlds.sh, diagnose.sh, mods.sh and update-tools.sh. The server itself is not changed;"
            echo "start.sh and backup.sh are rewritten by the next ./update.sh."
            exit 0
        fi
        [[ -z "$1" ]] || error "update-tools.sh has no options, just run ./update-tools.sh"
        mode=tools
        ;;
    worlds.sh)
        if [[ "$1" == -h || "$1" == --help ]]; then
            echo "Usage: ./worlds.sh"
            echo
            echo "Shows the worlds of the server in this folder: the world folders, the maps that came with"
            echo "the modpack and the backups. Switch to another world, restore a backup (in place of the"
            echo "current world or as a separate one), or create a new world."
            exit 0
        fi
        [[ -z "$1" ]] || error "worlds.sh has no options, just run ./worlds.sh"
        mode=worlds
        ;;
    mods.sh)
        if [[ "$1" == -h || "$1" == --help ]]; then
            echo "Usage: ./mods.sh [list file]"
            echo
            echo "Opens the mod/plugin browser for the server in this folder: search Modrinth, add or"
            echo "remove mods/plugins, or load a list file (Modrinth links, IDs or names, one per line)."
            echo
            echo "./mods.sh --sync  installs what you added to mods.txt or the mods folder yourself"
            echo "                  (start.sh runs this before every start)"
            exit 0
        fi
        mode=mods
        mods_file=$1
        if [[ "$1" == --sync ]]; then
            mode=sync
            mods_file=
        fi
        ;;
esac

# --mods <file> can stand anywhere; the other arguments are checked below.
if [[ -z "$mode" ]]; then
    args=()
    while (( $# )); do
        if [[ "$1" == --mods ]]; then
            [[ -n "$2" ]] || error "Please name a list file: --mods <list file>"
            mods_file=$2
            shift 2
        else
            args+=("$1")
            shift
        fi
    done
    set -- "${args[@]}"
fi
if [[ -n "$mods_file" ]]; then
    [[ -f "$mods_file" ]] || error "The list file $mods_file does not exist."
    mods_file=$(readlink -f "$mods_file")
fi

# Check the arguments first, so --help and typos work without any downloads.
[[ -n "$mode" ]] || case "$1" in
    -h|--help)
        show_help
        exit 0
        ;;
    "")
        ;; # guided setup
    --self-update)
        mode=self
        ;;
    --list)
        [[ " $server_types " == *" $2 "* ]] || error "Please name a server type: $(basename "$0") --list <vanilla|spigot|forge|neoforge|fabric>"
        ;;
    --modpack)
        type=modpack
        pack_source=$2
        [[ -n "$mods_file" ]] && error "--mods cannot be combined with --modpack. Add extra mods later with ./mods.sh"
        ;;
    --vanilla|--spigot|--forge|--neoforge|--fabric)
        type="${1#--}"
        version="$2"
        [[ -n "$version" ]] || error "You need to specify your preferred version of minecraft, e.g. $1 1.21.4 (see: $(basename "$0") --list $type)"
        [[ "$type" == vanilla && -n "$mods_file" ]] && error "Vanilla servers cannot use mods or plugins."
        ;;
    *)
        error "Unknown argument: $1 ${reset}${dim}(see: $(basename "$0") --help)"
        ;;
esac

# ---------------------------------------------------------------- updating the installer itself

# version_of <file>: the script_version of a copy of this script.
version_of() {
    sed -n 's/^script_version="\([^"]*\)".*/\1/p' "$1" | head -1
}

# is_newer <a> <b>: true if version a is newer than version b.
is_newer() {
    [[ "$1" != "$2" && "$(printf '%s\n' "$1" "$2" | sort -V | tail -1)" == "$1" ]]
}

# fetch_self <file> [timeout]: downloads the newest installer from GitHub and checks that it arrived whole.
fetch_self() {
    wget -q -T "${2:-20}" -t 1 -U "$user_agent" -O "$1" "$url_self" || return 1
    [[ "$(head -1 "$1")" == '#!/bin/bash' && -n "$(version_of "$1")" ]] && bash -n "$1" 2> /dev/null
}

# A quick look whether GitHub has a newer installer: sets newer_version, shown in the header of every screen.
check_self_update() {
    local tmp
    tmp=$(mktemp) || return
    if fetch_self "$tmp" 3 && is_newer "$(version_of "$tmp")" "$script_version"; then
        newer_version=$(version_of "$tmp")
    fi
    rm -f "$tmp"
    return 0
}

# install_copy <source> <target>: puts a copy in place of target without writing into the old file, so a copy
# that is running right now (bash reads its script while it runs) keeps working until it ends.
install_copy() {
    cp "$1" "$2.new" && chmod +x "$2.new" && mv -f "$2.new" "$2"
}

# --self-update: updates this installer. update-tools.sh: updates the tools in its server folder.
self_update() {
    local dir new remote tool tools=()
    if [[ "$mode" == tools ]]; then
        cd "$(dirname "$0")" || exit 1
        [[ -f start.sh ]] || error "There is no server in $PWD (start.sh is missing)."
        read_server_info
        dir=$PWD
    else
        dir=$(dirname "$script_path")
    fi
    [[ -w "$dir" ]] || error "You have no permission to change files in $dir."
    new=$(mktemp "$dir/.installer.XXXXXX") || error "Could not create a file in $dir."
    step "Downloading the newest installer from GitHub..."
    if ! fetch_self "$new"; then
        rm -f "$new"
        error "The newest installer could not be downloaded, please check your internet connection."
    fi
    remote=$(version_of "$new")
    if cmp -s "$new" "$script_path"; then
        rm -f "$new"
        echo "  ${green}✔${reset} This is already the newest version ($script_version)."
        exit 0
    fi
    if ! is_newer "$remote" "$script_version"; then
        note "This copy (version $script_version) is not older than the one on GitHub ($remote), but it is different, e.g. changed by hand."
        if ! confirm "Replace it with the one from GitHub anyway?" n; then
            rm -f "$new"
            exit 0
        fi
    fi
    if [[ "$mode" == tools ]]; then
        tools=(update.sh diagnose.sh worlds.sh update-tools.sh)
        [[ -f mods.sh || ( -n "$type" && "$type" != vanilla ) ]] && tools+=(mods.sh)
        for tool in "${tools[@]}"; do
            install_copy "$new" "$tool" || { rm -f "$new"; error "$tool could not be replaced."; }
        done
    else
        install_copy "$new" "$script_path" || { rm -f "$new"; error "The installer could not be replaced."; }
    fi
    rm -f "$new"
    echo "  ${green}✔${reset} Updated from version $script_version to ${bold}$remote${reset}."
    if [[ "$mode" == tools ]]; then
        echo "  ${dim}Updated: ${tools[*]}. start.sh and backup.sh are rewritten by the next ./update.sh.${reset}"
    else
        echo "  ${dim}The tools in existing server folders update with ./update-tools.sh there.${reset}"
    fi
    exit 0
}

# ---------------------------------------------------------------- tools (wget, jq)

# install_package <name>: installs a package with the system's package manager (needs sudo).
install_package() {
    local sudo=sudo
    [[ $EUID -eq 0 ]] && sudo=
    if command -v pacman > /dev/null; then
        $sudo pacman -S --needed --noconfirm "$1"
    elif command -v apt-get > /dev/null; then
        $sudo apt-get update && $sudo apt-get install -y "$1"
    elif command -v dnf > /dev/null; then
        $sudo dnf install -y "$1"
    elif command -v zypper > /dev/null; then
        $sudo zypper install -y "$1"
    else
        note "No supported package manager found (pacman, apt, dnf, zypper)."
        return 1
    fi
}

if ! command -v wget > /dev/null; then
    note "wget is not installed, but it is needed to download the server."
    confirm "Install wget now? (uses sudo)" y && install_package wget && command -v wget > /dev/null && echo \
        || error "Please install wget yourself and run the script again."
fi

# Mods and plugins need jq to read Modrinth's answers; it is only installed when someone wants them.
# ensure_tool <command> <what needs it>: offers to install a missing tool. Returns 1 if it stays missing.
ensure_tool() {
    command -v "$1" > /dev/null && return
    note "$2 needs the small tool $1, which is not installed."
    confirm "Install $1 now? (uses sudo)" y && install_package "$1" && command -v "$1" > /dev/null && return
    note "Without $1, $2 does not work."
    return 1
}
ensure_jq() { ensure_tool jq "Adding $content"; }

# Progress bars for big downloads, if this wget supports them.
progress=$(wget --help 2>&1 | grep -q -- --show-progress && echo --show-progress)

# ---------------------------------------------------------------- version lists

# Fetches JSON without whitespace, so it can be searched with grep regardless of formatting.
fetch_json() {
    wget -qO- "$1" | tr -d ' \t\r\n'
}

# versions_<type>: print all release versions, newest first, one per line.
versions_vanilla() {
    fetch_json "$url_vanilla_manifest" | grep -o '"id":"[^"]*","type":"release"' | cut -d'"' -f4
}

versions_spigot() {
    fetch_json "$url_spigot_api" | grep -o '"version":"[^"]*"' | cut -d'"' -f4
}

versions_forge() {
    fetch_json "$url_forge_promos" | grep -o '"[^"]*-\(latest\|recommended\)"' | cut -d'"' -f2 | sed 's/-[a-z]*$//' | sort -urV
}

# Prints "<minecraft version> <neoforge build>" for every NeoForge build, oldest first.
# Build 21.1.77 belongs to Minecraft 1.21.1, 21.0.5 to 1.21, and 26.1.1.3 to 26.1.1.
neoforge_builds() {
    # Only normal and -beta builds; alpha/snapshot test builds are skipped.
    fetch_json "$url_neoforge_api" | grep -o '"[0-9][^"]*"' | tr -d '"' | grep -E '^[0-9.]+(-beta)?$' | awk -F'[.-]' '
        $1 >= 26 { print $1 "." $2 ($3 != 0 ? "." $3 : "") " " $0; next }
        $1 >= 20 { print "1." $1 ($2 != 0 ? "." $2 : "") " " $0 }'
}

versions_neoforge() {
    neoforge_builds | cut -d' ' -f1 | tac | awk '!seen[$0]++'
}

versions_fabric() {
    fetch_json "$url_fabric_meta/game" | grep -o '"version":"[^"]*","stable":true' | cut -d'"' -f4
}

if [[ "$1" == "--list" ]]; then
    list=$("versions_$2") || error "Could not load the $(pretty "$2") versions, please check your internet connection."
    section "Available $(pretty "$2") versions ${dim}(newest first)${reset}"
    echo
    print_columns <<< "$list"
    echo
    echo "  ${dim}Install one with:${reset} $(basename "$0") --$2 <version>"
    exit 0
fi

if [[ $EUID -eq 0 ]]; then
    note "You are running this as root. The server does not need root, and running it as root is a security risk."
    confirm "Continue anyway?" n || exit 1
fi

# ---------------------------------------------------------------- choosing the server

# Reads type and version of an installed server from its .server-info file (written by this script).
read_server_info() {
    [[ -f .server-info ]] || return
    type=$(sed -n 's/^type=//p' .server-info)
    old_version=$(sed -n 's/^version=//p' .server-info)
    [[ " $server_types " == *" $type "* ]] || type=
    local key
    for key in pack_title pack_project pack_version_id pack_version_name pack_kind pack_script; do
        printf -v "$key" '%s' "$(sed -n "s/^$key=//p" .server-info)"
    done
}

# Picks the server type and version (from the options, or with menus) and checks that the version exists.
choose_server() {
    local question default_version
    # Started inside an existing server folder: point to update.sh, or add one to servers from older versions of this script.
    if [[ -z "$mode" && -z "$type" && -f start.sh ]]; then
        if [[ -f update.sh ]]; then
            note "This folder already contains a server. To update it, run ${bold}./update.sh${reset} instead."
            echo
        elif confirm "This folder contains a server without update.sh. Add update.sh to it?" y; then
            cp "$script_path" update.sh && chmod +x update.sh || error "update.sh could not be created."
            echo "  ${green}✔${reset} Added update.sh. Run ${bold}./update.sh${reset} to update the server."
            exit 0
        fi
    fi

    if [[ "$mode" == update ]]; then
        cd "$(dirname "$0")" || exit 1
        [[ -f start.sh ]] || error "There is no server in $PWD (start.sh is missing)."
        read_server_info
        if [[ -n "$pack_title" ]]; then
            choose_modpack
            return
        fi
    fi

    if [[ -z "$type" ]]; then
        show_screen Server
        question="Which server do you want?"
        if [[ "$mode" == update ]]; then
            note "This server was installed with an older version of this script, so please tell me what it is."
            question="Which server type is in this folder?"
        fi
        case $(choose "$question" 1 \
            "Vanilla  ${dim}- the official Minecraft server${reset}" \
            "Spigot   ${dim}- supports plugins${reset}" \
            "Forge    ${dim}- supports mods${reset}" \
            "NeoForge ${dim}- supports mods, modern Forge fork (1.20.2+)${reset}" \
            "Fabric   ${dim}- supports mods, lightweight${reset}" \
            "Modpack  ${dim}- a whole modpack from Modrinth or CurseForge${reset}") in
            1) type=vanilla ;;
            2) type=spigot ;;
            3) type=forge ;;
            4) type=neoforge ;;
            5) type=fabric ;;
            6) type=modpack ;;
        esac
    fi
    if [[ "$type" == modpack ]]; then
        choose_modpack
        return
    fi
    name=$(pretty "$type")
    [[ "$type" == spigot ]] && content_title=Plugins || content_title=Mods
    if [[ "$type" == vanilla && -n "$mods_file" ]]; then
        note "Vanilla servers cannot use mods or plugins, so the list file is ignored."
        mods_file=
    fi
    # Servers from older versions of this script have no .server-info, but start.sh names the jar, e.g. spigot-1.12.2.jar.
    if [[ "$mode" == update && -z "$old_version" ]]; then
        old_version=$(sed -n "s/.*-jar $type-\([^ ]*\)\.jar.*/\1/p" start.sh | head -1)
    fi

    [[ -z "$version" ]] && show_screen Version
    step "Loading $name versions..."
    versions=$("versions_$type") || error "Could not load the $name versions, please check your internet connection."

    if [[ -z "$version" ]]; then
        default_version=$(head -1 <<< "$versions")
        # Mods only work with the Minecraft version they were made for, so modded servers keep their version by default.
        if [[ "$mode" == update && -n "$old_version" && ("$type" == *forge || "$type" == fabric) ]]; then
            default_version=$old_version
        fi
        echo
        print_columns <<< "$versions"
        echo
        if [[ "$mode" == update && -n "$old_version" ]]; then
            echo -n "  Currently installed: ${bold}$old_version${reset}"
            [[ "$type" != vanilla ]] && echo -n " ${dim}(choose it again to get the newest $name build for it)${reset}"
            echo
        fi
        while true; do
            version=$(ask "Which version?" "$default_version")
            grep -qxF "$version" <<< "$versions" && break
            echo "  $version is not in the list above." >&2
        done
    elif ! grep -qxF "$version" <<< "$versions"; then
        error "Version $version is not available for $name. See all versions with: $(basename "$0") --list $type"
    fi

    dir="$type-$version"
    file_name="$dir.jar"

    if [[ "$mode" == update && -n "$old_version" && "$version" != "$old_version" ]]; then
        if [[ "$(printf '%s\n' "$old_version" "$version" | sort -V | tail -1)" == "$old_version" ]]; then
            note "$version is older than $old_version. Going back to an older version can break or reset your world."
            confirm "Downgrade anyway?" n || exit 1
        else
            note "Your plugins/mods might need new versions for Minecraft $version."
        fi
    fi
}

# ---------------------------------------------------------------- setup questions

# Half of the machine's memory, between 1G and 8G.
suggested_ram() {
    local gb
    gb=$(awk '/MemTotal/ { print int($2 / 1024 / 1024 / 2) }' /proc/meminfo)
    (( gb < 1 )) && gb=1
    (( gb > 8 )) && gb=8
    echo "${gb}G"
}

ask_settings() {
    local gamemode difficulty seed
    while true; do
        port=$(ask_valid "Port" 25565 '^[1-9][0-9]*$' "Please enter a number, e.g. 25565")
        (( port <= 65535 )) && break
        echo "  The port must be between 1 and 65535." >&2
    done
    max_players=$(ask_valid "Max players" 20 '^[1-9][0-9]*$' "Please enter a number, e.g. 20")
    motd=$(ask "Server name shown in the server list (MOTD)" "A Minecraft Server")
    gamemode=$(choose "Game mode" 1 Survival Creative Adventure Spectator)
    difficulty=$(choose "Difficulty" 2 Peaceful Easy Normal Hard)
    seed=$(ask "World seed" "random")
    # Numbers work in server.properties of every Minecraft version, names only in newer ones.
    settings=(
        "server-port=$port"
        "max-players=$max_players"
        "motd=$motd"
        "gamemode=$(( gamemode - 1 ))"
        "difficulty=$(( difficulty - 1 ))"
    )
    [[ "$seed" != random ]] && settings+=("level-seed=$seed")
}

# add_admin <name>: looks the player up at Mojang and adds "<uuid> <name>" to $admins.
add_admin() {
    local profile id real_name
    if [[ ! "$1" =~ ^[A-Za-z0-9_]{3,16}$ ]]; then
        note "\"$1\" is not a valid Minecraft name (3-16 letters, numbers or _)."
        return 1
    fi
    profile=$(fetch_json "https://api.mojang.com/users/profiles/minecraft/$1")
    id=$(grep -o '"id":"[0-9a-f]*"' <<< "$profile" | cut -d'"' -f4)
    real_name=$(grep -o '"name":"[^"]*"' <<< "$profile" | cut -d'"' -f4)
    if (( ${#id} != 32 )); then
        note "There is no Minecraft player called \"$1\"."
        return 1
    fi
    if [[ " ${admins[*]#* } " == *" $real_name "* ]]; then
        echo "  $real_name is already an admin."
    else
        admins+=("${id:0:8}-${id:8:4}-${id:12:4}-${id:16:4}-${id:20} $real_name")
        echo "  ${green}✔${reset} $real_name"
    fi
}

# add_admin_or_retype <name>: like add_admin, but lets you correct a name that was not found.
add_admin_or_retype() {
    local name=$1
    until add_admin "$name"; do
        read -rp "${accent}?${reset} ${bold}Retype the name${reset} ${dim}(or press Enter to skip it)${reset} " name
        [[ -n "$name" ]] || return
    done
}

# Asks for admin names and fills $admins; wrong names can be retyped and more admins added.
ask_admins() {
    local names name
    read -rp "${accent}?${reset} ${bold}Minecraft names of the admins${reset} ${dim}(separated by spaces)${reset} " names
    for name in ${names//,/ }; do
        add_admin_or_retype "$name"
    done
    while confirm "Add another admin?" n; do
        read -rp "${accent}?${reset} ${bold}Minecraft name${reset} " name
        [[ -n "$name" ]] && add_admin_or_retype "$name"
    done
}

# Asks all questions up front, so the rest of the install runs without waiting for input.
ask_questions() {
    show_screen Setup
    echo "  ${dim}The Minecraft EULA:${reset} ${accent}https://aka.ms/MinecraftEULA${reset}"
    confirm "Do you accept the Minecraft EULA?" n || error "You need to accept the Minecraft EULA to host a Minecraft server."

    confirm "Install into a separate folder ($dir/)?" y && separate_folder=1

    ram=$(ask_valid "How much RAM should the server use? (e.g. 4G or 512M)" "$(suggested_ram)" \
        '^[1-9][0-9]*[MmGg]?$' "Please enter a number followed by G or M, e.g. 4G")
    ram=${ram^^}
    [[ "$ram" == *[MG] ]] || ram+=G

    auto_restart=false
    confirm "Restart the server automatically after a crash?" y && auto_restart=true

    admins=()
    if confirm "Add admins? ${dim}(players who may use all commands)${reset}" n; then
        ask_admins
    fi

    # A new server from a pack with its own maps or world type: what world to start with.
    chosen_map=
    if [[ -n "$pack_kind" ]] && (( ${#pack_maps[@]} )) || [[ -n "$pack_level_type" ]]; then
        echo
        choose_map
        echo
    fi

    settings=()
    if confirm "Change server settings? ${dim}(port, max players, MOTD, game mode, difficulty, seed)${reset}" n; then
        ask_settings
    fi

    if [[ "$type" != vanilla && -z "$pack_kind" ]]; then
        content_setup
        if [[ -n "$mods_file" ]] || confirm "Add ${content}? ${dim}(search Modrinth or load a list file)${reset}" n; then
            if ensure_jq; then
                [[ -n "$mods_file" ]] && load_list "$mods_file"
                mod_browser
                resolve_content install
            fi
        fi
    fi

    # Created only now, because resolve_content may have switched to another Minecraft version.
    [[ -n "$pack_kind" ]] || dir="$type-$version"
    file_name="$type-$version.jar"
    if [[ -n "$separate_folder" ]]; then
        mkdir -p "$dir"
        cd "$dir" || exit 1
    fi
    echo "eula=true" > eula.txt
}

# True if a Java process of this user runs in the current folder (the server).
server_running() {
    local pid here
    here=$(pwd -P)
    for pid in $(pgrep -u "$(id -u)" java 2>/dev/null); do
        [[ "$(readlink "/proc/$pid/cwd")" == "$here" ]] && return 0
    done
    return 1
}

# Update instead of a new install: keeps the settings from start.sh and offers a backup first.
prepare_update() {
    local level
    show_screen Update
    server_running && error "The server is running. Please stop it first (type \"stop\" in its console)."

    ram=$(sed -n 's/^ram="\([^"]*\)".*/\1/p' start.sh)
    [[ -n "$ram" ]] || ram=$(sed -n 's/^max_ram="\([^"]*\)".*/\1/p' start.sh) # start.sh from older versions of this script
    ram=${ram:-$(suggested_ram)}
    auto_restart=$(sed -n 's/^auto_restart=//p' start.sh)
    [[ "$auto_restart" == true ]] || auto_restart=false
    optimized_flags=$(sed -n 's/^optimized_flags=//p' start.sh)
    [[ "$optimized_flags" == false ]] || optimized_flags=true
    old_java_dir=$(sed -n 's|.*\./\(java-[0-9]*\)/bin/java.*|\1|p' start.sh | head -1)
    settings=()
    admins=()

    # Mods/plugins from Modrinth are updated to versions for the new Minecraft version.
    if [[ "$type" != vanilla && -f .mods ]]; then
        content_setup
        if ensure_jq; then
            load_records
            resolve_content update
        else
            skip_content=1
        fi
    fi

    # .server-info names the backup; servers from older versions of this script do not have one yet.
    [[ -f .server-info || -z "$old_version" ]] || printf 'type=%s\nversion=%s\n' "$type" "$old_version" > .server-info
    generate_backup_file
    level=$(sed -n 's/^level-name=//p' server.properties 2>/dev/null)
    if [[ -d "${level:-world}" ]] && confirm "Back up the world before updating? ${dim}(recommended)${reset}" y; then
        ./backup.sh || confirm "The backup did not work. Update anyway?" n || exit 1
    fi
    echo
}

# ---------------------------------------------------------------- mods and plugins (Modrinth)

page_size=10
declare -A m_slug m_title m_client m_downloads m_desc # project info by Modrinth project id
declare -A is_selected installed_file installed_version
declare -A forced_version check_needed_by check_seen # see check_content and resolve_content
selected=() # chosen project ids, in order

modrinth() {
    wget -qO- -U "$user_agent" "$url_modrinth/$1"
}

# URL-encodes text.
uri() {
    jq -rn --arg text "$1" '$text | @uri'
}

# Sets what this server type uses: mods (Forge, NeoForge, Fabric) or plugins (Spigot), and the Modrinth filters for it.
content_setup() {
    if [[ "$type" == spigot ]]; then
        content=plugins content_title=Plugins
        loaders='["spigot","bukkit"]'
        facets="[[\"categories:spigot\",\"categories:bukkit\"],[\"versions:$version\"],[\"project_type:plugin\"]]"
    else
        content=mods content_title=Mods
        loaders="[\"$type\"]"
        # Only mods that work on a server; client-only mods are useless there.
        facets="[[\"categories:$type\"],[\"versions:$version\"],[\"project_type:mod\"],[\"server_side:required\",\"server_side:optional\"]]"
    fi
}

# remember_projects <JSON array of search hits or projects>: stores their info and puts their ids into $last_ids.
remember_projects() {
    local id slug title downloads client desc
    last_ids=()
    while IFS=$'\t' read -r id slug title downloads client desc; do
        m_slug[$id]=$slug m_title[$id]=$title m_downloads[$id]=$downloads m_client[$id]=$client m_desc[$id]=$desc
        last_ids+=("$id")
    done < <(jq -r '.[] | [(.project_id // .id), .slug, .title, (.downloads | tostring),
        (.client_side // "unknown"), ((.description // "") | gsub("[\\t\\r\\n]"; " ") | if . == "" then "-" else . end)] | @tsv' <<< "$1")
}

# search_content <query> <offset>: fills $results with one page of matching project ids and sets $total_hits.
search_content() {
    local json index=relevance
    [[ -z "$1" ]] && index=downloads # no search yet: most popular first
    json=$(modrinth "search?query=$(uri "$1")&index=$index&limit=$page_size&offset=$2&facets=$(uri "$facets")") || return 1
    total_hits=$(jq -r '.total_hits' <<< "$json")
    remember_projects "$(jq -c '.hits' <<< "$json")"
    results=("${last_ids[@]}")
}

select_id() {
    [[ -n "${is_selected[$1]}" ]] && return
    is_selected[$1]=1
    selected+=("$1")
}

toggle_id() {
    local id kept=()
    if [[ -z "${is_selected[$1]}" ]]; then
        select_id "$1"
        message="${green}Added${reset} ${m_title[$1]}"
        return
    fi
    unset "is_selected[$1]"
    for id in "${selected[@]}"; do
        [[ "$id" != "$1" ]] && kept+=("$id")
    done
    selected=("${kept[@]}")
    message="${yellow}Removed${reset} ${m_title[$1]}"
}

# add_entry <line of a list file>: finds the mod/plugin on Modrinth and selects it.
# Returns 1 if it was not found, 2 if it exists but not for this server type and version, 3 if it only works in the game (client-only).
add_entry() {
    local entry=$1 slug json
    if [[ "$entry" =~ modrinth\.com/[a-z]+/([A-Za-z0-9._-]+) ]]; then
        slug=${BASH_REMATCH[1]}
    elif [[ "$entry" =~ ^[A-Za-z0-9._-]+$ ]]; then
        slug=${entry,,}
    fi
    if [[ -n "$slug" ]] && json=$(modrinth "project/$slug") && [[ -n "$json" ]]; then
        jq -e --arg version "$version" --argjson loaders "$loaders" \
            '(.game_versions | index($version)) != null and any(.loaders[]; . as $loader | $loaders | index($loader) != null)' \
            <<< "$json" > /dev/null || return 2
        [[ "$content" == mods && "$(jq -r '.server_side' <<< "$json")" == unsupported ]] && return 3
        remember_projects "[$json]"
    elif [[ "$entry" == *modrinth.com* ]]; then
        return 1
    else
        # A name: take the best search match. It shows up in the browser, so a wrong match can be removed there.
        json=$(modrinth "search?query=$(uri "$entry")&limit=1&facets=$(uri "$facets")") || return 1
        remember_projects "$(jq -c '.hits' <<< "$json")"
    fi
    (( ${#last_ids[@]} )) || return 1
    select_id "${last_ids[0]}"
}

# load_list <file>: selects everything from a list file (Modrinth links, IDs or names, # starts a comment).
# list_entry <line>: a line of a list file without its # comment and surrounding spaces.
list_entry() {
    local entry=${1%%#*}
    entry="${entry#"${entry%%[![:space:]]*}"}"
    printf '%s' "${entry%"${entry##*[![:space:]]}"}"
}

load_list() {
    local line entry loaded=0 count=0 total missing=() unavailable=() client_only=()
    if [[ ! -f "$1" ]]; then
        message="${red}There is no file $1${reset}"
        return
    fi
    total=$(grep -cv '^[[:space:]]*\(#.*\)\?$' "$1")
    while IFS= read -r line || [[ -n "$line" ]]; do
        entry=$(list_entry "$line")
        [[ -n "$entry" ]] || continue
        printf '\r\e[K  %s Loading %s/%s from %s…' "${accent}●${reset}" $(( ++count )) "$total" "$(basename "$1")"
        add_entry "$entry"
        case $? in
            0) (( loaded++ )) ;;
            2) unavailable+=("$entry") ;;
            3) client_only+=("$entry") ;;
            *) missing+=("$entry") ;;
        esac
    done < "$1"
    echo
    message="${green}Loaded $loaded${reset} from $(basename "$1")"
    (( ${#unavailable[@]} )) && message+=" · ${yellow}not for $name $version:${reset} ${unavailable[*]}"
    (( ${#client_only[@]} )) && message+=" · ${yellow}only for the game, not servers:${reset} ${client_only[*]}"
    (( ${#missing[@]} )) && message+=" · ${red}not found:${reset} ${missing[*]}"
}

short_number() {
    if (( $1 >= 1000000 )); then
        echo "$(( $1 / 1000000 ))M"
    elif (( $1 >= 1000 )); then
        echo "$(( $1 / 1000 ))K"
    else
        echo "$1"
    fi
}

draw_browser() {
    local width id i mark title names= heading range plain
    width=$(term_width)
    clear_screen
    for id in "${selected[@]}"; do
        names+="${names:+, }${m_title[$id]}"
    done
    if [[ -n "$pick_one" ]]; then
        box "Modpacks · Modrinth" "${dim}Enter installs the highlighted pack · F: file or download link (CurseForge)${reset}"
    else
        box "$content_title · $name $version" \
            "${bold}Selected (${#selected[@]})${reset}  $(fit "${names:-nothing yet}" $(( width - 20 )))"
    fi
    echo
    if [[ -n "$query" ]]; then
        heading="${accent}Search:${reset} ${bold}$(fit "$query" 30)${reset}"
    else
        heading="${accent}Most popular $content${reset} ${dim}for $name $version${reset}"
        [[ -n "$pick_one" ]] && heading="${accent}Most popular modpacks${reset} ${dim}on Modrinth${reset}"
    fi
    range="no results"
    (( total_hits > 0 )) && range="$(( offset + 1 ))-$(( offset + ${#results[@]} )) of $total_hits"
    heading="  $heading"
    plain=$(strip_colors "$heading")
    printf '%s%*s%s\n\n' "$heading" $(( width - ${#plain} - ${#range} )) '' "${dim}$range${reset}"
    for (( i = 0; i < page_size; i++ )); do
        id=${results[i]}
        if [[ -z "$id" ]]; then
            echo
            continue
        fi
        mark="${dim}[ ]${reset}"
        [[ -n "${is_selected[$id]}" ]] && mark="${green}[✔]${reset}"
        [[ -n "$pick_one" ]] && mark=" "
        title=$(pad "${m_title[$id]}" 24)
        if (( i == cursor )); then
            printf '  %s %s %s %6s  %s\n' "${accent}${bold}▸${reset}" "$mark" "${bold}${accent}$title${reset}" \
                "$(short_number "${m_downloads[$id]}")" "$(fit "${m_desc[$id]}" $(( width - 42 )))"
        else
            printf '    %s %s %s%6s  %s%s\n' "$mark" "$title" "$dim" \
                "$(short_number "${m_downloads[$id]}")" "$(fit "${m_desc[$id]}" $(( width - 42 )))" "$reset"
        fi
    done
    echo
    if [[ -n "$message" ]]; then
        plain=$(strip_colors "$message")
        (( ${#plain} > width - 2 )) && message=$(fit "$plain" $(( width - 2 )))
        echo "  $message"
    else
        echo
    fi
    local esc="${dim}Esc${reset} back"
    [[ -n "$query" ]] && esc="${dim}Esc${reset} clear search"
    if [[ -n "$pick_one" ]]; then
        echo "  ${dim}↑↓${reset} move  ${dim}/${reset} search  ${dim}←→${reset} page  ${dim}F${reset} file or link  $esc  ${accent}${bold}Enter${reset} install"
    else
        echo "  ${dim}↑↓${reset} move  ${dim}Space${reset} add/remove  ${dim}/${reset} search  ${dim}←→${reset} page  ${dim}L${reset} list file  $esc  ${accent}${bold}Enter${reset} done"
    fi
}

# prompt_line <label>: reads a line of text below the browser (with a visible cursor) and prints it.
# prompt_line <label> [text] [paths]: a text field under the browser list. Returns 1 if cancelled with Esc.
prompt_line() {
    local reply status
    reply=$(read_line "${accent}$1 ›${reset}" "$2" "$3")
    status=$?
    [[ -t 2 ]] && tput civis >&2
    printf '%s' "$reply"
    return $status
}

# The mod/plugin browser: ↑↓ move, Space adds/removes, / searches, ←→ change the page, L loads a list file, Enter finishes.
mod_browser() {
    local key rest file
    query=$1 offset=0 cursor=0 picked=
    search_content "$query" 0 || message="${red}Could not reach Modrinth, please check your internet connection.${reset}"
    [[ -t 1 ]] && tput civis
    trap '[[ -t 1 ]] && tput cnorm' EXIT
    while true; do
        draw_browser
        IFS= read -rsn1 key || break
        if [[ "$key" == $'\e' ]]; then
            read -rsn2 -t 0.05 rest
            key+=$rest
        fi
        message=
        case $key in
            $'\e[A'|k) (( cursor > 0 )) && (( cursor-- )) ;;
            $'\e[B'|j) (( cursor < ${#results[@]} - 1 )) && (( cursor++ )) ;;
            $'\e[C')
                if (( offset + page_size < total_hits )); then
                    search_content "$query" $(( offset + page_size )) && (( offset += page_size )) && cursor=0
                fi
                ;;
            $'\e[D')
                if (( offset > 0 )); then
                    search_content "$query" $(( offset - page_size )) && (( offset -= page_size )) && cursor=0
                fi
                ;;
            ' ') [[ -n "${results[cursor]}" && -z "$pick_one" ]] && toggle_id "${results[cursor]}" ;;
            /|s|S)
                # Opens with the current search to change it; an empty search shows the popular list again.
                if file=$(prompt_line Search "$query"); then
                    query=$file offset=0 cursor=0
                    search_content "$query" 0 || message="${red}The search did not work, please try again.${reset}"
                fi
                ;;
            $'\e'|$'\x7f'|$'\b')
                # Esc and Backspace clear the search; Esc without a search leaves the browser.
                if [[ -n "$query" ]]; then
                    query= offset=0 cursor=0
                    search_content "" 0 || message="${red}Could not reach Modrinth, please check your internet connection.${reset}"
                elif [[ "$key" == $'\e' ]]; then
                    break
                fi
                ;;
            f|F)
                if [[ -n "$pick_one" ]] && picked=$(prompt_line "File or download link" "" paths) && [[ -n "$picked" ]]; then
                    break
                fi
                ;;
            l|L)
                [[ -n "$pick_one" ]] && continue
                if file=$(prompt_line "List file" "" paths) && [[ -n "$file" ]]; then
                    load_list "${file/#\~/$HOME}"
                fi
                ;;
            '')
                if [[ -n "$pick_one" ]]; then
                    [[ -n "${results[cursor]}" ]] || continue # nothing to install on an empty page
                    picked=${results[cursor]}
                fi
                break
                ;;
        esac
    done
    [[ -t 1 ]] && tput cnorm
    trap - EXIT
    clear_screen
}

# Reads .mods (the mods/plugins this script installed) into the selection.
load_records() {
    local id slug title client version_id file
    [[ -f .mods ]] || return 0
    while IFS=$'\t' read -r id slug title client version_id file; do
        m_slug[$id]=$slug m_title[$id]=$title m_client[$id]=$client
        installed_version[$id]=$version_id installed_file[$id]=$file
        select_id "$id"
    done < .mods
}

# Writes .mods and the shareable list file (mods.txt or plugins.txt) for the installed mods/plugins.
write_records() {
    local id
    if (( ${#installed_file[@]} == 0 )); then
        rm -f .mods "$content.txt"
        return
    fi
    for id in "${!installed_file[@]}"; do
        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$id" "${m_slug[$id]}" "${m_title[$id]}" "${m_client[$id]}" \
            "${installed_version[$id]}" "${installed_file[$id]}"
    done > .mods
    {
        echo "# $content_title of this server ($name $version), installed from Modrinth."
        echo "# To install the same $content on another server:"
        echo "#   ./minecraft_server_install.sh --$type $version --mods $content.txt"
        for id in "${!installed_file[@]}"; do
            printf '%-30s # %s\n' "${m_slug[$id]}" "${m_title[$id]}"
        done | sort
    } > "$content.txt"
}

# drop_content <id> <reason>: takes out a mod/plugin that cannot work, and everything that needs it.
# One that was installed before goes to <folder>-disabled/, one from this run is deleted again.
# Uses the variables of sync_content.
drop_content() {
    local id=$1 reason=$2 parent
    [[ -n "${dropped[$id]}" ]] && return
    dropped[$id]=1
    if [[ -n "${installed_file[$id]}" ]]; then
        if [[ -n "${was_installed[$id]}" ]]; then
            mkdir -p "$content-disabled"
            mv -f "$content/${installed_file[$id]}" "$content-disabled/" 2>/dev/null
            reason+=", moved to $content-disabled/"
        else
            rm -f "$content/${installed_file[$id]}"
        fi
        unset "installed_file[$id]" "installed_version[$id]"
    fi
    if [[ -n "${was_installed[$id]}" ]]; then
        echo "    ${yellow}!${reset} ${m_title[$id]:-$id} ${dim}$reason${reset}"
    else
        echo "    ${red}✖${reset} ${m_title[$id]:-$id} ${dim}$reason${reset}"
    fi
    # A mod without its required dependency would stop the server from starting.
    for parent in ${needed_by[$id]}; do
        drop_content "$parent" "not installed: it needs ${m_title[$id]:-$id}, which has no version for $name $version"
    done
}

# Brings the mods/ (or plugins/) folder in line with the selection for this Minecraft version:
# downloads new ones and their required dependencies, updates changed ones, deletes deselected ones,
# and moves installed ones that have no version for this Minecraft version to <folder>-disabled/.
sync_content() {
    local queue=("${selected[@]}") id json info version_id version_name url file sha environment dep verb
    local -A processed=() dropped=() needed_by=() was_installed=()
    (( ${#queue[@]} + ${#installed_file[@]} )) || return 0
    for id in "${!installed_file[@]}"; do
        was_installed[$id]=1
    done
    mkdir -p "$content"
    section "$content_title ${dim}from Modrinth${reset}"
    while (( ${#queue[@]} )); do
        id=${queue[0]}
        queue=("${queue[@]:1}")
        [[ -n "${processed[$id]}" ]] && continue
        processed[$id]=1
        if [[ -z "${m_title[$id]}" ]] && json=$(modrinth "project/$id"); then
            remember_projects "[$json]"
        fi
        if [[ -n "$only_missing" && -f "$content/${installed_file[$id]}" ]]; then
            # start.sh: what is there stays as it is, only the mods it needs are added.
            json="[$(modrinth "version/${installed_version[$id]}")]"
        else
            json=$(modrinth "project/$id/version?loaders=$(uri "$loaders")&game_versions=$(uri "[\"${forced_version[$id]:-$version}\"]")")
            info=$(jq -r '.[0] // empty | [.id, .version_number,
                (((.files | map(select(.primary))) + .files)[0] | .url, .filename, .hashes.sha512), (.environment // "unknown")] | @tsv' <<< "$json" 2>/dev/null)
            if [[ -z "$info" ]]; then
                drop_content "$id" "has no version for $name $version"
                continue
            fi
            IFS=$'\t' read -r version_id version_name url file sha environment <<< "$info"
            # The version's "environment" is more exact than the project's client_side: client_and_server = players need it too.
            case $environment in
                client_and_server) m_client[$id]=required ;;
                unknown) ;;
                *) m_client[$id]=optional ;;
            esac
            if [[ "${installed_version[$id]}" == "$version_id" && -f "$content/${installed_file[$id]}" ]]; then
                echo "    ${green}✔${reset} ${m_title[$id]} ${dim}$version_name (up to date)${reset}"
            elif wget -q -U "$user_agent" -O "$content/$file.part" "$url" \
                && [[ "$(sha512sum "$content/$file.part" | cut -d' ' -f1)" == "$sha" ]]; then
                mv -f "$content/$file.part" "$content/$file"
                verb=""
                if [[ "${installed_version[$id]}" == "$version_id" ]]; then
                    verb=" (downloaded again)"
                elif [[ -n "${installed_file[$id]}" ]]; then
                    verb=" (updated)"
                    [[ "${installed_file[$id]}" != "$file" ]] && rm -f "$content/${installed_file[$id]}"
                fi
                installed_file[$id]=$file installed_version[$id]=$version_id
                echo "    ${green}✔${reset} ${m_title[$id]} ${dim}$version_name$verb${reset}"
            else
                rm -f "$content/$file.part"
                drop_content "$id" "could not be downloaded (or the file was damaged)"
                continue
            fi
        fi
        # Required dependencies (e.g. Fabric API) are installed too.
        while read -r dep; do
            [[ -n "$dep" ]] || continue
            if [[ -n "${dropped[$dep]}" ]]; then
                drop_content "$id" "not installed: it needs ${m_title[$dep]:-$dep}, which has no version for $name $version"
                break
            fi
            queue+=("$dep")
            needed_by[$dep]+=" $id"
        done < <(jq -r '.[0].dependencies[]? | select(.dependency_type == "required" and .project_id != null) | .project_id' <<< "$json")
    done
    # Installed ones that are no longer selected (removed in mods.sh).
    for id in "${!installed_file[@]}"; do
        [[ -n "${processed[$id]}" ]] && continue
        rm -f "$content/${installed_file[$id]}"
        echo "    ${yellow}−${reset} ${m_title[$id]} ${dim}removed${reset}"
        unset "installed_file[$id]" "installed_version[$id]"
    done
    write_records
    echo
}

# check_content: checks without downloading that every selected mod/plugin and its required dependencies
# have a version for this Minecraft version. Sets $problems (ids without a version) and $affected
# (the selected ones that could not be installed because of them). Returns 1 if there are problems.
check_content() {
    local queue=("${selected[@]}") id json dep
    local -A affected_set=()
    problems=() affected=()
    check_needed_by=() check_seen=()
    (( ${#queue[@]} )) || return 0
    step "Checking your $content for $name $version..."
    while (( ${#queue[@]} )); do
        id=${queue[0]}
        queue=("${queue[@]:1}")
        [[ -n "${check_seen[$id]}" ]] && continue
        check_seen[$id]=1
        if [[ -z "${m_title[$id]}" ]] && json=$(modrinth "project/$id"); then
            remember_projects "[$json]"
        fi
        json=$(modrinth "project/$id/version?loaders=$(uri "$loaders")&game_versions=$(uri "[\"${forced_version[$id]:-$version}\"]")")
        if [[ "$(jq 'length' <<< "$json" 2>/dev/null)" =~ ^0?$ ]]; then
            problems+=("$id")
            continue
        fi
        while read -r dep; do
            [[ -n "$dep" ]] || continue
            queue+=("$dep")
            check_needed_by[$dep]+=" $id"
        done < <(jq -r '.[0].dependencies[]? | select(.dependency_type == "required" and .project_id != null) | .project_id' <<< "$json")
    done
    for id in "${problems[@]}"; do
        collect_affected "$id"
    done
    for id in "${selected[@]}"; do
        [[ -n "${affected_set[$id]}" ]] && affected+=("$id")
    done
    (( ${#problems[@]} == 0 ))
}

# collect_affected <id>: marks the selected mods that need this one (directly or through other mods).
collect_affected() {
    local parent
    [[ -n "${is_selected[$1]}" ]] && affected_set[$1]=1
    for parent in ${check_needed_by[$1]}; do
        [[ -n "${affected_set[$parent]}" ]] || collect_affected "$parent"
    done
}

# nearest_version <version>: from the versions on stdin, prints the closest newer one, or else the closest older one.
nearest_version() {
    { grep -E '^[0-9]+(\.[0-9]+)+$' | grep -vxF "$1"; echo "$1"; } | sort -uV \
        | awk -v v="$1" '{ a[NR] = $0 } $0 == v { i = NR } END { if (i < NR) print a[i + 1]; else if (i > 1) print a[i - 1]; else exit 1 }'
}

# Prints the Minecraft version closest to the chosen one in which this server type and all checked mods/plugins exist.
suggest_version() {
    local ids
    ids=$(printf '%s\n' "${!check_seen[@]}" | jq -R . | jq -sc .)
    modrinth "projects?ids=$(uri "$ids")" | jq -r --argjson loaders "$loaders" '
        map(if any(.loaders[]; . as $l | $loaders | index($l) != null) then .game_versions else [] end)
        | reduce .[1:][] as $g (.[0]; [.[] | select(. as $v | $g | index($v) != null)]) | .[]' 2>/dev/null \
        | grep -xFf <(printf '%s\n' "$versions") | nearest_version "$version"
}

# closest_version <id>: prints the Minecraft version nearest to the chosen one that has a version of this mod for this server type.
closest_version() {
    modrinth "project/$1/version?loaders=$(uri "$loaders")" | jq -r '[.[].game_versions[]] | unique[]' 2>/dev/null | nearest_version "$version"
}

# resolve_content <install|update|mods>: if mods/plugins don't work with this Minecraft version, shows them
# and lets you choose: switch the version, leave them out, take the closest versions anyway, or go back.
resolve_content() {
    local context=$1 suggestion id names= lines=() texts=() actions=() choice count
    local -A closest=()
    while ! check_content; do
        suggestion=$(suggest_version)
        # update.sh never suggests going below the version the server already has.
        if [[ "$context" == update && -n "$suggestion" && -n "$old_version" ]] \
            && [[ "$(printf '%s\n' "$old_version" "$suggestion" | sort -V | head -1)" != "$old_version" ]]; then
            suggestion=
        fi
        closest=()
        lines=()
        for id in "${problems[@]}"; do
            closest[$id]=$(closest_version "$id")
            lines+=("${red}✖${reset} $(pad "${m_title[$id]:-$id}" 24) ${dim}no version for $version${reset}")
            [[ -z "${is_selected[$id]}" ]] && lines+=("  ${dim}↳ needed by $(for p in ${check_needed_by[$id]}; do printf '%s, ' "${m_title[$p]}"; done | sed 's/, $//')${reset}")
        done
        names=
        for id in "${affected[@]}"; do
            names+="${names:+, }${m_title[$id]}"
        done
        count=${#affected[@]}
        [[ "$context" == install ]] && show_screen "$content_title"
        echo
        box "$count $([[ $count == 1 ]] && echo "${content%s} doesn't" || echo "$content don't") work with $name $version" "${lines[@]}"
        echo

        texts=() actions=()
        if [[ -n "$suggestion" && "$context" != mods ]]; then
            if [[ "$context" == update ]]; then
                texts+=("Update to Minecraft $suggestion instead  ${dim}(all your $content are available)${reset}")
            else
                texts+=("Use Minecraft $suggestion instead  ${dim}(all your $content are available)${reset}")
            fi
            actions+=(switch)
        fi
        if [[ "$context" == update ]]; then
            texts+=("Update anyway and move $(fit "$names" 40) to $content-disabled/")
        else
            texts+=("Leave out $(fit "$names" 50)")
        fi
        actions+=(leave)
        for id in "${problems[@]}"; do
            if [[ -n "${closest[$id]}" ]]; then
                if (( ${#problems[@]} == 1 )); then
                    texts+=("Install ${m_title[$id]} for ${closest[$id]} anyway  ${dim}(may not work)${reset}")
                else
                    texts+=("Install the closest versions anyway  ${dim}(may not work)${reset}")
                fi
                actions+=(force)
                break
            fi
        done
        if [[ "$context" == update ]]; then
            texts+=("Cancel the update  ${dim}(nothing is changed)${reset}")
            actions+=(cancel)
        else
            texts+=("Go back to the $content browser")
            actions+=(back)
        fi
        if [[ "$context" == mods && -n "$suggestion" ]]; then
            echo "  ${accent}Tip:${reset} all your $content are available for Minecraft $suggestion. To switch, run ${bold}./update.sh${reset} and choose it."
            echo
        fi

        choice=$(choose "What do you want to do?" 1 "${texts[@]}")
        case ${actions[choice - 1]} in
            switch)
                version=$suggestion
                content_setup
                if [[ "$context" == update ]]; then
                    dir="$type-$version"
                    file_name="$dir.jar"
                fi
                ;;
            leave)
                [[ "$context" == update ]] && return 0 # sync_content moves them to <folder>-disabled/
                for id in "${affected[@]}"; do
                    toggle_id "$id"
                done
                message=
                ;;
            force)
                for id in "${problems[@]}"; do
                    [[ -n "${closest[$id]}" ]] && forced_version[$id]=${closest[$id]}
                done
                ;;
            back) mod_browser ;;
            cancel)
                echo "  Nothing was changed."
                exit 0
                ;;
        esac
    done
}

# mods.sh --sync, run by start.sh: installs mods/plugins that were added to mods.txt or put into the folder by hand,
# plus the mods they need. Needs no internet and prints nothing when nothing was added.
sync_folder() {
    local file entry id known json list_dir changed= new_files=() new_entries=()
    local -A tracked=() in_list=()
    cd "$(dirname "$0")" || exit 1
    read_server_info
    [[ -n "$type" && "$type" != vanilla && -n "$old_version" ]] || exit 0
    version=$old_version
    name=$(pretty "$type")
    content_setup
    command -v jq > /dev/null || exit 0
    load_records
    for id in "${!installed_file[@]}"; do
        tracked[${installed_file[$id]}]=1
    done
    if [[ -f ".$content-unknown" ]]; then
        while IFS= read -r file; do
            tracked[$file]=1
        done < ".$content-unknown"
    fi
    # Mods of a modpack belong to the pack, update.sh takes care of them.
    if [[ -f .pack-files ]]; then
        while IFS= read -r file; do
            [[ "$file" == "$content/"* ]] && tracked[${file#"$content/"}]=1
        done < .pack-files
    fi
    for file in "$content"/*.jar; do
        [[ -f "$file" && -z "${tracked[${file##*/}]}" ]] && new_files+=("$file")
    done
    if [[ -f "$content.txt" ]]; then
        while IFS= read -r entry || [[ -n "$entry" ]]; do
            entry=$(list_entry "$entry")
            [[ -n "$entry" ]] || continue
            known=
            for id in "${!installed_file[@]}"; do
                if [[ "$entry" == "$id" || "${entry,,}" == "${m_slug[$id],,}" || "${entry%/}" == */"${m_slug[$id]}" ]]; then
                    known=1
                    in_list[$id]=1
                    break
                fi
            done
            [[ -n "$known" ]] || new_entries+=("$entry")
        done < "$content.txt"
    fi
    # A mod counts as wanted while it is in mods.txt or in the folder: a missing file is downloaded again,
    # a missing line is written again, and only one gone from both is forgotten.
    for id in "${!installed_file[@]}"; do
        if [[ ! -f "$content/${installed_file[$id]}" && -z "${in_list[$id]}" ]]; then
            toggle_id "$id"
            unset "installed_file[$id]" "installed_version[$id]"
            changed=1
        elif [[ ! -f "$content/${installed_file[$id]}" || -z "${in_list[$id]}" ]]; then
            changed=1
        fi
    done
    (( ${#new_files[@]} + ${#new_entries[@]} )) || [[ -n "$changed" ]] || exit 0

    section "Checking the $content you added"
    if ! modrinth "tag/loader" > /dev/null; then
        echo "    ${yellow}!${reset} Modrinth cannot be reached, starting without the check."
        exit 0
    fi
    # Files put into the folder by hand: Modrinth knows them by their checksum.
    for file in "${new_files[@]}"; do
        if json=$(modrinth "version_file/$(sha512sum "$file" | cut -d' ' -f1)?algorithm=sha512") \
            && id=$(jq -r '.project_id // empty' <<< "$json") && [[ -n "$id" ]]; then
            if [[ -n "${installed_file[$id]}" ]]; then
                echo "    ${red}✖${reset} ${file##*/} ${dim}is ${m_title[$id]} a second time (also ${installed_file[$id]}), please delete one${reset}"
                continue
            fi
            [[ -z "${m_title[$id]}" ]] && remember_projects "[$(modrinth "project/$id")]"
            installed_file[$id]=${file##*/}
            installed_version[$id]=$(jq -r '.id' <<< "$json")
            select_id "$id"
            echo "    ${green}✔${reset} ${file##*/} ${dim}is ${m_title[$id]}, added to $content.txt${reset}"
        else
            echo "${file##*/}" >> ".$content-unknown"
            echo "    ${dim}•${reset} ${file##*/} ${dim}is not on Modrinth, left as it is${reset}"
        fi
    done
    # Lines added to mods.txt by hand.
    if (( ${#new_entries[@]} )); then
        list_dir=$(mktemp -d)
        printf '%s\n' "${new_entries[@]}" > "$list_dir/$content.txt"
        load_list "$list_dir/$content.txt"
        rm -rf "$list_dir"
        echo "    $message"
    fi
    only_missing=1
    sync_content
    show_client_hint
    exit 0
}

# Lists mods that players must also install in their own game to join.
show_client_hint() {
    local id needed=()
    [[ "$content" == mods ]] || return 0
    for id in "${!installed_file[@]}"; do
        [[ "${m_client[$id]}" == required ]] && needed+=("$id")
    done
    (( ${#needed[@]} )) || return 0
    section "Players also need these mods ${dim}(plus $name for Minecraft $version in their own game)${reset}"
    for id in "${needed[@]}"; do
        echo "    ${accent}•${reset} $(pad "${m_title[$id]}" 26) ${dim}https://modrinth.com/mod/${m_slug[$id]}${reset}"
    done
    echo
}

# mods.sh: add or remove mods/plugins of the server in this folder.
manage_content() {
    cd "$(dirname "$0")" || exit 1
    [[ -f start.sh ]] || error "There is no server in $PWD (start.sh is missing)."
    read_server_info
    [[ -n "$type" && -n "$old_version" ]] || error "This server was installed with an older version of this script. Run ./update.sh once first."
    [[ "$type" == vanilla ]] && error "Vanilla servers cannot use mods or plugins. Use Fabric, NeoForge or Forge for mods, or Spigot for plugins."
    version=$old_version
    name=$(pretty "$type")
    content_setup
    ensure_jq || exit 1
    load_records
    [[ -n "$mods_file" ]] && load_list "$mods_file"
    mod_browser
    resolve_content mods
    show_screen Done
    sync_content
    (( ${#installed_file[@]} )) && echo "  ${dim}The list is saved in $content.txt${reset}" && echo
    show_client_hint
    if server_running; then
        note "The server is running. Restart it to load the changes."
    fi
    exit 0
}

# ---------------------------------------------------------------- modpacks

# Modpacks come from Modrinth (search, link, slug), or as a file or a direct download link (.mrpack, a CurseForge
# pack or server pack zip). CurseForge itself cannot be searched or read: its API needs a personal key.


# Lowercase name for a folder, e.g. "All the Mods 10" + "5.1" -> all-the-mods-10-5.1
folder_name() {
    echo "$*" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9.]+/-/g; s/^-+|-+$//g'
}

# Lets you pick a modpack: from the browser, a Modrinth link/slug, a file or a download link.
# Sets pack_project (Modrinth), or pack_file / pack_url.
pack_resolve() {
    local input=$1 slug json
    pack_project= pack_file= pack_url=
    while true; do
        if [[ -z "$input" ]]; then
            content=modpacks content_title=Modpacks name=Modrinth version=
            facets='[["project_type:modpack"],["server_side:required","server_side:optional"]]'
            pick_one=1 mod_browser "$query"
            input=$picked
            if [[ -z "$input" ]]; then
                echo "  No modpack was chosen."
                exit 0
            fi
        fi
        input=${input/#\~/$HOME}
        if [[ -f "$input" ]]; then
            pack_file=$(readlink -f "$input")
            return
        fi
        [[ "$input" == /* || "$input" == .* ]] && error "There is no file $input"
        case $input in
            *modrinth.com/*)
                slug=${input#*modrinth.com/}
                slug=${slug#*/}
                slug=${slug%%[/?#]*}
                ;;
            *forgecdn.net/*|*curseforge.com/api/*|*.zip|*.mrpack)
                pack_url=$input
                return
                ;;
            *curseforge.com/*)
                input=$(curseforge_page "$input") || input= # Esc: back to the browser
                continue
                ;;
            http://*|https://*)
                pack_url=$input
                return
                ;;
            *) slug=$input ;;
        esac
        if json=$(modrinth "project/$(uri "$slug")") && [[ "$(jq -r '.project_type' <<< "$json")" == modpack ]]; then
            pack_project=$(jq -r '.id' <<< "$json")
            pack_title=$(jq -r '.title' <<< "$json")
            pack_slug=$(jq -r '.slug' <<< "$json")
            return
        fi
        # Not a Modrinth modpack: search for it instead.
        query=$slug
        input=
    done
}

# curseforge_page <link>: CurseForge pages cannot be read without an API key. Offers the same pack from
# Modrinth if it is there, or explains how to get the file. Prints what to use instead.
curseforge_page() {
    local slug json ids=() texts=() choice
    slug=${1#*/modpacks/}
    slug=${slug%%[/?#]*}
    # Many CurseForge packs are on Modrinth too: offer the best matches.
    if json=$(modrinth "search?query=$(uri "${slug//-/ }")&limit=3&facets=$(uri '[["project_type:modpack"],["server_side:required","server_side:optional"]]')"); then
        mapfile -t ids < <(jq -r '.hits[].project_id' <<< "$json")
        mapfile -t texts < <(jq -r '.hits[] | "\(.title)  \u001b[2m\(.downloads) downloads, by \(.author)\u001b[0m"' <<< "$json")
    fi
    if (( ${#ids[@]} )); then
        echo "  CurseForge pages can't be read without an API key, but these packs on Modrinth may be the same one:" >&2
        choice=$(choose "Install one of them from Modrinth?" 1 "${texts[@]}" "None of these: use a file or download link from CurseForge")
        if (( choice <= ${#ids[@]} )); then
            echo "${ids[choice - 1]}"
            return
        fi
    fi
    {
        echo
        box "CurseForge pages can't be read without a CurseForge API key" \
            "On the pack's page, open ${bold}Files${reset} and pick a version. Then either:" \
            "${accent}•${reset} download the ${bold}Server Pack${reset} (or the pack) and enter the file path, or" \
            "${accent}•${reset} copy the direct download link of the file and paste it here"
        echo
    } >&2
    ask_path "File or download link"
}

# pack_choose_version: lists the versions of a Modrinth modpack. Sets pack_url, pack_sha, pack_version_id, pack_version_name.
pack_choose_version() {
    local json rows=() row id number games loaders date texts=() ids=() choice default=1 i=0
    step "Loading the versions of $pack_title..."
    json=$(modrinth "project/$pack_project/version") || error "Could not load the versions of $pack_title."
    mapfile -t rows < <(jq -r '.[:15][] | [.id, .version_number, (.game_versions | join(", ")),
        (.loaders | map(ascii_downcase) | join(", ")), .date_published[:10]] | @tsv' <<< "$json")
    (( ${#rows[@]} )) || error "$pack_title has no versions to download."
    for row in "${rows[@]}"; do
        IFS=$'\t' read -r id number games loaders date <<< "$row"
        (( ++i ))
        ids+=("$id")
        texts+=("$(pad "$(fit "$number" 26)" 27) ${dim}Minecraft $games · $loaders · $date${reset}$([[ "$id" == "$pack_version_id" ]] && echo "  ${green}(installed)${reset}")")
    done
    echo
    choice=$(choose "Which version of $pack_title?" $default "${texts[@]}")
    pack_version_id=${ids[choice - 1]}
    IFS=$'\t' read -r pack_version_name pack_url pack_sha < <(jq -r --arg id "$pack_version_id" \
        '.[] | select(.id == $id) | [.version_number, (((.files | map(select(.primary))) + .files)[0] | .url, .hashes.sha512)] | @tsv' <<< "$json")
}

# Downloads (if needed) and unpacks the modpack into $pack_tmp/x.
pack_unpack() {
    # The file name names the pack if nothing inside does, e.g. ServerFiles-8.7.zip
    if [[ -n "$pack_file" ]]; then
        pack_origin=$(basename "$pack_file")
    else
        pack_origin=$(basename "${pack_url%%[?#]*}")
        pack_origin=$(printf '%b' "${pack_origin//%/\\x}")
    fi
    if [[ -z "$pack_file" ]]; then
        step "Downloading ${pack_title:-the modpack}..."
        wget -q $progress -U "$user_agent" -O "$pack_tmp/pack" "$pack_url" || error "The modpack could not be downloaded."
        if [[ -n "$pack_sha" && "$(sha512sum "$pack_tmp/pack" | cut -d' ' -f1)" != "$pack_sha" ]]; then
            error "The modpack download is damaged, please try again."
        fi
        pack_file=$pack_tmp/pack
    fi
    unzip -tq "$pack_file" > /dev/null 2>&1 || error "This is not a modpack file (.zip or .mrpack). A CurseForge link often opens a web page instead of the file: download it in your browser and enter the file path."
    rm -rf "$pack_tmp/x"
    unzip -qo "$pack_file" -d "$pack_tmp/x" || error "The modpack could not be unpacked."
    # Some packs are zipped with odd file permissions (e.g. not readable at all).
    chmod -R u+rwX "$pack_tmp/x"
}

# pack_loader <name> <build>: sets type and pinned_build from a loader name of any pack format.
pack_loader() {
    case ${1,,} in
        forge) type=forge ;;
        neoforge) type=neoforge ;;
        fabric|fabric-loader) type=fabric ;;
        quilt|quilt-loader) error "This modpack needs Quilt, which this installer does not support (yet)." ;;
        *) return 1 ;;
    esac
    pinned_build=$2
}

# Guesses loader and Minecraft version from the mods, by asking Modrinth about their checksums.
detect_from_mods() {
    local jar json counts=
    while IFS= read -r jar; do
        json=$(modrinth "version_file/$(sha512sum "$jar" | cut -d' ' -f1)?algorithm=sha512") || continue
        counts+=$(jq -r '(.loaders[] | "loader \(.)"), (.game_versions[] | "game \(.)")' <<< "$json")$'\n'
    done < <(find "$pack_root/mods" -maxdepth 1 -name '*.jar' 2>/dev/null | head -20)
    [[ -n "$counts" ]] || return 1
    pack_loader "$(grep '^loader \(forge\|neoforge\|fabric\|quilt\)$' <<< "$counts" | sort | uniq -c | sort -rn | awk 'NR == 1 { print $3 }')" "" || return 1
    version=$(grep '^game ' <<< "$counts" | sort | uniq -c | sort -k1,1rn -k3,3Vr | awk 'NR == 1 { print $3 }')
    if [[ -n "$version" && "$1" == version-only ]]; then
        note "The pack does not name its Minecraft version, so it was detected from its mods: $version."
    elif [[ -n "$version" ]]; then
        note "The pack does not name its loader, so it was detected from its mods: $(pretty "$type") $version."
    fi
}

# Looks at what the pack ships and decides how to set it up. Sets type, version, pinned_build, pack_kind
# (mrpack, cfclient, build = our own setup, wrap = the pack's own start script), pack_root, pack_script, pack_args.
analyze_pack() {
    local root=$pack_tmp/x deps entries f mc= loader= build= script
    loader_source=
    pinned_build= pack_script= pack_args=() pack_own_gc= type= version=
    if [[ -f "$root/modrinth.index.json" ]]; then
        pack_kind=mrpack pack_root=$root
        deps=$(jq -r '.dependencies | to_entries[] | "\(.key) \(.value)"' "$root/modrinth.index.json")
        version=$(awk '$1 == "minecraft" { print $2 }' <<< "$deps")
        while read -r loader build; do
            [[ "$loader" == minecraft ]] || pack_loader "$loader" "$build"
        done <<< "$deps"
        [[ -n "$pack_title" ]] || pack_title=$(jq -r '.name' "$root/modrinth.index.json")
        [[ -n "$pack_version_name" ]] || pack_version_name=$(jq -r '.versionId // empty' "$root/modrinth.index.json")
        [[ -n "$type" && -n "$version" ]] || error "This .mrpack does not say which Minecraft version and loader it needs."
        return
    fi

    # Many zips have the pack inside one folder.
    mapfile -t entries < <(find "$root" -mindepth 1 -maxdepth 1)
    if (( ${#entries[@]} == 1 )) && [[ -d "${entries[0]}" ]] \
        && [[ ! " mods config defaultconfigs kubejs libraries world " == *" ${entries[0]##*/} "* ]]; then
        root=${entries[0]}
    fi
    pack_root=$root

    if [[ -f "$root/manifest.json" ]] && [[ "$(jq -r '.manifestType // empty' "$root/manifest.json" 2>/dev/null)" == minecraftModpack ]]; then
        pack_kind=cfclient
        version=$(jq -r '.minecraft.version' "$root/manifest.json")
        loader=$(jq -r '((.minecraft.modLoaders | map(select(.primary))) + .minecraft.modLoaders)[0].id // empty' "$root/manifest.json")
        pack_loader "${loader%%-*}" "${loader#*-}" || error "This CurseForge pack needs a loader the installer does not know: $loader"
        [[ -n "$pack_title" ]] || pack_title=$(jq -r '.name' "$root/manifest.json")
        [[ -n "$pack_version_name" ]] || pack_version_name=$(jq -r '.version // empty' "$root/manifest.json")
        return
    fi

    # A server pack. ServerPackCreator packs say everything in variables.txt.
    if [[ -f "$root/variables.txt" ]]; then
        mc=$(sed -n 's/^MINECRAFT_VERSION=//p' "$root/variables.txt" | tr -d '"\r')
        loader=$(sed -n 's/^MODLOADER=//p' "$root/variables.txt" | tr -d '"\r')
        build=$(sed -n 's/^MODLOADER_VERSION=//p' "$root/variables.txt" | tr -d '"\r')
        read -ra pack_args <<< "$(sed -n 's/^JAVA_ARGS=//p' "$root/variables.txt" | tr -d '"\r')"
        [[ -n "$loader" ]] && pack_loader "$loader" "$build" && version=$mc && loader_source=variables.txt
    fi
    # What the pack's own start script would install, e.g. NEOFORGE_VERSION=21.1.265 in ATM's startserver.sh.
    [[ -z "$type" ]] && pack_scan_loader "$root"
    if [[ -z "$type" ]]; then
        for f in "$root"/*installer*.jar "$root"/libraries/net/minecraftforge/forge/*/ "$root"/libraries/net/neoforged/neoforge/*/; do
            f=${f%/}
            f=${f##*/}
            if [[ "$f" =~ ^forge-([0-9.]+)-([0-9.]+)(-installer\.jar)?$ ]] || [[ "$f" =~ ^([0-9]\.[0-9.]+)-([0-9.]+)$ ]]; then
                type=forge version=${BASH_REMATCH[1]} pinned_build=${BASH_REMATCH[2]} loader_source=$f
                break
            elif [[ "$f" =~ ^(neoforge-)?([0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?(-beta)?)(-installer\.jar)?$ ]]; then
                type=neoforge pinned_build=${BASH_REMATCH[2]} loader_source=$f
                break
            fi
        done
    fi
    # The CurseForge app's instance file (sometimes left in server packs) names the loader too, but can be outdated.
    if [[ -z "$type" ]]; then
        for f in "$root"/minecraftinstance.json "$root"/minecraftinstance.json*; do
            [[ -f "$f" ]] || continue
            loader=$(jq -r '.baseModLoader.name // empty' "$f" 2>/dev/null)
            pack_loader "${loader%%-*}" "${loader#*-}" && version=$(jq -r '.baseModLoader.minecraftVersion // .gameVersion // empty' "$f") \
                && loader_source=${f##*/} && break
        done
    fi
    if [[ "$type" == neoforge && -z "$version" ]]; then
        version=$(neoforge_builds | awk -v b="$pinned_build" '$2 == b { print $1 }')
    fi
    # Loader known, Minecraft version not: the mods tell it.
    if [[ -n "$type" && -z "$version" ]]; then
        local known_type=$type known_build=$pinned_build
        detect_from_mods version-only
        type=$known_type pinned_build=$known_build
    fi
    # Java settings the pack ships (memory is set by start.sh).
    if [[ -f "$root/user_jvm_args.txt" ]]; then
        read -ra f <<< "$(grep -v '^[[:space:]]*#' "$root/user_jvm_args.txt" | tr '\r\n' '  ')"
        pack_args+=("${f[@]}")
    fi
    f=("${pack_args[@]}")
    pack_args=()
    for script in "${f[@]}"; do
        [[ "$script" == -Xm[xs]* || "$script" == *'$'* ]] || pack_args+=("$script")
    done
    # Aikar's flags are made for G1: a pack that picks another garbage collector keeps its own settings.
    for script in "${pack_args[@]}"; do
        [[ "$script" == -XX:+Use*GC && "$script" != -XX:+UseG1GC ]] && pack_own_gc=1
    done

    pack_scan_scripts "$root"

    for script in run.sh startserver.sh start-server.sh ServerStart.sh startServer.sh start.sh launch.sh; do
        [[ -f "$root/$script" ]] && pack_script=$script && break
    done
    if [[ -z "$pack_script" ]]; then
        pack_script=$(cd "$root" && ls -1 *.sh 2>/dev/null | head -1)
    fi
    if [[ -z "$type" ]] && detect_from_mods; then
        # Some packs need one exact loader build, which is often named on the pack's page.
        local newest
        case $type in
            forge) newest=$(forge_build "$version") ;;
            neoforge) newest=$(neoforge_build "$version") ;;
            fabric) newest=$(fabric_latest loader) ;;
        esac
        pinned_build=$(ask_valid "Which $(pretty "$type") build does the pack need? ${dim}(see the pack's page; Enter = newest)${reset}" \
            "$newest" '^[0-9][0-9A-Za-z.+-]*$' "Please enter a build number like $newest")
        [[ "$pinned_build" == "$newest" ]] && pinned_build=
    fi

    if [[ -f "$root/server-setup-config.yaml" ]]; then
        # ServerStarter downloads the mods itself on the first start, so its script has to run.
        pack_kind=wrap
        [[ -n "$version" ]] || version=$(sed -n 's/^[[:space:]]*mcVersion:[[:space:]]*"\?\([^"]*\)"\?.*/\1/p' "$root/server-setup-config.yaml" | head -1)
    elif [[ -n "$type" && -n "$version" ]]; then
        pack_kind=build
    elif [[ -n "$pack_script" ]]; then
        pack_kind=wrap
    else
        error "Could not tell what this server pack needs: it has no start script and its loader is unknown."
    fi
    [[ "$pack_kind" == wrap && -z "$pack_script" ]] && error "This server pack downloads its mods on the first start, but has no start script for Linux."
    if [[ "$pack_kind" == wrap && -z "$version" ]]; then
        version=$(ask_valid "Which Minecraft version is this pack for? (to pick the right Java)" "" '^[0-9]+(\.[0-9]+)+$' "Please enter a version like 1.20.1")
    fi
    [[ -n "$type" ]] || type=forge # wrapped packs whose loader is unknown: only used for names
}

# pack_scan_scripts <folder>: start scripts often write server.properties defaults that the pack needs
# (e.g. allow-flight=true for flying mods, a longer max-tick-time against watchdog crashes). Collects them
# in pack_properties, and the environment variables a script reads for Java and restarts in pack_env.
pack_scan_scripts() {
    local line kv var
    pack_properties=() pack_env=()
    while IFS= read -r line; do
        line=${line#*[\"\']}
        line=${line%[\"\']*}
        line=${line//\\n/$'\n'}
        while IFS= read -r kv; do
            [[ "$kv" =~ ^[a-z][a-z0-9.-]*=[^\"\'\$]*$ ]] && pack_properties+=("$kv")
        done <<< "$line"
    done < <(cat "$1"/*.sh 2>/dev/null | grep 'server\.properties' | grep '=')
    # e.g. ${ATM10_JAVA:-java} and ${ATM10_RESTART:-true}
    for var in $(cat "$1"/*.sh 2>/dev/null | grep -oE '\$\{[A-Z0-9_]+_JAVA:-java\}' | sed -E 's/^\$\{([A-Z0-9_]+):.*/\1/' | sort -u); do
        pack_env+=("export $var=\"\$JAVA_HOME/bin/java\"")
    done
    for var in $(cat "$1"/*.sh 2>/dev/null | grep -oE '\$\{[A-Z0-9_]+_RESTART:-true\}' | sed -E 's/^\$\{([A-Z0-9_]+):.*/\1/' | sort -u); do
        pack_env+=("export $var=false # start.sh restarts the server itself (auto_restart above)")
    done
}

# pack_scan_loader <folder>: finds the loader version the pack's own start scripts would install,
# from variables like NEOFORGE_VERSION=21.1.265 or installer names like forge-1.20.1-47.3.0-installer.jar.
pack_scan_loader() {
    local script line var value mc= neo= forge= fabric=
    for script in "$1"/*.sh "$1"/*.bat; do
        [[ -f "$script" ]] || continue
        while IFS= read -r line; do
            line=${line%$'\r'}
            [[ "$line" =~ ^[[:space:]]*(set[[:space:]]+|export[[:space:]]+)?\"?([A-Za-z_]+)=[\"\']?([0-9][0-9A-Za-z.+-]*) ]] || continue
            var=${BASH_REMATCH[2]^^} value=${BASH_REMATCH[3]}
            case $var in
                *NEOFORGE*VER*) neo=${neo:-$value} ;;
                *FORGE*VER*) forge=${forge:-$value} ;;
                *FABRIC*VER*) fabric=${fabric:-$value} ;;
                *LOADER*VER*) grep -qi fabric "$script" && fabric=${fabric:-$value} ;;
                MC_VER*|MINECRAFT_VER*|*_MC_VER*|GAME_VER*) mc=${mc:-$value} ;;
            esac
        done < "$script"
        if [[ -z "$neo$forge" ]]; then
            neo=$(grep -oE 'neoforge-[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?(-beta)?-installer' "$script" | head -1 | sed -E 's/^neoforge-|-installer$//g')
            forge=$(grep -oE 'forge-1\.[0-9.]+-[0-9.]+-installer' "$script" | grep -v neoforge | head -1 | sed -E 's/^forge-|-installer$//g')
        fi
        if [[ -n "$neo$forge$fabric" ]]; then
            loader_source=${script##*/}
            break
        fi
    done
    if [[ -n "$neo" ]]; then
        type=neoforge pinned_build=$neo
    elif [[ -n "$forge" ]]; then
        # FORGE_VERSION is either 47.3.0 or 1.20.1-47.3.0
        type=forge pinned_build=${forge##*-}
        [[ "$forge" == *-* ]] && mc=${mc:-${forge%-*}}
    elif [[ -n "$fabric" ]]; then
        type=fabric pinned_build=$fabric
    else
        return 1
    fi
    version=$mc
}

# The folders of the unpacked pack whose files go into the server folder.
pack_sources() {
    case $pack_kind in
        mrpack) echo "$pack_root/overrides"$'\n'"$pack_root/server-overrides" ;;
        cfclient) echo "$pack_root/overrides" ;;
        *) echo "$pack_root" ;;
    esac
}

# map_name <folder>: the name of a world as the game shows it (LevelName in level.dat), or the folder name.
map_name() {
    local hex len name= tag=0800094c6576656c4e616d65
    # NBT: string tag (08), name length 9, "LevelName", then 2 bytes length and the text.
    hex=$(gzip -dc "$1/level.dat" 2>/dev/null | head -c 65536 | od -An -v -tx1 | tr -d ' \n')
    if [[ "$hex" == *$tag* ]]; then
        hex=${hex#*"$tag"}
        len=$(( 16#${hex:0:4} ))
        if (( len > 0 && len < 100 && ${#hex} >= 4 + 2 * len )); then
            name=$(printf '%b' "$(sed 's/../\\x&/g' <<< "${hex:4:2*len}")")
        fi
    fi
    name=$(tr -d '\000-\037' <<< "$name")
    echo "${name:-${1##*/}}"
}

# Finds the worlds a pack ships (any folder with a level.dat, e.g. saves/<map>/ or world/), and the world
# type the pack wants for new worlds (level-type, e.g. skyblockbuilder:skyblock). Sets pack_maps and pack_level_type.
pack_find_maps() {
    local src props
    pack_maps=() pack_level_type=
    while IFS= read -r src; do
        [[ -d "$src" ]] || continue
        while IFS= read -r props; do
            pack_maps+=("${props%/level.dat}")
        done < <(find "$src" -mindepth 2 -maxdepth 3 -name level.dat -type f | sort)
        [[ -f "$src/server.properties" ]] && props=$(sed -n 's/^level-type=//p' "$src/server.properties" | tr -d '\r')
        [[ -n "$props" && -z "$pack_level_type" ]] && pack_level_type=$props
    done < <(pack_sources; [[ "$pack_kind" == mrpack ]] && echo "$pack_root/client-overrides")
    # The start script's setting wins, it is what the pack's own setup would use.
    props=$(printf '%s\n' "${pack_properties[@]}" | sed -n 's/^level-type=//p' | tail -1)
    [[ -n "$props" ]] && pack_level_type=$props
    [[ "${pack_level_type,,}" =~ ^(|default|normal|minecraft:normal)$ ]] && pack_level_type=
    return 0
}

# Describes a level-type for people, e.g. skyblockbuilder:skyblock -> "Skyblock (skyblockbuilder:skyblock)".
level_type_text() {
    local short=${1##*:}
    short=${short//[_-]/ }
    echo "${bold}${short^}${reset} ${dim}($1)${reset}"
}

# Lets you pick one of the pack's maps or a new world. Sets chosen_map (empty: a new world).
choose_map() {
    local options=() map default=1 choice new_text="A new world ${dim}(generated by the server)${reset}"
    chosen_map=
    [[ -n "$pack_level_type" ]] && new_text="A new $(level_type_text "$pack_level_type") world ${dim}(generated by the server, as the pack sets it up)${reset}"
    if (( ${#pack_maps[@]} == 0 )); then
        [[ -n "$pack_level_type" ]] && echo "  ${accent}●${reset} World type from the pack: $(level_type_text "$pack_level_type")"
        return
    fi
    for map in "${pack_maps[@]}"; do
        options+=("$(map_name "$map") ${dim}(${map#"$pack_root"/}, $(du -sh "$map" 2>/dev/null | cut -f1))${reset}")
    done
    options+=("$new_text")
    # A pack that sets a world type wants new worlds made with it; otherwise its map is what it ships for.
    [[ -n "$pack_level_type" ]] && default=${#options[@]}
    echo "  ${dim}The pack comes with $( (( ${#pack_maps[@]} == 1 )) && echo "a map" || echo "${#pack_maps[@]} maps"). The server only loads the world folder, so pick what it should use.${reset}"
    choice=$(choose "Which world should the server use?" "$default" "${options[@]}")
    (( choice <= ${#pack_maps[@]} )) && chosen_map=${pack_maps[choice - 1]}
    return 0
}

# choose_modpack [source]: picks the pack (and its version), downloads it and decides how to set it up.
choose_modpack() {
    local f
    show_screen Modpack
    content=modpacks
    ensure_jq || exit 1
    ensure_tool unzip "Installing a modpack" || exit 1
    if [[ "$mode" == update ]]; then
        if [[ -n "$pack_project" ]]; then
            pack_title=$(sed -n 's/^pack_title=//p' .server-info)
            pack_choose_version
        else
            if [[ "$pack_kind" == cfclient ]]; then
                note "This server was set up from the CurseForge pack for players. Enter the file or download link of the ${bold}Server Pack${reset} to switch to it (recommended), or of a newer pack."
            else
                note "This pack was installed from a file. For the update, enter the new pack file or download link."
            fi
            old_pack_kind=$pack_kind
            pack_version_name=
        f=$(ask_path "File or download link") || { echo "  Nothing was changed."; exit 0; }
        pack_resolve "$f"
        fi
    else
        pack_resolve "$pack_source"
        show_screen Modpack
        [[ -n "$pack_project" ]] && pack_choose_version
    fi
    pack_tmp=$(mktemp -d)
    trap 'rm -rf "$pack_tmp"' EXIT
    while true; do
        pack_unpack
        analyze_pack
        name=$(pretty "$type")
        [[ "$pack_kind" == cfclient ]] || break
        echo
        note "This is the CurseForge pack for players, not the server pack. Its mods can only be downloaded through CurseForge's API."
        case $(choose "What do you want to do?" 1 \
            "Use the Server Pack instead ${dim}(on the pack's Files page: Server Pack, as a file or download link)${reset}" \
            "Set up with this pack ${dim}($name $version and the configs; you download the mods, list in mods-to-download.txt)${reset}" \
            "Cancel") in
            1)
                pack_file= pack_url= pack_sha=
                f=$(ask_path "Server Pack file or download link") || continue
                pack_resolve "$f"
                [[ -n "$pack_project" ]] && pack_choose_version
                ;;
            2) break ;;
            *) exit 1 ;;
        esac
    done
    content_setup
    # Packs from a file or link: the file name tells the version, the pack's motd often its name.
    if [[ -z "$pack_version_name" && "$pack_origin" =~ ([0-9]+(\.[0-9]+)+) ]]; then
        pack_version_name=${BASH_REMATCH[1]}
    fi
    if [[ -z "$pack_title" ]]; then
        local hint
        hint=$(printf '%s\n' "${pack_properties[@]}" | sed -n 's/^motd=//p' | head -1)
        [[ -n "$hint" ]] || hint=$(sed -E 's/\.(zip|mrpack)$//; s/[-_ ]*v?[0-9]+(\.[0-9]+)+.*$//' <<< "$pack_origin")
        pack_title=$(ask "What is this modpack called? ${dim}(names the folder)${reset}" "${hint:-Modpack}")
    fi
    dir=$(folder_name "$pack_title" "$pack_version_name")
    file_name="$type-$version.jar"

    echo
    case $pack_kind in
        mrpack) echo "  ${green}✔${reset} ${bold}$pack_title${pack_version_name:+ $pack_version_name}${reset} ${dim}· $name $version${pinned_build:+ ($pinned_build)} · Modrinth pack, set up by this installer${reset}" ;;
        build) echo "  ${green}✔${reset} ${bold}$pack_title${pack_version_name:+ $pack_version_name}${reset} ${dim}· $name $version${pinned_build:+ ($pinned_build${loader_source:+, from $loader_source})} · server pack, set up by this installer${reset}" ;;
        wrap) echo "  ${green}✔${reset} ${bold}$pack_title${pack_version_name:+ $pack_version_name}${reset} ${dim}· Minecraft $version · started with the pack's own $pack_script${reset}" ;;
        cfclient) echo "  ${yellow}!${reset} ${bold}$pack_title${pack_version_name:+ $pack_version_name}${reset} ${dim}· $name $version · player pack, mods to download yourself${reset}" ;;
    esac
    (( ${#pack_properties[@]} )) && echo "  ${dim}Server settings from the pack: ${pack_properties[*]}${reset}"
    pack_find_maps
    [[ -n "$pack_own_gc" ]] && note "The pack brings its own Java memory settings, so Aikar's flags are turned off for it."
    echo
}

# Copies the pack's files into the server folder and remembers them in .pack-files (for updates and mods.sh).
# Files you made yourself (e.g. server.properties, the world) are never overwritten.
install_pack() {
    local -a src
    local dir_src rel dest map level list=$pack_tmp/files failed=$pack_tmp/failed path url sha running=0 done_count=0 total
    local -A old=()
    if [[ -f .pack-files ]]; then
        while IFS= read -r rel; do
            old[$rel]=1
            # Old mods go, the new pack brings its own.
            [[ "$rel" == *.jar ]] && rm -f "$rel"
        done < .pack-files
    fi
    if [[ "$old_pack_kind" == cfclient && "$pack_kind" != cfclient ]]; then
        # The mods downloaded by hand for the player pack: the new pack brings its own. Extra mods from mods.sh stay.
        local -A extra=()
        for rel in "${installed_file[@]}"; do
            extra[$rel]=1
        done
        mkdir -p mods-player-pack
        for rel in mods/*.jar; do
            [[ -f "$rel" && -z "${extra[${rel#mods/}]}" ]] && mv -f "$rel" mods-player-pack/
        done
        rm -f mods-to-download.txt .mods-unknown
        note "The mods you downloaded for the player pack were moved to mods-player-pack/ (delete it once the server runs)."
    fi
    : > "$list"
    if [[ "$pack_kind" == mrpack ]]; then
        step "Downloading the mods of $pack_title..."
        : > "$failed"
        total=$(jq '[.files[] | select((.env.server // "required") != "unsupported")] | length' "$pack_root/modrinth.index.json")
        while IFS=$'\t' read -r path url sha; do
            # The paths come from the internet: never write outside the server folder.
            if [[ "$path" == /* || "$path" == *..* ]]; then
                echo "  ${red}✖${reset} skipped unsafe path $path"
                continue
            fi
            echo "$path" >> "$list"
            mkdir -p "$(dirname "$path")"
            (
                wget -q -U "$user_agent" -O "$path" "$url" && [[ "$(sha512sum "$path" | cut -d' ' -f1)" == "$sha" ]] \
                    || { rm -f "$path"; echo "$path" >> "$failed"; }
            ) &
            if (( ++running >= 8 )); then
                wait -n
                (( running-- ))
                printf '\r  %s/%s ' $(( ++done_count )) "$total"
            fi
        done < <(jq -r '.files[] | select((.env.server // "required") != "unsupported") | [.path, .downloads[0], .hashes.sha512] | @tsv' "$pack_root/modrinth.index.json")
        wait
        printf '\r  %s/%s\n' "$total" "$total"
        if [[ -s "$failed" ]]; then
            echo "  ${red}✖${reset} These files could not be downloaded:"
            sed 's/^/      /' "$failed"
            confirm "Continue without them?" n || exit 1
        fi
    elif [[ "$pack_kind" == cfclient ]]; then
        write_cf_mod_list
    fi
    mapfile -t src < <(pack_sources)

    step "Copying the files of $pack_title..."
    for dir_src in "${src[@]}"; do
        [[ -d "$dir_src" ]] || continue
        while IFS= read -r rel; do
            rel=${rel#./}
            dest=$rel
            # The pack's maps (saves/<map>/, world/) are copied below, and only the chosen one.
            for map in "${pack_maps[@]}"; do
                [[ "$dir_src/$rel" == "$map"/* ]] && continue 2
            done
            # The pack's own scripts must not replace this installer's tools.
            case $dest in
                start.sh|update.sh|backup.sh|mods.sh) dest="pack-$dest" ;;
                eula.txt) continue ;;
            esac
            if [[ -e "$dest" && -z "${old[$dest]}" ]] && ! grep -qxF "$dest" "$list"; then
                continue # made by you, e.g. server.properties or the world
            fi
            mkdir -p "$(dirname "$dest")"
            cp -f "$dir_src/$rel" "$dest"
            echo "$dest" >> "$list"
        done < <(cd "$dir_src" && find . -type f)
    done
    [[ "$pack_script" == start.sh ]] && pack_script=pack-start.sh
    [[ -n "$pack_script" ]] && chmod +x "$pack_script" 2>/dev/null
    sort -u "$list" > .pack-files
    # All the pack's maps are kept unchanged in pack-maps/, so worlds.sh can start a world from them later.
    # They belong to the pack: an update replaces them with the new pack's maps.
    for map in "${pack_maps[@]}"; do
        rel=pack-maps/${map##*/}
        [[ -e "$rel" && -z "${old[$rel/level.dat]}" ]] && continue # not from the pack
        rm -rf -- "$rel"
        mkdir -p pack-maps
        cp -r "$map" "$rel" && rm -f "$rel/session.lock"
        (cd "$rel" && find . -type f) | sed "s|^\./|$rel/|" >> .pack-files
    done
    sort -u -o .pack-files .pack-files
    # The chosen map becomes the server's world. It is yours from now on: updates never touch it.
    if [[ -n "$chosen_map" ]]; then
        level=$(sed -n 's/^level-name=//p' server.properties 2>/dev/null | tr -d '\r')
        [[ -n "$level" ]] || level=$(printf '%s\n' "${pack_properties[@]}" "${settings[@]}" | sed -n 's/^level-name=//p' | tail -1)
        level=${level:-world}
        if [[ -e "$level" ]]; then
            note "There is already a world in $level/, so the map $(map_name "$chosen_map") was not copied."
        else
            step "Setting up the map $(map_name "$chosen_map") as the world..."
            cp -r "$chosen_map" "$level" || error "The map could not be copied."
            # Data of the single-player session, useless on a server.
            rm -f "$level/session.lock"
        fi
    fi
}

# CurseForge player packs only name their mods by number; modlist.html has names and links.
write_cf_mod_list() {
    {
        echo "# Mods of $pack_title${pack_version_name:+ $pack_version_name} for the server. Download each one for $name $version"
        echo "# from its page (Files tab) and put it into mods/. Mods only for players can be left out."
        if [[ -f "$pack_root/modlist.html" ]]; then
            grep -o '<a href="[^"]*">[^<]*</a>' "$pack_root/modlist.html" | sed -E 's|<a href="([^"]*)">([^<]*)</a>|\2  \1|'
        else
            jq -r '.files[] | "project \(.projectID), file \(.fileID)"' "$pack_root/manifest.json"
        fi
    } > mods-to-download.txt
}

# ---------------------------------------------------------------- worlds (worlds.sh)

# The server plays the world named by level-name in server.properties. Every world is a folder here
# (Spigot adds <name>_nether and <name>_the_end), so switching worlds only changes level-name.

# The world the server plays.
active_world() {
    local level
    level=$(sed -n 's/^level-name=//p' server.properties 2>/dev/null | tr -d '\r')
    echo "${level:-world}"
}

# world_parts <name>: the world's folders that exist (with Spigot's nether and end).
world_parts() {
    local d
    for d in "$1" "$1_nether" "$1_the_end"; do
        [[ -d "$d" ]] && echo "$d"
    done
    return 0
}

# world_info <name>: size and when it was last played, e.g. "12M, played 2026-12-20".
world_info() {
    local size
    size=$(world_parts "$1" | tr '\n' '\0' | xargs -0 -r du -sch 2>/dev/null | tail -1 | cut -f1)
    if [[ -f "$1/level.dat" ]]; then
        echo "${size:-0}, played $(date -r "$1/level.dat" +%Y-%m-%d)"
    else
        echo "${size:-0}"
    fi
}

# backup_info <file>: e.g. backups/2026-12-21_10-00-00_fabric-1.21.4.tar.gz -> "2026-12-21 10:00 · Fabric 1.21.4 · 30M"
backup_info() {
    local base=${1##*/} when what=
    base=${base%.tar.gz}
    when="${base:0:10} ${base:11:2}:${base:14:2}"
    if [[ "${base:20}" =~ ^([a-z]+)-(.+)$ ]]; then
        what=" · $(pretty "${BASH_REMATCH[1]}") ${BASH_REMATCH[2]}"
    fi
    echo "$when$what · $(du -h "$1" | cut -f1)"
}

# ask_world_name <default>: asks for the name of a new world folder that does not exist yet.
ask_world_name() {
    local reply
    while true; do
        reply=$(ask_valid "Name of the world ${dim}(its folder name)${reset}" "$1" '^[A-Za-z0-9][A-Za-z0-9._ -]*$' \
            "Please use letters, numbers, spaces, dots, - and _")
        if [[ -e "$reply" ]]; then
            echo "    ${yellow}There is already a folder called $reply.${reset}" >&2
        else
            echo "$reply"
            return
        fi
    done
}

# free_name <name>: the name, or name-2, name-3, ... if a folder with that name exists.
free_name() {
    local i=2 name=$1
    while [[ -e "$name" ]]; do
        name="$1-$(( i++ ))"
    done
    echo "$name"
}

# Offers a backup of the current world, e.g. before it is replaced. Returns 1 if you want to stop.
offer_backup() {
    [[ -d "$(active_world)" ]] || return 0
    confirm "Back up the current world ($(active_world)) first?" y || return 0
    ./backup.sh || confirm "The backup did not work. Continue anyway?" n
}

use_world() {
    set_property "level-name=$1"
    world_message="${green}✔${reset} The server now plays ${bold}$1${reset}."
}

# Creates a new world: the server generates it on its next start.
new_world() {
    local level seed type_text=
    offer_backup || return
    level=$(ask_world_name "$(free_name world)")
    seed=$(ask "World seed" "random")
    [[ "$seed" == random ]] && seed=
    set_property "level-seed=$seed"
    use_world "$level"
    type_text=$(sed -n 's/^level-type=//p' server.properties | tr -d '\r')
    [[ "${type_text,,}" =~ ^(|default|normal|minecraft:normal)$ ]] && type_text= || type_text=" as a $(level_type_text "$type_text") world"
    world_message+=" The server creates it$type_text on its next start. The old world is kept as a folder."
}

# extract_backup <file> <name>: unpacks a backup as the world <name> (its nether and end folders too).
extract_backup() {
    local tmp base d
    tmp=$(mktemp -d ./.restore.XXXXXX) || return 1
    if ! tar -xzf "$1" -C "$tmp"; then
        rm -rf -- "$tmp"
        note "The backup could not be unpacked."
        return 1
    fi
    # The main world is the folder whose name the others start with (world, world_nether, world_the_end).
    base=$(cd "$tmp" && find . -mindepth 2 -maxdepth 2 -name level.dat | sed 's|^\./||; s|/level.dat$||' | awk '{ print length, $0 }' | sort -n | head -1 | cut -d' ' -f2-)
    if [[ -z "$base" ]]; then
        rm -rf -- "$tmp"
        note "There is no world in this backup."
        return 1
    fi
    for d in "$tmp/$base" "$tmp/${base}_nether" "$tmp/${base}_the_end"; do
        [[ -d "$d" ]] && mv "$d" "$2${d#"$tmp/$base"}"
    done
    rm -rf -- "$tmp"
}

# Restores a backup: in place of the current world, or as a separate world.
restore_backup() {
    local file=$1 level current
    current=$(active_world)
    case $(choose "Restore this backup how?" 1 \
        "In place of the current world ${dim}($current is replaced)${reset}" \
        "As a separate world ${dim}($current is kept)${reset}" \
        "Back") in
        1)
            offer_backup || return
            confirm "Delete the current world $current and restore the backup?" n || return
            rm -rf -- "$current" "${current}_nether" "${current}_the_end"
            extract_backup "$file" "$current" || return
            world_message="${green}✔${reset} Restored the backup into ${bold}$current${reset}."
            ;;
        2)
            level=$(ask_world_name "$(free_name "restored-${file:8:10}")")
            extract_backup "$file" "$level" || return
            world_message="${green}✔${reset} Restored the backup as ${bold}$level${reset}."
            if confirm "Play $level now?" y; then
                use_world "$level"
                world_message="${green}✔${reset} Restored the backup as ${bold}$level${reset}, the server now plays it."
            fi
            ;;
    esac
}

# Starts a new world from a map of the modpack (pack-maps/ stays unchanged for the next time).
use_pack_map() {
    local map=$1 level
    offer_backup || return
    level=$(ask_world_name "$(free_name "$(folder_name "$(map_name "$map")")")")
    cp -r "$map" "$level" || { note "The map could not be copied."; return; }
    use_world "$level"
    world_message+=" ${dim}(a fresh copy of the map $(map_name "$map"))${reset}"
}

# worlds.sh: lists the worlds, the pack's maps and the backups, and lets you switch, restore or create one.
manage_worlds() {
    local current d level kinds=() paths=() texts=() choice i
    cd "$(dirname "$0")" || exit 1
    [[ -f start.sh ]] || error "There is no server in $PWD (start.sh is missing)."
    read_server_info
    version=$old_version
    name=${type:+$(pretty "$type")}
    world_message=
    while true; do
        show_screen Worlds
        server_running && error "The server is running. Please stop it first (type \"stop\" in its console)."
        current=$(active_world)
        kinds=() paths=() texts=()

        section "Worlds"
        i=0
        [[ -f "$current/level.dat" ]] || {
            kinds+=(none) paths+=("$current")
            texts+=("$current  ${green}(playing)${reset} ${dim}· not created yet, the server makes it on its next start${reset}")
        }
        for d in */; do
            d=${d%/}
            [[ -f "$d/level.dat" ]] || continue
            [[ "$d" =~ ^(.+)_(nether|the_end)$ && -d "${BASH_REMATCH[1]}" ]] && continue
            kinds+=(world) paths+=("$d")
            if [[ "$d" == "$current" ]]; then
                texts+=("$d  ${green}(playing)${reset} ${dim}· $(world_info "$d")${reset}")
            else
                texts+=("$d ${dim}· $(world_info "$d")${reset}")
            fi
        done
        for (( ; i < ${#texts[@]}; i++ )); do
            printf '    %s%2d%s  %s\n' "$accent" $(( i + 1 )) "$reset" "${texts[i]}"
        done

        if compgen -G 'pack-maps/*/level.dat' > /dev/null; then
            echo
            section "Maps from the modpack"
            for d in pack-maps/*/; do
                d=${d%/}
                [[ -f "$d/level.dat" ]] || continue
                kinds+=(map) paths+=("$d")
                texts+=("$(map_name "$d") ${dim}· $(du -sh "$d" | cut -f1)${reset}")
            done
            for (( ; i < ${#texts[@]}; i++ )); do
                printf '    %s%2d%s  %s\n' "$accent" $(( i + 1 )) "$reset" "${texts[i]}"
            done
        fi

        echo
        section "Backups"
        for d in $(ls -1 backups/*.tar.gz 2>/dev/null | sort -r); do
            kinds+=(backup) paths+=("$d")
            texts+=("$(backup_info "$d")")
        done
        if (( i == ${#texts[@]} )); then
            echo "    ${dim}none yet (./backup.sh makes one)${reset}"
        fi
        for (( ; i < ${#texts[@]}; i++ )); do
            printf '    %s%2d%s  %s\n' "$accent" $(( i + 1 )) "$reset" "${texts[i]}"
        done

        echo
        printf '    %s%2s%s  %s\n' "$accent" n "$reset" "Create a new world" "$accent" b "$reset" "Back up the current world" "$accent" q "$reset" "Quit"
        echo
        [[ -n "$world_message" ]] && echo "  $world_message" && echo
        world_message=
        read -rp "  ${accent}?${reset} ${bold}Choose a number or letter${reset} ${dim}[q]${reset} " choice
        echo
        case ${choice,,} in
            ''|q) exit 0 ;;
            n) new_world; continue ;;
            b)
                ./backup.sh && world_message="${green}✔${reset} Backed up."
                read -rp "  ${dim}Press Enter to go on${reset} "
                continue
                ;;
        esac
        if [[ ! "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#texts[@]} )); then
            world_message="${yellow}Please enter one of the numbers or letters.${reset}"
            continue
        fi
        d=${paths[choice - 1]}
        case ${kinds[choice - 1]} in
            none) world_message="The server plays $d already; it is created on the next start." ;;
            world)
                if [[ "$d" == "$current" ]]; then
                    world_message="The server plays $d already."
                    continue
                fi
                case $(choose "$d" 1 "Play this world" "Delete it" "Back") in
                    1) use_world "$d" ;;
                    2)
                        if confirm "Delete $d for good? ${dim}($(world_parts "$d" | tr '\n' ' '))${reset}" n; then
                            mapfile -t level < <(world_parts "$d")
                            rm -rf -- "${level[@]}"
                            world_message="Deleted $d."
                        fi
                        ;;
                esac
                ;;
            map)
                case $(choose "$(map_name "$d")" 1 "Start a new world from this map" "Back") in
                    1) use_pack_map "$d" ;;
                esac
                ;;
            backup)
                case $(choose "Backup $(backup_info "$d")" 1 "Restore it" "Delete it" "Back") in
                    1) restore_backup "$d" ;;
                    2) confirm "Delete this backup for good?" n && rm -f -- "$d" && world_message="Deleted $d." ;;
                esac
                ;;
        esac
    done
}

# ---------------------------------------------------------------- crash diagnosis

# The loop at the end of start.sh: restarts after crashes (if wanted), explains every crash with diagnose.sh,
# and stops restarting when the server keeps crashing right after the start.
start_loop_text() {
    local text
    text=$(cat <<'EOF'
fails=0
while true; do
    touch .server-started
    @COMMAND@
    code=$?
    # A crash: an exit code other than 0 (stop), 130/143 (Ctrl+C or kill), or a new crash report.
    crashed=false
    if (( code != 0 && code != 130 && code != 143 )) || [[ -n "$(find crash-reports -name 'crash-*.txt' -newer .server-started 2>/dev/null)" ]]; then
        crashed=true
        [[ -x diagnose.sh ]] && ./diagnose.sh --after-start --code "$code"
    fi
    # Remembers the mods of every successful start, so diagnose.sh can show what changed since.
    if [[ logs/latest.log -nt .server-started ]] && grep -q 'Done (' logs/latest.log; then
        ls -1 mods plugins 2>/dev/null | grep '\.jar$' > .last-good-start
    fi
    if [[ "$crashed" != true || "$auto_restart" != true ]]; then
        exit $code
    fi
    if (( $(date +%s) - $(stat -c %Y .server-started) < 120 )); then
        (( fails++ ))
    else
        fails=0
    fi
    if (( fails >= 3 )); then
        echo "The server crashed 3 times right after starting, so it is not restarted again. Fix the problem above first."
        exit $code
    fi
    echo "Restarting in 10 seconds, press Ctrl+C to cancel..."
    sleep 10 || exit $code
done
EOF
)
    echo "${text//@COMMAND@/$1}"
}

# diagnose_suspect <mod id or jar>: sets suspect_text "Title (id) · file · where it came from" and suspect_file,
# and remembers the mods you added yourself and the pack's mods (for the tips).
diagnose_suspect() {
    local id=$1 file= jar key origin= title=
    if [[ "$id" == *.jar ]]; then
        file=${id##*/}
        id=
    else
        key=$(tr -d '_-' <<< "${id,,}")
        for jar in "$content"/*.jar; do
            [[ -f "$jar" ]] || continue
            if [[ "$(tr -d '_-' <<< "${jar##*/}" | tr '[:upper:]' '[:lower:]')" == *"$key"* ]]; then
                file=${jar##*/}
                break
            fi
        done
    fi
    if [[ -n "$file" ]]; then
        if grep -qxF "$content/$file" .pack-files 2>/dev/null; then
            origin="from the pack"
        elif title=$(awk -F'\t' -v f="$file" '$6 == f { print $3 }' .mods 2>/dev/null) && [[ -n "$title" ]]; then
            origin="added with mods.sh"
        else
            origin="added by you"
        fi
    fi
    suspect_file=$file suspect_origin=$origin suspect_name=${title:-${id:-$file}}
    if [[ -n "$title" && -n "$id" ]]; then
        suspect_text="$title ${dim}($id)${reset}"
    else
        suspect_text=${id:-$file}
    fi
    [[ -n "$file" && "$file" != "$suspect_text" ]] && suspect_text+="  ${dim}·${reset} $file"
    [[ -n "$origin" ]] && suspect_text+="  ${dim}·${reset} $origin"
}

# diagnose.sh [--after-start] [--code <exit code>]: explains the last crash from the crash report and the log.
diagnose() {
    local after= code= report= log= hs= text f line id need have port ram total changed count=0 width
    local suspect_text suspect_file suspect_origin suspect_name part
    local reasons=() tips=() suspect_ids=() lines=() own_suspects=() pack_suspects=()
    local -A seen=()
    while (( $# )); do
        case $1 in
            --after-start) after=1 ;;
            --code) code=$2; shift ;;
        esac
        shift
    done
    cd "$(dirname "$0")" || exit 1
    read_server_info
    [[ "$type" == spigot ]] && content=plugins || content=mods
    # Only files from this start (start.sh), or the newest ones (by hand).
    is_new() { [[ -f "$1" ]] && { [[ -z "$after" ]] || [[ "$1" -nt .server-started ]]; }; }
    f=$(ls -t crash-reports/crash-*.txt 2>/dev/null | head -1)
    is_new "$f" && report=$f
    f=$(ls -t hs_err_pid*.log 2>/dev/null | head -1)
    is_new "$f" && hs=$f
    is_new logs/latest.log && log=logs/latest.log
    text=$( { [[ -n "$report" ]] && cat "$report"; [[ -n "$log" ]] && tail -n 5000 "$log"; } | tr -d '\r')

    # ---- what went wrong
    if grep -q 'java.lang.OutOfMemoryError' <<< "$text"; then
        ram=$(sed -n 's/^ram="\([^"]*\)".*/\1/p' start.sh)
        total=$(awk '/MemTotal/ { printf "%d", $2 / 1048576 + 0.5 }' /proc/meminfo)
        reasons+=("The server ran out of memory (RAM ${ram:-?}).")
        tips+=("Give it more: change ${bold}ram=\"$ram\"${reset} at the top of start.sh. Modpacks usually need 6-10G, this PC has ${total}G.")
    fi
    if [[ "$code" == 137 ]]; then
        reasons+=("The server was killed by the system (exit code 137), usually because the PC itself ran out of memory.")
        tips+=("Give the server less RAM in start.sh, or close other programs. The RAM setting should leave 2-3G for the system.")
    fi
    if line=$(grep -m1 -oE 'class file version [0-9]+' <<< "$text"); then
        need=$(( ${line##* } - 44 ))
        have=$(grep -oE 'java-[0-9]+' start.sh | head -1)
        reasons+=("A mod needs Java $need, but the server runs Java ${have#java-}.")
        tips+=("That mod is made for a newer Minecraft version. Use the version of the mod for this Minecraft version.")
    fi
    if grep -qE 'FAILED TO BIND TO PORT|Address already in use' <<< "$text"; then
        port=$(sed -n 's/^server-port=//p' server.properties 2>/dev/null)
        reasons+=("Port ${port:-25565} is already in use.")
        tips+=("Is the server already running (in another terminal)? Otherwise change ${bold}server-port${reset} in server.properties.")
    fi
    if grep -q 'You need to agree to the EULA' <<< "$text"; then
        reasons+=("The Minecraft EULA was not accepted.")
        tips+=("Set ${bold}eula=true${reset} in eula.txt.")
    fi
    # NeoForge/Forge: "Mod ID: 'flywheel', Requested by: 'create', Expected range: '[1.0,)', Actual version: '[MISSING]'"
    while IFS= read -r line; do
        [[ "$line" =~ Mod\ ID:\ \'([^\']+)\',\ Requested\ by:\ \'([^\']+)\',\ Expected\ range:\ \'([^\']+)\',\ Actual\ version:\ \'([^\']+)\' ]] || continue
        reasons+=("${BASH_REMATCH[2]} needs ${BASH_REMATCH[1]} ${BASH_REMATCH[3]}, found: ${BASH_REMATCH[4]}")
        suspect_ids+=("${BASH_REMATCH[2]}")
    done < <(grep "Mod ID: '" <<< "$text" | sort -u | head -8)
    # NeoForge 1.20.2+: "Failure message: Create (create) requires Flywheel 1.0.0 or above" + "Currently, flywheel is not installed"
    while IFS= read -r line; do
        reasons+=("$line")
    done < <(grep -E '^\s*(Failure message|Currently,)' <<< "$text" | sed -E 's/^\s*(Failure message: )?//' | awk '!seen[$0]++' | head -8)
    # Fabric: the lines after "Some of your mods are incompatible..."
    while IFS= read -r line; do
        reasons+=("$line")
    done < <(awk '/incompatible with the game or each other|Incompatible mods found|incompatible mod set/ { on = 1; next }
        on && /^[[:space:]]+- / { sub(/^[[:space:]]+- /, ""); print; if (++n == 8) exit }' <<< "$text")
    if grep -qiE 'DuplicateModsFoundException|Found duplicate mods|duplicate mods' <<< "$text"; then
        reasons+=("The same mod is in the mods folder twice.")
        tips+=("Delete one of the files of the same mod (usually the older one).")
        while IFS= read -r f; do suspect_ids+=("$f"); done < <(grep -iA6 'duplicate mod' <<< "$text" | grep -oE '[^/ \\]+\.jar' | sort -u | head -6)
    fi
    if grep -qE 'invalid dist DEDICATED_SERVER|Attempted to load class net/minecraft/client|NoClassDefFoundError: net/minecraft/client|Environment type CLIENT' <<< "$text"; then
        reasons+=("A mod that only works in the game (client-only) is on the server.")
        tips+=("Remove the client-only mod from the server (e.g. minimaps, shaders, HUD or performance mods for players).")
    fi
    if grep -qE 'Mixin apply.*failed|MixinApplyError|InvalidMixinException|Mixin transformation of .* failed' <<< "$text"; then
        reasons+=("A mod failed to change the game's code (mixin error). Often two mods that don't work together, or a mod for another version.")
    fi
    if grep -qE 'A single server tick took|ServerHangWatchdog' <<< "$text"; then
        reasons+=("The server froze for longer than max-tick-time and its watchdog stopped it.")
        tips+=("Set ${bold}max-tick-time=180000${reset} in server.properties (or -1 to turn the watchdog off). Big modpacks freeze while generating new terrain: pre-generating with Chunky helps.")
    fi
    if grep -qE 'Failed to load level|Exception reading .*region|Failed to read level.dat|Couldn.t load chunk' <<< "$text"; then
        reasons+=("Some world data could not be read (damaged world).")
        tips+=("Restore a backup: stop the server, move the world folders away and run ${bold}tar -xzf backups/<backup file>${reset}.")
    fi
    if [[ -n "$hs" ]]; then
        reasons+=("Java itself crashed ($hs).")
        tips+=("This is rarely a mod. Try turning off optimized_flags in start.sh, or a lower RAM setting.")
    fi
    # Nothing known: the crash report's description and the first error, or the last errors in the log.
    if (( ${#reasons[@]} == 0 )); then
        if [[ -n "$report" ]]; then
            line=$(sed -n 's/^Description: //p' "$report" | head -1)
            [[ -n "$line" ]] && reasons+=("$line")
            line=$(grep -m1 -E '^[a-zA-Z0-9_.$]+(Exception|Error)' "$report")
            [[ -n "$line" ]] && reasons+=("$line")
            line=$(grep -m1 '^Caused by: ' "$report" | sed 's/^Caused by: //')
            [[ -n "$line" ]] && reasons+=("$line")
        elif [[ -n "$log" ]]; then
            while IFS= read -r line; do
                reasons+=("$line")
            done < <(grep -E '(/|\[)(ERROR|FATAL)\]' "$log" | tail -4 | sed -E 's/^\[[^]]*\] ?//')
        fi
    fi

    # ---- which mods
    while IFS= read -r line; do
        suspect_ids+=("$line")
    done < <(
        # "Suspected Mods: Create (create), Flywheel (flywheel)" or one mod per line below it
        awk '/^Suspected Mods?:/ { sub(/^Suspected Mods?: */, ""); if ($0 != "" && $0 != "NONE") print; on = 1; next }
            on && /^\t[^\t]/ { print; next } on { exit }' <<< "$text" | tr ',' '\n' | grep -oE '\(([a-z0-9_.-]+)\)' | tr -d '()'
        grep -oE -- '-- Mod loading issue for: [a-z0-9_.-]+' <<< "$text" | awk '{ print $NF }'
        grep -oE 'from mod [a-z0-9_.-]+' <<< "$text" | awk '{ print $NF }'
        grep -oE "Mod [Ff]ile: [^ ]*$content/[^ /]+\.jar" <<< "$text" | sed 's|.*/||'
    )
    for id in "${suspect_ids[@]}"; do
        [[ -n "$id" && -z "${seen[$id]}" && "$id" != minecraft && "$id" != neoforge && "$id" != forge ]] || continue
        seen[$id]=1
        diagnose_suspect "$id"
        # The same mod can be named by its ID and by its file.
        [[ -n "$suspect_file" && -n "${seen[file:$suspect_file]}" ]] && continue
        seen[file:$suspect_file]=1
        (( ++count > 6 )) && break
        lines+=("$(pad "Suspect" 10) $suspect_text")
        case $suspect_origin in
            "from the pack") pack_suspects+=("$suspect_name") ;;
            ?*) own_suspects+=("$suspect_name") ;;
        esac
    done

    # ---- what changed since the last successful start
    if [[ -f .last-good-start ]]; then
        changed=$(diff <(sort .last-good-start) <(ls -1 "$content" 2>/dev/null | grep '\.jar$' | sort) | sed -n 's/^> /+ /p; s/^< /− /p' | head -8 | paste -sd' ')
        [[ -n "$changed" ]] && lines+=("$(pad "Changed" 10) $(fit "$changed" $(( $(term_width) - 17 )))" "$(pad "" 10) ${dim}(mods added + or removed − since the last good start)${reset}")
    fi

    # ---- show it
    if (( ${#reasons[@]} == 0 )) && [[ -z "$report" ]]; then
        if [[ -z "$code" ]]; then
            echo "No crash found: there is no crash report${log:+ and no errors in $log}."
            return 0
        fi
        reasons+=("The server stopped with exit code $code, but left no crash report and no errors in the log.")
    fi
    echo
    f=()
    width=$(( $(term_width) - 6 ))
    for line in "${reasons[@]}"; do
        # Long reasons are wrapped, not cut.
        while IFS= read -r part; do
            f+=("$([[ ${#f[@]} -gt 0 && "$part" == "  "* ]] && echo " " || echo "${red}✖${reset}") ${part#  }")
        done < <(fold -s -w "$width" <<< "$line" | sed '2,$s/^/  /')
    done
    box "${red}${bold}The server crashed${reset}${code:+ ${dim}(exit code $code)${reset}}" "${f[@]}" "${lines[@]}" \
        ${report:+"$(pad "Report" 10) $report"} ${log:+"$(pad "Log" 10) $log"}
    (( ${#own_suspects[@]} )) && tips+=("You added ${bold}${own_suspects[*]}${reset} yourself: remove it with ./mods.sh (or move the file to mods-disabled/) and start again.")
    if (( ${#pack_suspects[@]} )) && [[ -n "$pack_kind" ]]; then
        tips+=("${pack_suspects[*]} is part of $pack_title: look for a newer pack version (./update.sh), or report it to the pack's makers with the crash report.")
    fi
    if (( ${#tips[@]} )); then
        echo
        section "What you can try"
        for line in "${tips[@]}"; do
            echo "    ${accent}•${reset} $line"
        done
    fi
    echo
}

# ---------------------------------------------------------------- Java

# Prints the Java major version a Minecraft version needs.
java_major() {
    local minor patch
    IFS=. read -r _ minor patch <<< "$1"
    if [[ "$1" != 1.* ]]; then
        echo 25 # year-based versions (26.1 and newer)
    elif (( minor <= 16 )); then
        echo 8
    elif (( minor < 20 || (minor == 20 && ${patch:-0} < 5) )); then
        echo 17
    else
        echo 21
    fi
}

# Downloads a portable Java (Eclipse Temurin JRE) for Minecraft version $1 into ./java-<major>/
# and sets $java_dir and $java. The system's own Java is never touched.
install_java() {
    local major arch
    major=$(java_major "$1")
    java_dir="java-$major"
    java="./$java_dir/bin/java"
    [[ -x "$java" ]] && return # already there from an earlier run
    case "$(uname -m)" in
        x86_64) arch=x64 ;;
        aarch64) arch=aarch64 ;;
        *) error "Unsupported CPU architecture $(uname -m)" ;;
    esac
    step "Downloading Java $major..."
    mkdir -p "$java_dir"
    wget -qO- $progress "https://api.adoptium.net/v3/binary/latest/$major/ga/linux/$arch/jre/hotspot/normal/eclipse" \
        | tar -xz --strip-components=1 -C "$java_dir" || error "Java could not be downloaded."
}

# ---------------------------------------------------------------- server types
# install_<type> <version>: downloads the server and calls finish_install with the java arguments for start.sh.

install_vanilla() {
    local meta_url server_url
    meta_url=$(fetch_json "$url_vanilla_manifest" | grep -o "\"id\":\"$1\",\"type\":\"release\",\"url\":\"[^\"]*\"" | cut -d'"' -f12)
    server_url=$(fetch_json "$meta_url" | grep -o '"server":{[^}]*}' | grep -o 'https://[^"]*')
    [[ -n "$server_url" ]] || error "Minecraft $1 has no server download."
    step "Downloading Vanilla $1..."
    wget -q $progress -O "$file_name" "$server_url" || error "Download failed."
    finish_install "-jar $file_name nogui"
}

install_spigot() {
    step "Downloading Spigot $1..."
    wget -q $progress -O "$file_name" "$url_spigot_cdn/spigot-$1.jar" || error "Download failed."
    step "Creating config files..."
    # Older Spigot versions (e.g. 1.12) do not know --initSettings; the files are then created on the first start.
    if ! "$java" -jar "$file_name" --initSettings > /dev/null 2>&1; then
        note "This version cannot create its config files in advance, they will be created on the first start."
    fi
    finish_install "-jar $file_name nogui"
}

# Prints the recommended Forge build for a Minecraft version, or the latest if there is no recommended one.
forge_build() {
    local promos build
    promos=$(fetch_json "$url_forge_promos") || return
    build=$(grep -o "\"$1-recommended\":\"[^\"]*\"" <<< "$promos" | cut -d'"' -f4)
    [[ -n "$build" ]] || build=$(grep -o "\"$1-latest\":\"[^\"]*\"" <<< "$promos" | cut -d'"' -f4)
    echo "$build"
}

install_forge() {
    local build installer
    build=${pinned_build:-$(forge_build "$1")}
    [[ -n "$build" ]] || error "Could not find a Forge build for $1."
    installer="forge-$1-$build-installer.jar"
    step "Downloading Forge $1-$build..."
    # Server packs often ship the installer already.
    [[ -f "$installer" ]] || wget -q $progress -O "$installer" "$url_forge_maven/$1-$build/$installer" || error "Download failed."
    step "Installing Forge (this can take a minute)..."
    "$java" -jar "$installer" --installServer > /dev/null || error "The Forge installer failed, see installer.log"
    rm -f "$installer"

    local args_file="libraries/net/minecraftforge/forge/$1-$build/unix_args.txt"
    if [[ -f "$args_file" ]]; then
        # Forge for 1.17+ has no server jar, it starts from an argument file.
        finish_install "@$args_file nogui"
    else
        local server_jar
        server_jar=$(ls forge-"$1"-"$build"*.jar 2>/dev/null | head -1)
        [[ -n "$server_jar" ]] || error "Could not find the Forge server jar."
        finish_install "-jar $server_jar nogui"
    fi
}

# Prints the newest stable NeoForge build for a Minecraft version, or the newest beta if there is no stable one.
neoforge_build() {
    local builds
    builds=$(neoforge_builds | awk -v mc="$1" '$1 == mc { print $2 }')
    grep -v -- -beta <<< "$builds" | tail -1 | grep . || tail -1 <<< "$builds"
}

install_neoforge() {
    local build installer
    build=${pinned_build:-$(neoforge_build "$1")}
    [[ -n "$build" ]] || error "Could not find a NeoForge build for $1."
    [[ "$build" == *-beta && -z "$pinned_build" ]] && note "There is no stable NeoForge for $1 yet, using the beta $build."
    installer="neoforge-$build-installer.jar"
    step "Downloading NeoForge $build..."
    [[ -f "$installer" ]] || wget -q $progress -O "$installer" "$url_neoforge_maven/$build/$installer" || error "Download failed."
    step "Installing NeoForge (this can take a minute)..."
    "$java" -jar "$installer" --installServer > /dev/null || error "The NeoForge installer failed, see installer.log"
    rm -f "$installer"

    local args_file="libraries/net/neoforged/neoforge/$build/unix_args.txt"
    [[ -f "$args_file" ]] || error "Could not find $args_file, the NeoForge install looks incomplete."
    finish_install "@$args_file nogui"
}

# Prints the newest stable version from a Fabric meta list (loader or installer).
fabric_latest() {
    fetch_json "$url_fabric_meta/$1" | grep -o '"version":"[^"]*","stable":true' | head -1 | cut -d'"' -f4
}

install_fabric() {
    local loader installer
    loader=${pinned_build:-$(fabric_latest loader)}
    installer=$(fabric_latest installer)
    [[ -n "$loader" && -n "$installer" ]] || error "Could not load the Fabric versions."
    step "Downloading Fabric $1 (loader $loader)..."
    # The Fabric server launcher downloads the Minecraft server itself on the first start.
    wget -q $progress -O "$file_name" "$url_fabric_meta/loader/$1/$loader/$installer/server/jar" || error "Download failed."
    finish_install "-jar $file_name nogui"
}

# ---------------------------------------------------------------- finishing

# set_property <key=value>: sets a line in server.properties, the server adds all other settings on its first start.
set_property() {
    local key=${1%%=*} line found= lines=()
    if [[ -f server.properties ]]; then
        while IFS= read -r line; do
            if [[ "$line" == "$key="* ]]; then
                lines+=("$1")
                found=1
            else
                lines+=("$line")
            fi
        done < server.properties
    fi
    [[ -n "$found" ]] || lines+=("$1")
    printf '%s\n' "${lines[@]}" > server.properties
}

generate_start_file() {
    local flags_on=$optimized_flags pack_line=
    [[ -n "$pack_own_gc" ]] && flags_on=false
    if [[ "$pack_kind" == wrap ]]; then
        generate_wrapped_start_file
        return
    fi
    if (( ${#pack_args[@]} )); then
        pack_line=$'# Java settings that came with the modpack\n'"pack_args=($(printf '%q ' "${pack_args[@]}"))"
    fi
    cat > start.sh <<EOF
#!/bin/bash
cd "\$(dirname "\$0")" || exit 1

# How much memory the server may use, e.g. 4G or 512M
ram="$ram"
# Restart the server after a crash (true/false)
auto_restart=$auto_restart
# Optimized Java settings for smoother performance, "Aikar's flags" (true/false)
optimized_flags=$flags_on
$pack_line

flags=()
if [[ "\$optimized_flags" == true ]]; then
    # https://mcflags.emc.gs, without G1RSetUpdatingPauseIntervalMillis (Java 21 and newer refuse to start with it)
    flags=(-XX:+UseG1GC -XX:+ParallelRefProcEnabled -XX:MaxGCPauseMillis=200 -XX:+UnlockExperimentalVMOptions
        -XX:+DisableExplicitGC -XX:+AlwaysPreTouch -XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=40
        -XX:G1HeapRegionSize=8M -XX:G1ReservePercent=20 -XX:G1HeapWastePercent=5 -XX:G1MixedGCCountTarget=4
        -XX:InitiatingHeapOccupancyPercent=15 -XX:G1MixedGCLiveThresholdPercent=90 -XX:SurvivorRatio=32
        -XX:+PerfDisableSharedMem -XX:MaxTenuringThreshold=1 -Dusing.aikars.flags=https://mcflags.emc.gs)
fi

# Installs the mods/plugins you added to mods.txt/plugins.txt or the folder yourself, and the mods they need.
[[ -x mods.sh ]] && ./mods.sh --sync

$(start_loop_text "./$java_dir/bin/java -Xms\$ram -Xmx\$ram \"\${flags[@]}\" \"\${pack_args[@]}\" $1")
EOF
    chmod +x start.sh
}

# Writes backup.sh; an existing one keeps its "keep" setting.
# start.sh for modpacks that must start with their own script: it gets this folder's Java and the RAM.
generate_wrapped_start_file() {
    local args=
    [[ "$pack_script" == run.sh ]] && args=" nogui" # Forge's run.sh passes it on to the server
    cat > start.sh <<EOF
#!/bin/bash
cd "\$(dirname "\$0")" || exit 1

# How much memory the server may use, e.g. 4G or 512M
ram="$ram"
# Restart the server after a crash (true/false)
auto_restart=$auto_restart

# This modpack starts with its own script, $pack_script. It gets the Java from this folder and the RAM from above.
export JAVA_HOME="\$PWD/$java_dir"
export PATH="\$JAVA_HOME/bin:\$PATH"
$(printf '%s\n' "${pack_env[@]}")
if [[ -f user_jvm_args.txt ]]; then
    sed -i -E '/^-Xm[xs]/d' user_jvm_args.txt
    printf -- '-Xms%s\n-Xmx%s\n' "\$ram" "\$ram" >> user_jvm_args.txt
fi
[[ -f variables.txt ]] && sed -i -E "s/-Xm([xs])[0-9]+[MmGg]?/-Xm\\1\$ram/g" variables.txt

# Installs the mods/plugins you added to mods.txt/plugins.txt or the folder yourself, and the mods they need.
[[ -x mods.sh ]] && ./mods.sh --sync

$(start_loop_text "bash \"./$pack_script\"$args")
EOF
    chmod +x start.sh
}

generate_backup_file() {
    local keep
    keep=$(sed -n 's/^keep=\([0-9]*\)$/\1/p' backup.sh 2>/dev/null)
    cat > backup.sh <<'EOF'
#!/bin/bash
# Backs up the world into the backups/ folder and keeps only the newest backups.
# To restore one: stop the server, delete the world folders and run
#   tar -xzf backups/<backup file>
cd "$(dirname "$0")" || exit 1

# How many backups to keep (the oldest ones are deleted)
keep=3

level=$(sed -n 's/^level-name=//p' server.properties 2>/dev/null)
level=${level:-world}
worlds=()
for world in "$level" "${level}_nether" "${level}_the_end"; do
    [[ -d "$world" ]] && worlds+=("$world")
done
if (( ${#worlds[@]} == 0 )); then
    echo "There is no world to back up yet, start the server once first."
    exit 1
fi

# A backup while the server is running can catch the world in the middle of saving.
here=$(pwd -P)
for pid in $(pgrep -u "$(id -u)" java 2>/dev/null); do
    if [[ "$(readlink "/proc/$pid/cwd")" == "$here" ]]; then
        echo "The server is running, so the backup might be incomplete."
        echo "For a safe backup, stop the server first (or type save-off and save-all in its console, and save-on afterwards)."
        read -rp "Back up anyway? [y/N] " answer
        [[ "${answer,,}" == y* ]] || exit 1
        break
    fi
done

# The name includes the Minecraft version, so after an update you know which version a backup belongs to.
type=$(sed -n 's/^type=//p' .server-info 2>/dev/null)
version=$(sed -n 's/^version=//p' .server-info 2>/dev/null)
mkdir -p backups
file="backups/$(date +%Y-%m-%d_%H-%M-%S)${version:+_$type-$version}.tar.gz"
echo "Backing up ${worlds[*]}..."
if ! tar -czf "$file" "${worlds[@]}"; then
    rm -f "$file"
    echo "The backup failed."
    exit 1
fi
echo "Saved $file (${version:+${type^} $version, }$(du -h "$file" | cut -f1))"

# Delete all but the newest $keep backups (the file names sort by date).
ls -1 backups/*.tar.gz | sort -r | tail -n +$(( keep + 1 )) | while read -r old; do
    rm -f "$old" && echo "Deleted the old backup $old"
done
EOF
    [[ -n "$keep" ]] && sed -i "s/^keep=3$/keep=$keep/" backup.sh
    chmod +x backup.sh
}

# Copies this script into the server folder as update.sh, worlds.sh, diagnose.sh and update-tools.sh, and as
# mods.sh for servers with mods or plugins. A copy is never written onto itself while it runs.
copy_tools() {
    local tool tools=(update.sh diagnose.sh worlds.sh update-tools.sh)
    [[ "$type" != vanilla ]] && tools+=(mods.sh)
    for tool in "${tools[@]}"; do
        if [[ ! "$script_path" -ef "$tool" ]]; then
            install_copy "$script_path" "$tool"
        fi
    done
}

# Writes the admins into ops.json (ops.txt before Minecraft 1.7.6). An existing list is never overwritten.
write_ops() {
    local entry separator= minor patch
    (( ${#admins[@]} )) || return
    IFS=. read -r _ minor patch <<< "$version"
    if [[ "$version" == 1.* ]] && (( minor < 7 || (minor == 7 && ${patch:-0} < 6) )); then
        printf '%s\n' "${admins[@]#* }" >> ops.txt
    elif [[ -f ops.json ]]; then
        note "ops.json already exists, so no admins were added. Use /op <name> in the server console instead."
    else
        {
            echo "["
            for entry in "${admins[@]}"; do
                printf '%s  {"uuid": "%s", "name": "%s", "level": 4, "bypassesPlayerLimit": false}' \
                    "$separator" "${entry%% *}" "${entry#* }"
                separator=$',\n'
            done
            printf '\n]\n'
        } > ops.json
    fi
}

# Prints the server's port from server.properties (25565 if not set).
server_port() {
    local port
    port=$(sed -n 's/^server-port=//p' server.properties 2>/dev/null)
    echo "${port:-25565}"
}

# If ufw or firewalld is active, offers to open the server port (with sudo).
open_firewall() {
    local firewall port sudo=sudo
    [[ $EUID -eq 0 ]] && sudo=
    if command -v ufw > /dev/null && grep -qs '^ENABLED=yes' /etc/ufw/ufw.conf; then
        firewall=ufw
    elif systemctl is-active --quiet firewalld 2>/dev/null; then
        firewall=firewalld
    else
        return
    fi
    port=$(server_port)
    note "Your firewall ($firewall) is active and may block other players from joining."
    confirm "Open port $port (TCP) in the firewall? (uses sudo)" y || { echo; return; }
    case $firewall in
        ufw) $sudo ufw allow "$port/tcp" > /dev/null ;;
        firewalld) $sudo firewall-cmd --quiet --permanent --add-port="$port/tcp" && $sudo firewall-cmd --quiet --reload ;;
    esac && echo "  ${green}✔${reset} Port $port is open" \
        || note "The port could not be opened, players outside this PC may not be able to join."
    echo
}

# Shows the addresses players type into Minecraft (Multiplayer → Add Server).
show_connect_info() {
    local port lan public suffix= lines=()
    port=$(server_port)
    [[ "$port" != 25565 ]] && suffix=":$port"
    lan=$(ip route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }')
    public=$(wget -qO- --timeout=5 https://api.ipify.org 2>/dev/null)

    lines+=("${dim}Minecraft → Multiplayer → Add Server${reset}")
    lines+=("This PC        ${bold}localhost$suffix${reset}")
    [[ -n "$lan" ]] && lines+=("Same network   ${bold}$lan$suffix${reset}")
    if [[ -n "$public" ]]; then
        lines+=("Internet       ${bold}$public$suffix${reset}")
        lines+=("               ${dim}forward port $port (TCP) in your router first${reset}")
    fi
    box "How to connect" "${lines[@]}"
    echo
}

# $1: what goes after the RAM flags on the java command line in start.sh
finish_install() {
    local setting width lines=() tools="start.sh  update.sh  backup.sh  worlds.sh  diagnose.sh" i
    show_screen Done
    for (( i = ${install_notes_from:-0}; i < ${#notes[@]}; i++ )); do
        echo "  ${yellow}!${reset} ${notes[i]}"
    done
    (( ${#notes[@]} > ${install_notes_from:-0} )) && echo
    # The pack's defaults only for a new server.properties, like the pack's own script does it.
    if [[ ! -f server.properties ]]; then
        for setting in "${pack_properties[@]}"; do
            set_property "$setting"
        done
    fi
    for setting in "${settings[@]}"; do
        set_property "$setting"
    done
    write_ops
    generate_start_file "$1"
    generate_backup_file
    printf 'type=%s\nversion=%s\n' "$type" "$version" > .server-info
    if [[ -n "$pack_kind" ]]; then
        printf 'pack_title=%s\npack_project=%s\npack_version_id=%s\npack_version_name=%s\npack_kind=%s\npack_script=%s\n' \
            "$pack_title" "$pack_project" "$pack_version_id" "$pack_version_name" "$pack_kind" "$pack_script" >> .server-info
    fi
    copy_tools
    [[ "$type" != vanilla && -z "$skip_content" ]] && sync_content

    if [[ "$mode" == update ]]; then
        # The old server jar and Java are not needed any more.
        [[ -n "$old_version" && "$old_version" != "$version" ]] && rm -f "$type-$old_version.jar"
        [[ "$old_java_dir" =~ ^java-[0-9]+$ && "$old_java_dir" != "$java_dir" ]] && rm -rf "./$old_java_dir"
    fi

    width=$(term_width)
    [[ "$type" != vanilla ]] && tools+="  mods.sh"
    lines+=("Folder         $(fit "$PWD" $(( width - 19 )))")
    if [[ -n "$pack_kind" ]]; then
        if [[ "$pack_kind" == wrap ]]; then
            lines+=("Runs on        Minecraft $version ${dim}· started with the pack's own $pack_script${reset}")
        else
            lines+=("Runs on        $name $version${pinned_build:+ ${dim}($pinned_build)${reset}}")
        fi
        lines+=("Pack mods      $(grep -c "^$content/.*\.jar$" .pack-files 2>/dev/null)")
        if [[ -n "$chosen_map" ]]; then
            lines+=("World          map $(map_name "$chosen_map") ${dim}(from the pack)${reset}")
        elif [[ -n "$pack_level_type" && "$mode" != update ]]; then
            lines+=("World          new $(level_type_text "$pack_level_type")")
        fi
    fi
    lines+=("Java           ${java_dir#java-}  ${dim}·${reset}  RAM $ram  ${dim}·${reset}  Auto-restart $([[ $auto_restart == true ]] && echo on || echo off)")
    (( ${#admins[@]} )) && lines+=("Admins         $(fit "${admins[*]#* }" $(( width - 19 )))")
    (( ${#installed_file[@]} )) && lines+=("$(pad "$content_title" 15)${#installed_file[@]} ${dim}(list in $content.txt)${reset}")
    lines+=("Tools          ${bold}$tools${reset}")
    lines+=("${dim}RAM, auto-restart and Java settings are at the top of start.sh${reset}")
    lines+=("${dim}New versions of these tools: ./update-tools.sh${reset}")
    if [[ -n "$pack_kind" ]]; then
        box "${green}✔${reset}${bold} $pack_title${pack_version_name:+ $pack_version_name} $([[ "$mode" == update ]] && echo updated || echo installed)" "${lines[@]}"
        echo
        echo "  ${bold}Players need the same pack${reset} ($pack_title${pack_version_name:+ $pack_version_name}) in their launcher, e.g. the Modrinth App, Prism Launcher or the CurseForge app."
        [[ "$pack_kind" == cfclient ]] && echo "  ${yellow}Before the first start:${reset} download the mods listed in ${bold}mods-to-download.txt${reset} into mods/."
    else
        box "${green}✔${reset}${bold} $name $version $([[ "$mode" == update ]] && echo updated || echo installed)" "${lines[@]}"
    fi
    echo
    show_client_hint
    [[ "$mode" == update ]] || open_firewall
    show_connect_info
    section "To start it later"
    [[ -n "$separate_folder" ]] && echo "    cd $dir"
    echo "    ./start.sh"
    echo "    ${dim}or from anywhere: $PWD/start.sh${reset}"
    echo

    if confirm "Start the server now?" y; then
        echo
        step "Starting $name $version... ${dim}(type \"stop\" to stop it)${reset}"
        exec ./start.sh
    fi
    exit 0
}

# ---------------------------------------------------------------- run

# Interactive runs look for a newer installer first (sync and diagnose run from start.sh: no waiting there).
[[ "$mode" =~ ^(|update|mods|worlds)$ && -t 0 && "$1" != --list ]] && check_self_update

case $mode in
    self|tools) self_update ;;
    diagnose)
        diagnose "$@"
        exit 0
        ;;
    worlds) manage_worlds ;;
    sync) sync_folder ;;
    mods)
        manage_content
        ;;
    update)
        choose_server
        prepare_update
        ;;
    *)
        choose_server
        ask_questions
        optimized_flags=true
        show_screen Install
        ;;
esac
install_notes_from=${#notes[@]}
install_java "$version"
if [[ -n "$pack_kind" ]]; then
    install_pack
    [[ "$pack_kind" == wrap ]] && finish_install ""
fi
"install_$type" "$version"
