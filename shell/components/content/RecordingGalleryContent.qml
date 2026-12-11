import QtQuick
import "./gallery" as Gallery

// The screenshot inventory's panel over ~/Videos: same grid, same cards, plus a play mark and length.
Gallery.MediaGallery {
    id: root

    required property var recorder

    modeName: "recordings"
    title: "recordings"
    itemNoun: "recordings"
    itemNounSingular: "recording"
    emptyText: "no recordings yet"
    model: recorder ? recorder.recordings : null
    videoBadges: true
    // A video is minutes of someone's work: the trash button asks twice.
    confirmDelete: true
    canDelete: recorder ? recorder.canTrash : false
    canCopy: recorder ? recorder.canCopy : false
    revision: recorder ? recorder.thumbsRevision : 0

    thumbnailFor: (path) => {
        const meta = recorder ? recorder.thumbFor(path) : null
        return meta ? meta.thumb : ""
    }

    captionFor: (path) => {
        const meta = recorder ? recorder.thumbFor(path) : null
        if (!meta || !meta.durationMs) return ""
        const total = Math.round(meta.durationMs / 1000)
        const pad = n => n < 10 ? "0" + n : "" + n
        const h = Math.floor(total / 3600)
        const m = Math.floor(total % 3600 / 60)
        return (h > 0 ? h + ":" + pad(m) : m) + ":" + pad(total % 60)
    }

    // Thumbnails are only made for cards that exist; the bar stops them when this panel closes.
    onItemShown: (path, sig) => {
        if (recorder) recorder.requestThumb(path, sig)
    }

    onOpenRequested: (path) => {
        if (!recorder) return
        recorder.open(path)
        modeManager.closeAllModes()
    }

    onDeleteRequested: (path) => {
        if (recorder) recorder.trash(path)
    }

    onCopyRequested: (path) => {
        if (recorder) recorder.copy(path)
    }
}
