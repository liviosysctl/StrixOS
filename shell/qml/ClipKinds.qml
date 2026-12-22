// Whether signs matter in a text that was copied, so it is set in mono: for the row of the
// clipboard history and for its preview.
import QtQuick

QtObject {
    /// Prose may hold any of these signs once, so each rule asks for a pair of them or for the place
    /// where only code has them
    function looksLikeCode(s) {
        return /(^|\s)--?[a-z][\w-]*/i.test(s) && !/[.!?]$/.test(s)                 // a flag
            || /^(\$ |sudo |git |nix |nixos-|cd |ls |ssh |scp |rsync |curl |wget |docker |podman |kubectl |systemctl |journalctl |cargo |npm |npx |pnpm |python3? |pip |incus |hyprctl )/.test(s)
            || /^(~|\.{0,2})\/\S/.test(s)                                           // a path
            || /^[A-Za-z_]\w*=\S/.test(s)                                           // NAME=value
            || /^[\[{<].*[\]}>;]$/.test(s) || /\w\(.*\)\s*[;{]/.test(s) || /[{;]$/.test(s)
            || /\s(=>|->|==|!=|&&|\|\||\|)\s/.test(s) || /\$[({]/.test(s)
            || /^\S*[\d_\\=]\S*$/.test(s)                                           // one word with figures: a number, a hash, a host
    }
}
