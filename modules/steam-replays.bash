#::                       RTD Steam replay tools // Linux
#:: Author(s):    Vonschutter and the RTD team
#:: Version:      2.00
#:: Purpose:      Shared application code for the Tanks and Warships launchers.
#:: Value:        Keep replay, game and Proton actions on the same Steam provider.
#:: Usage:        Sourced by the two desktop entry points, not a standalone command.
#:: Examples:     rtd-steam-world-of-warships-utility
#::               rtd-steam-world-of-tanks-utility --noninteractive
#:: Dependencies: RTD Core, YAD or Zenity, native or Flatpak Steam; curl and tar for GE-Proton.
#::               Only approved system package operations request administrator access.
#::               Automation prepares dependencies without opening Steam or the UI.
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

steam::resolve() {
        # Never split a Flatpak invocation or a path containing spaces.
        software::desktop_app "$title" steam com.valvesoftware.Steam steam-installer steam || return $?
        client=("${RTD_APP_COMMAND[@]}")
        if [[ $RTD_APP_SCOPE == native ]]; then
                roots=("$HOME/.steam/root" "$HOME/.local/share/Steam" "$HOME/.steam/debian-installation"
                        "$HOME/snap/steam/common/.local/share/Steam" "$HOME/snap/steam")
        else
                local data=$HOME/.var/app/com.valvesoftware.Steam
                roots=("$data/.local/share/Steam" "$data/.steam/root" "$data")
        fi
}

steam::run() {
        # Run the selected Steam command in the game environment.
        "${client[@]}" "$@" && return 0
        rtd_ui::desktop_prompt error "$title" "Steam could not start $game. Open Steam, finish signing in and check the game installation, then try again."
}

