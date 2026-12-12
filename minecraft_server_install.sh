#!/bin/bash
. /etc/os-release
distro=$ID
url_spigot="https://cdn.getbukkit.org/spigot/spigot-$2.jar"
url_forge=""
type="spigot"
dir="$type-$2"
file_name="$dir.jar"

if [[ "$distro" != "arch" && "$distro" != "ubuntu" && "$distro" != "debian" ]]; then
    echo "You are using an unsupported distribution"
    exit 1
fi

if [[ $EUID -ne 0 ]]; then
    echo "This script must be run with root-privileges."
    exit 1
fi

# Anything newer than this file was created by this script (used by fix_ownership).
start_marker=$(mktemp)
trap 'rm -f "$start_marker"' EXIT

if ! command -v wget >/dev/null;then
    echo "Detected that wget is not installed.."
    sleep 1s
    if [[ "$distro" == "arch" ]]; then
        pacman -Sy wget --noconfirm
        clear
    elif [[ "$distro" == "ubuntu" || "$distro" == "debian" ]]; then
        apt-get update && apt-get install wget -y
        clear
    fi
fi

install_java() {
    echo "Installing Java..."
    if [[ "$distro" == "arch" ]]; then
        # Arch does not support partial upgrades, so -Syu is required here.
        pacman -Syu --needed jre-openjdk-headless --noconfirm > /dev/null 2>&1
    elif [[ "$distro" == "ubuntu" || "$distro" == "debian" ]]; then
        # shortcut: Java 21 is not in Debian 12 (bookworm); needs Debian 13+ or Ubuntu 22.04+.
        apt-get update > /dev/null 2>&1 && apt-get install openjdk-21-jre-headless -y > /dev/null 2>&1
    fi || { echo "Error: Java could not be installed."; exit 1; }
}

is_yes() {
    [[ "${1,,}" == y* ]]
}

question_folder_eula() {
    echo "Would you like to install the server into a separate folder? [Yes/No]"
    read folder_answer
    if is_yes "$folder_answer"; then
        mkdir -p "$dir"
        cd "$dir" || exit 1
    fi
    echo "Do you agree to the Minecraft-EULA? [Yes/No]"
    read answer
    if is_yes "$answer"; then
        echo "eula=true" > eula.txt
    else
        echo "You need to accept the Minecraft-EULA to host a minecraft server"
        exit 1
    fi
}

install_spigot() {
    if wget -q --spider "$url_spigot"; then
        question_folder_eula
        install_java
        echo "Downloading the Spigot Server..."
        echo "Please wait a moment"
        wget -q -O "$file_name" "$url_spigot" || { echo "Error: Download failed."; exit 1; }
        echo "Now Installing the Spigot Server..."
        sleep 1s
        install_server "$file_name"
    else
        echo "Error: Version $1 does not seem to be available for a spigot server."
        exit 1
    fi
}

install_forge() {
    if wget -q --spider "$url_forge"; then
        question_folder_eula
        install_java
        echo "Downloading the Forge Server..."
        echo "Please wait a moment"
        wget -q -O "$file_name" "$url_forge" || { echo "Error: Download failed."; exit 1; }
        echo "Now Installing the Forge Server..."
        sleep 1
        install_server "$file_name"
    else
        echo "Error: Version $1 does not seem to be available for a forge server."
        exit 1
    fi
}

install_server() {
    java -jar "$1" --initSettings
    generate_start_file
    fix_ownership
    echo "The Server was installed successfully"
    echo "Please use the command ./start.sh to start the server in the future"
    exit 0
}

generate_start_file() {
    cat > start.sh <<EOF
#!/bin/bash
max_ram="6G"
min_ram="2G"
java -Xmx\$max_ram -Xms\$min_ram -jar $file_name --nogui
EOF
    chmod +x start.sh
}

# Give the sudo user only what this script created, never the rest of the folder.
fix_ownership() {
    [[ -n "$SUDO_USER" ]] || return
    find . -mindepth 1 -maxdepth 1 -newer "$start_marker" -exec chown -R "$SUDO_USER": {} +
    if is_yes "$folder_answer"; then
        chown "$SUDO_USER": .
    fi
}

case "$1" in
    -help)
        printf "Usage:\n"
        printf "minecraft_server_install.sh [options] [version]\n"
        printf "Options:\n"
        printf "  %-15s %s\n" "-help" "Shows this menu"
        printf "  %-15s %s\n" "-spigot" "Install a Spigot Server"
        printf "  %-15s %s\n" "-forge" "Install a Forge Server"
        exit 0
        ;;
    -spigot)
        if [[ -z "$2" ]]; then
            echo "You need to specify your preferred version of minecraft"
            exit 1
        fi
        install_spigot "$2"
        ;;
    -forge)
        echo "You selected Forge."
        # put your Forge install code here
        ;;
    *)
        echo "Unknown argument"
        echo "For help do:"
        echo "minecraft_server_install.sh -help"
        exit 1
        ;;
esac
