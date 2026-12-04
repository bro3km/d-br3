pragma Singleton
// Music (MPRIS) for the lock screen: which player is shown and who is singing
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    // Web browsers (YouTube, Twitch …) are never shown. Matched case-insensitively as a whole
    // name or as one word of the MPRIS bus name (without instance suffix), desktop entry or
    // identity, so "firefox.instance_1_23" or "brave-browser" match but "operator" is no Opera.
    readonly property var browsers: [
        "firefox", "librewolf", "zen", "waterfox", "floorp",
        "chromium", "chrome", "brave", "vivaldi", "opera", "edge", "msedge",
        "epiphany", "falkon", "qutebrowser", "plasma-browser-integration"
    ]

    // First segment of the MPRIS bus name, e.g. "spotify" or "kdeconnect"
    function busName(p) {
        return String(p.dbusName ?? "").replace(/^org\.mpris\.MediaPlayer2\./, "").split(".")[0];
    }

    function isBrowser(p) {
        return [busName(p), p.desktopEntry, p.identity].some(field => {
            const name = String(field ?? "").toLowerCase();
            return name !== "" && (browsers.includes(name)
                || name.split(/[^a-z0-9]+/).some(word => browsers.includes(word)));
        });
    }

    // KDE Connect mirrors the phone's media sessions (org.mpris.MediaPlayer2.kdeconnect.mpris_<hex>),
    // those are never shown either
    function isKdeConnect(p) {
        return busName(p) === "kdeconnect";
    }

    readonly property var players: Mpris.players.values.filter(p => !isBrowser(p) && !isKdeConnect(p))
    // Something is playing, or a track is only paused (then the tile stays, a click resumes).
    // null = no music, then the tile is hidden.
    readonly property var active: players.find(p => p.isPlaying)
        ?? players.find(p => p.playbackState === MprisPlaybackState.Paused && (p.trackTitle ?? "") !== "") ?? null

    // All artists of a track, not just the first: xesam:artist is a list
    function artists(p) {
        if (!p) return "";
        const raw = p.metadata?.["xesam:artist"];
        const list = Array.isArray(raw) ? raw : typeof raw === "string" ? [raw] : [];
        const names = list.map(a => String(a).trim()).filter(a => a !== "");
        return names.length > 0 ? names.join(", ") : (p.trackArtist ?? "");
    }
}
