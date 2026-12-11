import QtQuick
import "./gallery" as Gallery

Gallery.MediaGallery {
    id: root

    required property var screenshotManager

    modeName: "screenshot-gallery"
    title: "screenshots"
    itemNoun: "screenshots"
    model: screenshotManager ? screenshotManager.screenshots : null

    onOpened: if (screenshotManager) screenshotManager.refresh()

    onOpenRequested: (path) => {
        if (!screenshotManager) return
        screenshotManager.openScreenshot(path)
        modeManager.closeAllModes()
    }

    onDeleteRequested: (path) => {
        if (screenshotManager) screenshotManager.deleteScreenshot(path)
    }

    onCopyRequested: (path) => {
        if (screenshotManager) screenshotManager.copyScreenshot(path)
    }
}
