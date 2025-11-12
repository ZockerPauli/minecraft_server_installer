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

if ! command -v wget >/dev/null;then
    echo "Detected that wget is not installed.."
    sleep 1s
    if [[ "$distro" == "arch" ]]; then
        pacman -S wget --noconfirm
        clear
    elif [[ "$distro" == "ubuntu" || "$distro" == "debian" ]]; then
        apt-get install wget -y
        clear
    fi
fi

update_system() {
    if [[ "$distro" == "arch" ]]; then
        pacman -Syu --noconfirm > /dev/null 2>&1
        pacman -S jre-openjdk-headless --noconfirm > /dev/null 2>&1
    elif [[ "$distro" == "ubuntu" || "$distro" == "debian" ]]; then
        apt-get update > /dev/null 2>&1
        apt-get upgrade -y > /dev/null 2>&1
        apt-get install openjdk-jre-headless -y > /dev/null 2>&1
    fi
}

question_folder_eula() {
    echo "Would you like to install the server into a seperate folder? [Yes/No]"
        read folder_answer
        if [[ $folder_answer == "Yes" ]]; then
            mkdir -p "$dir"
            cd $dir
        fi
        echo "Do you agree to the Minecraft-EULA? [Yes/No]"
        read answer
        if [[ "$answer"  == "Yes" ]]; then
            echo "eula=true" >> eula.txt
        else
            echo "You need to accept the Minecraft-EULA to host a minecraft server"
            exit 1
        fi
}

install_spigot() {    
    if wget -q --spider "$url_spigot"; then
        update_system
        question_folder_eula
        echo "Downloading the Spigot Server..."
        echo "Please wait a moment"
        wget -q "$url_spigot"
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
        update_system
        question_folder_eula
        echo "Download the Forge Server..."
        echo "Please wait a moment"
        wget -q "$url_forge"
        echo "Now Install the Forge Server..."
        sleep 1
        install_server "$file_name"
    else
        echo "Error: Version $1 does not seem to be available for a spigot server."
        exit 1
    fi
}

install_server() {

    java -jar $1 --initSettings
    generate_start_file
    echo "The Server was installed successfully"
    echo "Please use the command ./start.sh to start the server in the future"
    exit 1
}

generate_start_file() {
    echo "#!/bin/bash" >> start.sh
    echo "max_ram="6G"" >> start.sh
    echo "min_ram="2G"" >> start.sh
    echo "java -Xmx\$max_ram -Xms\$min_ram -jar $file_name --nogui" >> start.sh
    chmod +x start.sh
    chown -R $SUDO_USER "../"
}

case "$1" in
    -help)
        printf "Usage:\n"
        printf "minecraft_server_install.sh [options] [version]\n"
        printf "Options:\n"
        printf "  %-15s %s\n" "-help" "Shows this menu"
        printf "  %-15s %s\n" "-spigot" "Install a Spigot Server"
        printf "  %-15s %s\n" "-forge" "Install a Forge Server"
        exit 1
        ;;
    -spigot)
        if [[ -z "$2" ]]; then
            echo "You need to specify your preferred version of minecraft"
            exit 1
        fi
        install_spigot $2        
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


