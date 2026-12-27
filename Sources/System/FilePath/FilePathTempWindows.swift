// This source file is part of the Swift System open source project
//
// Copyright (c) 2024 Apple Inc. and the Swift System project authors
// Licensed under Apache License v2.0 with Runtime Library Exception
//
// See https://swift.org/LICENSE.txt for license information
//
// This file was changed from apple/swift-system 1.9.1.

#if os(Windows)

    import WinSDK

    internal func _getTemporaryDirectory() throws -> FilePath {
        return try withUnsafeTemporaryAllocation(
            of: CInterop.PlatformChar.self,
            capacity: Int(MAX_PATH) + 1
        ) {
            buffer in

            guard unsafe GetTempPathW(DWORD(buffer.count), buffer.baseAddress) != 0 else {
                throw Errno(windowsError: GetLastError())
            }

            guard let base = buffer.baseAddress else { preconditionFailure("a buffer of MAX_PATH has a base address") }
            return unsafe FilePath(SystemString(platformString: base))
        }
    }

    private func forEachFile(
        at path: FilePath,
        _ body: (WIN32_FIND_DATAW) throws -> Void
    ) rethrows {
        let searchPath = path.appending("\\*")

        unsafe try searchPath.withPlatformString { szPath in
            var findData = WIN32_FIND_DATAW()
            let hFind = unsafe try szPath.withCanonicalPathRepresentation({ szPath in unsafe FindFirstFileW(szPath, &findData) })
            if unsafe hFind == INVALID_HANDLE_VALUE {
                throw Errno(windowsError: GetLastError())
            }
            defer {
                unsafe FindClose(hFind)
            }

            repeat {
                if findData.cFileName.0 == 46
                    && (findData.cFileName.1 == 0
                        || (findData.cFileName.1 == 46
                            && findData.cFileName.2 == 0))
                {
                    continue
                }

                try body(findData)
            } while unsafe FindNextFileW(hFind, &findData)
        }
    }

    internal func _recursiveRemove(
        at path: FilePath
    ) throws {
        try forEachFile(at: path) { findData in
            if (findData.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0 {
                let name = withUnsafeBytes(of: findData.cFileName) { bytes in
                    guard let base = unsafe bytes.assumingMemoryBound(to: CInterop.PlatformChar.self).baseAddress else {
                        preconditionFailure("a file name has bytes")
                    }
                    return unsafe SystemString(platformString: base)
                }
                guard let component = FilePath.Component(name) else { preconditionFailure("a file name is one component") }
                let subpath = path.appending(component)

                try _recursiveRemove(at: subpath)
            }
        }

        try forEachFile(at: path) { findData in
            let name = withUnsafeBytes(of: findData.cFileName) { bytes in
                guard let base = unsafe bytes.assumingMemoryBound(to: CInterop.PlatformChar.self).baseAddress else {
                    preconditionFailure("a file name has bytes")
                }
                return unsafe SystemString(platformString: base)
            }
            guard let component = FilePath.Component(name) else { preconditionFailure("a file name is one component") }
            let subpath = path.appending(component)

            if (findData.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) == 0 {
                unsafe try subpath.withPlatformString { subpath in
                    if unsafe try !subpath.withCanonicalPathRepresentation({ unsafe DeleteFileW($0) }) {
                        throw Errno(windowsError: GetLastError())
                    }
                }
            }
        }

        unsafe try path.withPlatformString {
            if unsafe try !$0.withCanonicalPathRepresentation({ unsafe RemoveDirectoryW($0) }) {
                throw Errno(windowsError: GetLastError())
            }
        }
    }

#endif
