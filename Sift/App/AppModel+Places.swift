import Foundation

/// Where you stopped reading (Storage/Places.swift), on this Mac and in
/// iCloud Drive/Sift/places for the other devices.
extension AppModel {
    private var placesFolder: URL { CloseList.folder.appending(path: Places.folderName, directoryHint: .isDirectory) }

    func setPlace(_ place: Double, for url: String) {
        guard places.set(place, for: url), !Demo.isOn, CloseList.iCloudDriveAvailable, let data = places.encodedOwn() else { return }
        try? FileManager.default.createDirectory(at: placesFolder, withIntermediateDirectories: true)
        try? data.write(to: placesFolder.appending(path: SeenStore.deviceFile), options: .atomic)
    }

    func loadPlaces() {
        guard !Demo.isOn else { return }
        var all = places
        for file in (try? FileManager.default.contentsOfDirectory(at: placesFolder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let marks = Places.decode(data) else { continue }
            all.merge(marks, isOwn: file.lastPathComponent == SeenStore.deviceFile)
        }
        if all != places { places = all }
    }
}
