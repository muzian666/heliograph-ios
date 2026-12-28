import UIKit

/// Every system symbol the interface shows, in one place, so that a test can vouch that
/// each name exists: a misspelled name draws nothing and says nothing. The page's own
/// illustrations are kept apart from these, in Art.swift.
enum Icon {
    static let all: [String] = [
        staging, settings, wipe, arrowRight, regenerate, checkCircle, trash, eye, eyeSlash, send, scan, key,
        verify, forward, save, share, paste, copy, photos, image, folder, alertOctagon, alertTriangle, info,
        stop, pause, play, guide, wifiSlash, shield,
    ]

    static let staging = "tray.2.fill"
    static let settings = "gearshape"
    static let wipe = "eraser"
    static let arrowRight = "arrow.right"
    static let regenerate = "arrow.clockwise"
    static let checkCircle = "checkmark.circle"
    static let trash = "trash"
    static let eye = "eye"
    static let eyeSlash = "eye.slash"
    static let send = "paperplane.fill"
    static let scan = "qrcode.viewfinder"
    static let key = "key"
    static let verify = "checklist"
    static let forward = "arrowshape.turn.up.right.fill"
    static let save = "square.and.arrow.down"
    static let share = "square.and.arrow.up"
    static let paste = "doc.on.clipboard"
    static let copy = "doc.on.doc"
    static let photos = "photo.on.rectangle"
    static let image = "photo"
    static let folder = "folder"
    static let alertOctagon = "exclamationmark.octagon"
    static let alertTriangle = "exclamationmark.triangle"
    static let info = "info.circle"
    static let stop = "stop.fill"
    static let pause = "pause.fill"
    static let play = "play.fill"
    static let guide = "book.closed"
    static let wifiSlash = "wifi.slash"
    static let shield = "checkmark.shield"
}
