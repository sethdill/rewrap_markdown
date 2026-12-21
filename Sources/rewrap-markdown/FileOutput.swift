// Copyright 2026 Seth Dillingham
// SPDX-License-Identifier: Apache-2.0

import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#else
import Glibc
#endif

/// Capture the current POSIX error.
///
/// - Returns: An error containing the current value of `errno`.
private func fileError() -> NSError {
    NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
}

/// Read file metadata, optionally following the final symbolic link.
///
/// - Parameters:
///   - path: Filesystem path to inspect.
///   - followLinks: Follow a final symbolic link to its target.
/// - Returns: The metadata snapshot, or `nil` if the path does not exist.
/// - Throws: A POSIX error for any other lookup failure.
func fileInfo(_ path: String, followLinks: Bool) throws -> stat? {
    var info = stat()
    let flags = followLinks ? 0 : AT_SYMLINK_NOFOLLOW
    let result = fstatat(AT_FDCWD, path, &info, flags)
    if result == 0 { return info }
    if errno == ENOENT { return nil }
    throw fileError()
}

/// Check the file type recorded in a metadata snapshot.
///
/// - Parameter info: Metadata from the filesystem.
/// - Returns: Whether the entry is a regular file.
func isRegular(_ info: stat) -> Bool {
    (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
}

/// Compare file identity across paths or snapshots.
///
/// - Parameters:
///   - first: Earlier metadata snapshot.
///   - second: Later metadata snapshot.
/// - Returns: Whether both snapshots have the same device and inode.
func sameFile(_ first: stat, _ second: stat) -> Bool {
    first.st_dev == second.st_dev && first.st_ino == second.st_ino
}

/// Check for a change since the destination was inspected.
///
/// - Parameters:
///   - first: Earlier metadata snapshot.
///   - second: Later metadata snapshot.
/// - Returns: Whether file identity and the status change timestamp still match.
private func sameRevision(_ first: stat, _ second: stat) -> Bool {
    #if canImport(Darwin)
    let before = first.st_ctimespec
    let after = second.st_ctimespec
    #else
    let before = first.st_ctim
    let after = second.st_ctim
    #endif
    return sameFile(first, second) && before.tv_sec == after.tv_sec && before.tv_nsec == after.tv_nsec
}

/// Write a temporary sibling and atomically rename it over the destination.
///
/// Copy the original permission bits when available and check the destination again before
/// renaming. On failure, attempt to unlink the temporary file.
///
/// - Parameters:
///   - path: Output path to create or replace.
///   - data: Formatted bytes to write.
///   - original: Destination metadata before formatting, or `nil` if it did not exist.
/// - Throws: A file or POSIX error on failure, including `EBUSY` if the destination changed.
func replaceFile(_ path: String, with data: Data, original: stat?) throws {
    let directory = path.lastIndex(of: "/").map { String(path[...$0]) } ?? "./"
    var template = Array((directory + ".rewrap-markdown.XXXXXX").utf8CString)
    let fd = mkstemp(&template)
    guard fd >= 0 else { throw fileError() }

    let temporary = String(cString: template)
    var replaced = false
    defer {
        if !replaced { _ = unlink(temporary) }
    }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    try handle.write(contentsOf: data)
    if let original, fchmod(fd, original.st_mode & 0o777) != 0 {
        throw fileError()
    }
    try handle.synchronize()
    try handle.close()

    let current = try fileInfo(path, followLinks: false)
    switch (original, current) {
    case (nil, nil):
        break
    case let (before?, after?) where sameRevision(before, after):
        break
    default:
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(EBUSY))
    }
    guard rename(temporary, path) == 0 else { throw fileError() }
    replaced = true
}
