import Darwin
import Foundation

struct FileChecks: Sendable {
    static let executables = [
        "MacOS/TeamViewer",
        "MacOS/TeamViewer_Service",
        "MacOS/TeamViewer_Desktop_Proxy",
        "Helpers/TeamViewer_Assignment",
        "Helpers/Restarter",
    ]

    private static let preferenceNames: Set<String> = [
        "com.teamviewer.teamviewer.plist",
        "com.teamviewer.teamviewer.preferences.plist",
    ]

    let app: URL
    let home: URL
    let system: URL

    private enum Problem: Error {
        case missing
        case inaccessible
        case unsafe
    }

    private func attributes(_ url: URL) throws -> stat {
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            throw errno == ENOENT ? Problem.missing : Problem.inaccessible
        }
        return info
    }

    func installation() -> Finding {
        let contents = app.appendingPathComponent("Contents")
        let repair = "Check that the TeamViewer 15 full client is installed in Applications. If files are missing, use the official installer."
        var component = "TeamViewer.app"
        do {
            for folder in [app, contents, contents.appendingPathComponent("MacOS"),
                           contents.appendingPathComponent("Helpers")] {
                component = folder.lastPathComponent
                guard try attributes(folder).st_mode & S_IFMT == S_IFDIR else {
                    return Finding(.failed, "\(component) must be a directory, not a link.", repair)
                }
            }
            component = "Info.plist"
            let plist = contents.appendingPathComponent(component)
            let info = try attributes(plist)
            guard info.st_mode & S_IFMT == S_IFREG, (1...4_194_304).contains(info.st_size) else {
                return Finding(.failed, "Invalid app metadata.", repair)
            }
            let data = try Data(contentsOf: plist)
            guard let metadata = try? PropertyListSerialization.propertyList(from: data, format: nil)
                as? [String: Any],
                metadata["CFBundleIdentifier"] as? String == Diagnostics.bundleID,
                metadata["CFBundleExecutable"] as? String == "TeamViewer" else {
                return Finding(.failed, "Full client metadata doesn’t match.", repair)
            }
            guard let version = metadata["CFBundleShortVersionString"] as? String,
                  CheckReport.supports(version) else {
                return Finding(.failed, "Expected TeamViewer 15.x.",
                               "This check supports version 15 of the full client. Check the version in Finder.")
            }
            for path in Self.executables {
                component = path
                let file = try attributes(contents.appendingPathComponent(path))
                guard file.st_mode & S_IFMT == S_IFREG, file.st_nlink == 1,
                      file.st_size > 0, file.st_mode & 0o111 != 0 else {
                    return Finding(.failed, "\(path) is not a regular executable.", repair)
                }
            }
            return Finding(.passed, "Full client \(version)",
                           "The bundle identifier, version and five expected executables match at /Applications/TeamViewer.app.",
                           metadata: .version(version))
        } catch Problem.missing {
            return Finding(.failed, "Missing \(component)", repair)
        } catch {
            return Finding(.unavailable, "Couldn’t inspect \(component).",
                           "Check whether your account can read the app in Finder, then try again.")
        }
    }

    func preferences() -> Finding {
        var scope = "user"
        do {
            let user = try countPreferences(in: home, owner: getuid())
            scope = "system"
            let systemCount = try countPreferences(in: system, owner: 0)
            return Finding(.passed, "\(user) user · \(systemCount) system",
                           "Only the two recognized TeamViewer filenames are counted. No preference contents are read.",
                           metadata: .files(user: user, system: systemCount))
        } catch Problem.unsafe {
            return Finding(.failed, "Unexpected \(scope) preference entry.",
                           "A folder or file is a link, has an unexpected owner, or has the wrong type. Ask an administrator to review it.")
        } catch {
            return Finding(.unavailable, "Couldn’t inspect \(scope) preferences.",
                           "Check directory access with your administrator. An unreadable directory does not count as empty.")
        }
    }

    private func countPreferences(in base: URL, owner: uid_t) throws -> Int {
        // Pin each directory from the account home or system root. Ancestors of
        // the home can include system aliases such as /var → /private/var.
        func openDirectory(_ name: String, in parent: Int32) throws -> Int32? {
            let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd >= 0 { return fd }
            switch errno {
            case ENOENT: return nil
            case ELOOP, ENOTDIR: throw Problem.unsafe
            default: throw Problem.inaccessible
            }
        }
        guard let root = try openDirectory(base.path, in: AT_FDCWD) else { return 0 }
        defer { close(root) }
        guard let library = try openDirectory("Library", in: root) else { return 0 }
        defer { close(library) }
        guard let fd = try openDirectory("Preferences", in: library) else { return 0 }
        guard let directory = fdopendir(fd) else {
            close(fd)
            throw Problem.inaccessible
        }
        defer { closedir(directory) }

        var count = 0
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                guard errno == 0 else { throw Problem.inaccessible }
                return count
            }
            let name = withUnsafeBytes(of: entry.pointee.d_name) {
                String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
            }
            guard Self.preferenceNames.contains(name.lowercased()) else { continue }
            var file = stat()
            guard fstatat(fd, name, &file, AT_SYMLINK_NOFOLLOW) == 0 else {
                // The file can be removed after it is listed.
                if errno == ENOENT { continue }
                throw Problem.inaccessible
            }
            guard file.st_mode & S_IFMT == S_IFREG, file.st_nlink == 1, file.st_uid == owner else {
                throw Problem.unsafe
            }
            count += 1
        }
    }
}
