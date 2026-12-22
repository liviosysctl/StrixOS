# The games Steam has installed, for Games.qml: a line "id|name|cover" for each, the cover being the
# upright picture Steam keeps of it, or empty. $1 is the folder of Steam.
steam=$1
{
    echo "$steam"
    sed -n 's/^[[:space:]]*"path"[[:space:]]*"\(.*\)"$/\1/p' "$steam/steamapps/libraryfolders.vdf" 2>/dev/null
} | while IFS= read -r library; do readlink -f "$library"; done | sort -u | while IFS= read -r library; do
    for manifest in "$library"/steamapps/appmanifest_*.acf; do
        [ -e "$manifest" ] || continue
        id=${manifest##*appmanifest_}
        id=${id%.acf}
        name=$(sed -n 's/^[[:space:]]*"name"[[:space:]]*"\(.*\)"$/\1/p' "$manifest" | head -n 1)
        # What Steam installs for the games themselves
        case $name in "" | Proton* | "Steam Linux Runtime"* | "Steamworks Common"* | "SteamVR"*) continue ;; esac
        cover=
        for file in "$steam/appcache/librarycache/$id/library_600x900.jpg" "$steam/appcache/librarycache/$id"/*/library_600x900.jpg \
            "$steam/appcache/librarycache/$id"/*/library_capsule.jpg "$steam/appcache/librarycache/${id}_library_600x900.jpg"; do
            [ -e "$file" ] && cover=$file && break
        done
        printf '%s|%s|%s\n' "$id" "$name" "$cover"
    done
done