steam::replay() {
        # Open a replay with the corresponding game client.
        local root folder chosen id

        for folder in "$game" "World of Tanks Blitz"; do
                [[ $folder == "$game" || $game == 'World of Tanks' ]] || break
                id=$app_id
                [[ $folder != 'World of Tanks Blitz' ]] || id=444200

                for root in "${roots[@]}"; do
                        local dir="$root/steamapps/common/$folder/replays"
                        [[ -d $dir ]] || continue
                        if [[ $ui == yad ]]; then
                                chosen=$(yad "${identity[@]}" --file --title="Choose a $folder replay" --filename="$dir/" \
                                        --width=960 --height=640 --button=Cancel:1 --button=Watch:0) || return 0
                        else
                                chosen=$(zenity --file-selection --title="Choose a $folder replay" --filename="$dir/") || return 0
                        fi
                        [[ -n $chosen ]] || return 0
                        if [[ -f $chosen && ${chosen%/*} -ef "$dir" ]]; then
                                steam::run -applaunch "$id" "./replays/${chosen##*/}"
                        else
                                rtd_ui::desktop_prompt error "$title" "Choose a file inside $dir so the game can read it."
                        fi
                        return
                done

        done

        if rtd_ui::desktop_prompt question "$title" "No replay folder was found. Install $game or enable replays and play a battle first. Open the game in Steam now?"; then
                steam::run -applaunch "$app_id"
        fi
}

steam::proton() (
        # Download into private staging. Never extract a partial archive or replace
        # an existing version. Only publish an extracted runtime with its launcher.
        local root target tmp releases tag selected failed=0
        local -a rows=()
        software::desktop_require "$title" curl tar gzip || return $?

        for root in "${roots[@]}"; do [[ -d $root/steamapps ]] && break; done

        [[ -d $root/steamapps ]] || root=${roots[0]}
        target=$root/compatibilitytools.d
        releases=$(curl -fsSL --max-time 45 https://api.github.com/repos/GloriousEggroll/proton-ge-custom/releases) || releases=''

        while read -r tag; do
                [[ $tag =~ ^GE-Proton[0-9]+[-.][0-9]+[a-zA-Z0-9.-]*$ ]] && rows+=(FALSE "$tag")
        done < <(sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' <<< "$releases")

        if (( ! ${#rows[@]} )); then
                rtd_ui::desktop_prompt error "$title" "Could not read the GE-Proton release list. Check your connection to GitHub and try again."
                return 1
        fi
        local -a chooser=(zenity --ok-label=Install)
        if [[ $ui == yad ]]; then chooser=(yad "${identity[@]}" --button=Cancel:1 --button=Install:0 --multiple); fi
        selected=$("${chooser[@]}" --list --checklist --column=Install --column=Version \
                        --title="Install GE-Proton for your account" --text="Destination: $target" --no-markup \
                        --width=720 --height=520 --print-column=2 \
                --separator=' '  "${rows[@]}") || return 0
        [[ -n $selected ]] || return 0
        if ! mkdir -p "$target" || ! tmp=$(mktemp -d "$target/.rtd-proton.XXXXXXXX"); then
                rtd_ui::desktop_prompt error "$title" "Cannot create a download directory in $target. Check available space and write permissions."
                return 1
        fi
        trap 'rm -rf -- "$tmp"' EXIT

        for tag in $selected; do
                [[ $tag =~ ^GE-Proton[0-9]+[-.][0-9]+[a-zA-Z0-9.-]*$ ]] || { failed=1; continue; }
                [[ ! -e $target/$tag && ! -L $target/$tag ]] || continue
                if ! rtd_ui::during_repair "$title" "Downloading $tag…" curl -fsSL "https://github.com/GloriousEggroll/proton-ge-custom/releases/download/$tag/$tag.tar.gz" -o "$tmp/release.tar.gz" ||
                                ! tar -xzf "$tmp/release.tar.gz" --no-same-owner -C "$tmp" ||
                                [[ -L $tmp/$tag || ! -x $tmp/$tag/proton ]] || ! mv -T -- "$tmp/$tag" "$target/$tag"; then
                        failed=1
                        rtd_ui::desktop_prompt error "$title" "Could not install $tag. Check the download, free space and permissions for $target."
                fi
        done

        (( failed )) || rtd_ui::desktop_prompt info "$title" "GE-Proton is available in $target. Restart Steam to select it in the game's compatibility settings."
)

steam::main() {
        # Validate the game selection and route the replay request.
        local game=$1 app_id=$2 command_name=$3 media=$4 image=$5 ui=yad
        local title="RTD $game Utility" rc
        local -a client roots identity=(--class="$command_name")
        [[ ! -r $media/$command_name.svg ]] || identity+=(--window-icon="$media/$command_name.svg")
        [[ ! -r $media/$image ]] || identity+=(--image="$media/$image")
        # Snap and some distributions put the Steam wrapper outside a GUI session's PATH.
        PATH="$PATH:/usr/games:/snap/bin"
        if ! rtd_ui::unattended && [[ -z ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
                rtd_ui::failure "$title" 'No desktop display is available. Start this utility in a graphical session.'
                return 1
        fi
        software::desktop_require "$title" dialog-ui || return $?
        type -P yad >/dev/null || ui=zenity
        steam::resolve || return $?
        if rtd_ui::unattended; then
                printf '%s: Steam (%s) and %s are ready.\n' "$title" "$RTD_APP_SCOPE" "$ui"
                return 0
        fi
        # Subsequent failures belong in the open application, not just its log.
        local -x RTD_GUI_SUPERVISED=0

        while :; do
                rc=0
                if [[ $ui == zenity ]]; then
                        rc=$(zenity --list --title="$title" --text="Steam: $RTD_APP_SCOPE" --width=540 --height=380 \
                                        --column=ID --column=Action --hide-column=1 --print-column=1 \
                                0 'Watch replay' 2 'Install / launch game' 3 'Check Steam' 4 'Install Proton GE' 5 About) || return 0
                else
                        yad "${identity[@]}" --form --center --width=800 --height=320 --title="$title" \
                                --text="<big><b>$game</b></big>\n\nWatch a replay, open the game in Steam or add GE-Proton.\nSteam: $RTD_APP_SCOPE" \
                                --button="Watch replay:0" --button="Install / launch game:2" --button="Check Steam:3" \
                                --button="Install Proton GE:4" --button="About:5" --button="Quit:1" >/dev/null || rc=$?
                fi

                case $rc in
                        0) steam::replay ;;
                        1|252) return 0 ;;
                        2) steam::run -applaunch "$app_id" ;;
                        3) steam::resolve && rtd_ui::desktop_prompt info "$title" "Steam is installed ($RTD_APP_SCOPE)." ;;
                        4) steam::proton ;;
                        5) rtd_ui::desktop_prompt info "$title" "This unofficial RTD utility opens $game through Steam. Select a replay from a compatible game version. GE-Proton versions are installed for your account only." ;;
                        *) rtd_ui::failure "$title" "YAD could not open the main window (status $rc). Check the desktop display."; return 1 ;;
                esac

        done

}
