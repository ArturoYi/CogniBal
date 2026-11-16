import CogniBalDeflate
import CryptoKit
import Foundation
import Security

/// 和安卓 `EncryptedLedgerArchive` 相同的 WinZip AES-256（AE-2）压缩包。
enum LedgerArchive {
    static let entryName = "ledger.json"
    private static let password = Data("CogniBalLedger".utf8)
    private static let saltLength = 16
    private static let verifierLength = 2
    private static let authLength = 10
    private static let keyLength = 32
    private static let macLength = 32

    static func seal(_ json: Data) throws -> Data {
        let compressed = try RawCodec.deflate(json)
        var salt = [UInt8](repeating: 0, count: saltLength)
        let randomStatus = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, saltLength, buffer.baseAddress!)
        }
        if randomStatus != errSecSuccess { throw LedgerBackupError.io("无法加密备份") }
        let derived = try derivedKey(password: password, salt: Data(salt))
        let cipher = try counter(compressed, key: derived.prefix(keyLength))
        let code = Data(HMAC<Insecure.SHA1>.authenticationCode(
            for: cipher,
            using: SymmetricKey(data: derived.dropFirst(keyLength).prefix(macLength))
        ).prefix(authLength))
        let payload = Data(salt) + derived.suffix(verifierLength) + cipher + code
        return zip(name: entryName, payload: payload, uncompressedSize: json.count)
    }

    static func open(_ data: Data) throws -> Data {
        if data.count > LedgerBackupCodec.maxBytes { throw LedgerBackupError.format("备份文件过大") }
        let entry = try entry(in: data)
        guard entry.compressedSize >= saltLength + verifierLength + authLength else {
            throw LedgerBackupError.format("备份无法读取")
        }
        let payload = data.subdata(in: entry.dataStart..<(entry.dataStart + entry.compressedSize))
        let salt = payload.prefix(saltLength)
        let verifier = payload.dropFirst(saltLength).prefix(verifierLength)
        let cipher = payload.dropFirst(saltLength + verifierLength).dropLast(authLength)
        let auth = payload.suffix(authLength)
        let derived = try derivedKey(password: password, salt: salt)
        guard constantTimeEquals(Data(derived.suffix(verifierLength)), Data(verifier)) else {
            throw LedgerBackupError.format("备份无法读取")
        }
        let mac = Data(HMAC<Insecure.SHA1>.authenticationCode(
            for: cipher,
            using: SymmetricKey(data: derived.dropFirst(keyLength).prefix(macLength))
        ).prefix(authLength))
        guard constantTimeEquals(mac, Data(auth)) else {
            throw LedgerBackupError.format("备份无法读取")
        }
        let plain = try counter(cipher, key: derived.prefix(keyLength))
        switch entry.method {
        case 0:
            return plain
        case 8:
            return try RawCodec.inflate(plain, expectedSize: entry.uncompressedSize)
        default:
            throw LedgerBackupError.format("备份无法读取")
        }
    }

    private static func derivedKey(password: Data, salt: Data) throws -> Data {
        var derived = [UInt8](repeating: 0, count: keyLength + macLength + verifierLength)
        let status: Int32 = password.withUnsafeBytes { passwordBytes in
            salt.withUnsafeBytes { saltBytes in
                cb_pbkdf2_sha1(
                    passwordBytes.bindMemory(to: UInt8.self).baseAddress,
                    password.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    1000,
                    &derived,
                    derived.count
                )
            }
        }
        if status != 0 { throw LedgerBackupError.io("无法加密备份") }
        return Data(derived)
    }

    private static func counter(_ data: Data, key: Data) throws -> Data {
        var output = [UInt8](repeating: 0, count: data.count)
        let source = [UInt8](data)
        let keyBytes = [UInt8](key)
        var offset = 0
        var nonce: UInt32 = 1
        while offset < source.count {
            var block = [UInt8](repeating: 0, count: 16)
            block[0] = UInt8(truncatingIfNeeded: nonce)
            block[1] = UInt8(truncatingIfNeeded: nonce >> 8)
            block[2] = UInt8(truncatingIfNeeded: nonce >> 16)
            block[3] = UInt8(truncatingIfNeeded: nonce >> 24)
            var mask = [UInt8](repeating: 0, count: 16)
            let status = cb_aes_ecb_encrypt_block(keyBytes, keyBytes.count, block, &mask)
            if status != 0 { throw LedgerBackupError.io("无法加密备份") }
            let length = min(16, source.count - offset)
            for index in 0..<length {
                output[offset + index] = source[offset + index] ^ mask[index]
            }
            offset += length
            nonce += 1
        }
        return Data(output)
    }

    private static func constantTimeEquals(_ left: Data, _ right: Data) -> Bool {
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in 0..<left.count {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }

    private struct ZipEntry {
        var method: Int
        var compressedSize: Int
        var uncompressedSize: Int
        var dataStart: Int
    }

    private static func entry(in data: Data) throws -> ZipEntry {
        guard let eocd = eocdOffset(data) else { throw LedgerBackupError.format("备份不是压缩包") }
        let count = Int(readUInt16(data, eocd + 10))
        let directoryOffset = Int(readUInt32(data, eocd + 16))
        var cursor = directoryOffset
        for _ in 0..<count {
            guard cursor + 46 <= data.count, readUInt32(data, cursor) == 0x0201_4b50 else {
                throw LedgerBackupError.format("备份不是压缩包")
            }
            let method = Int(readUInt16(data, cursor + 10))
            let compressed = Int(readUInt32(data, cursor + 20))
            let uncompressed = Int(readUInt32(data, cursor + 24))
            let nameLength = Int(readUInt16(data, cursor + 28))
            let extraLength = Int(readUInt16(data, cursor + 30))
            let commentLength = Int(readUInt16(data, cursor + 32))
            let localOffset = Int(readUInt32(data, cursor + 42))
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            guard nameEnd <= data.count else { throw LedgerBackupError.format("备份不是压缩包") }
            let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8)
            let extra = data.subdata(in: nameEnd..<min(data.count, nameEnd + extraLength))
            if name == entryName {
                guard readUInt16(data, cursor + 8) & 1 == 1 else {
                    throw LedgerBackupError.format("备份没有按约定加密")
                }
                let actualMethod = method == 99 ? compressionMethod(in: extra) : method
                guard let actualMethod, method == 99 else {
                    throw LedgerBackupError.format("备份没有按约定加密")
                }
                let dataStart = try localDataStart(data, offset: localOffset)
                return ZipEntry(
                    method: actualMethod,
                    compressedSize: compressed,
                    uncompressedSize: uncompressed,
                    dataStart: dataStart
                )
            }
            cursor = nameEnd + extraLength + commentLength
        }
        throw LedgerBackupError.format("备份里没有账本")
    }

    private static func compressionMethod(in extra: Data) -> Int? {
        var cursor = 0
        while cursor + 4 <= extra.count {
            let header = Int(readUInt16(extra, cursor))
            let size = Int(readUInt16(extra, cursor + 2))
            let start = cursor + 4
            let end = start + size
            if end > extra.count { return nil }
            if header == 0x9901 && size >= 7 {
                let strength = extra[start + 4]
                guard strength == 3 else { return nil }
                return Int(readUInt16(extra, start + 5))
            }
            cursor = end
        }
        return nil
    }

    private static func localDataStart(_ data: Data, offset: Int) throws -> Int {
        guard offset + 30 <= data.count, readUInt32(data, offset) == 0x0403_4b50 else {
            throw LedgerBackupError.format("备份不是压缩包")
        }
        let nameLength = Int(readUInt16(data, offset + 26))
        let extraLength = Int(readUInt16(data, offset + 28))
        let start = offset + 30 + nameLength + extraLength
        guard start <= data.count else { throw LedgerBackupError.format("备份不是压缩包") }
        return start
    }

    private static func eocdOffset(_ data: Data) -> Int? {
        let minimum = 22
        if data.count < minimum { return nil }
        let limit = max(0, data.count - minimum - 65_535)
        var cursor = data.count - minimum
        while cursor >= limit {
            if readUInt32(data, cursor) == 0x0605_4b50 { return cursor }
            if cursor == 0 { break }
            cursor -= 1
        }
        return nil
    }

    private static func zip(name: String, payload: Data, uncompressedSize: Int) -> Data {
        let nameData = Data(name.utf8)
        let extra = aesExtra()
        var archive = Data()
        append(&archive, UInt32(0x0403_4b50))
        append(&archive, UInt16(51))
        append(&archive, UInt16(0x0801))
        append(&archive, UInt16(99))
        append(&archive, UInt16(0))
        append(&archive, UInt16(0))
        append(&archive, UInt32(0))
        append(&archive, UInt32(payload.count))
        append(&archive, UInt32(uncompressedSize))
        append(&archive, UInt16(nameData.count))
        append(&archive, UInt16(extra.count))
        archive.append(nameData)
        archive.append(extra)
        archive.append(payload)
        let directoryOffset = UInt32(archive.count)
        append(&archive, UInt32(0x0201_4b50))
        append(&archive, UInt16(51))
        append(&archive, UInt16(51))
        append(&archive, UInt16(0x0801))
        append(&archive, UInt16(99))
        append(&archive, UInt16(0))
        append(&archive, UInt16(0))
        append(&archive, UInt32(0))
        append(&archive, UInt32(payload.count))
        append(&archive, UInt32(uncompressedSize))
        append(&archive, UInt16(nameData.count))
        append(&archive, UInt16(extra.count))
        append(&archive, UInt16(0))
        append(&archive, UInt16(0))
        append(&archive, UInt16(0))
        append(&archive, UInt32(0))
        append(&archive, UInt32(0))
        archive.append(nameData)
        archive.append(extra)
        let directorySize = UInt32(archive.count) - directoryOffset
        append(&archive, UInt32(0x0605_4b50))
        append(&archive, UInt16(0))
        append(&archive, UInt16(0))
        append(&archive, UInt16(1))
        append(&archive, UInt16(1))
        append(&archive, directorySize)
        append(&archive, directoryOffset)
        append(&archive, UInt16(0))
        return archive
    }

    private static func aesExtra() -> Data {
        var extra = Data()
        append(&extra, UInt16(0x9901))
        append(&extra, UInt16(7))
        append(&extra, UInt16(2))
        extra.append(contentsOf: [UInt8(ascii: "A"), UInt8(ascii: "E"), 3])
        append(&extra, UInt16(8))
        return extra
    }

    private static func append(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(truncatingIfNeeded: value))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    private static func append(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(truncatingIfNeeded: value))
        data.append(UInt8(truncatingIfNeeded: value >> 8))
        data.append(UInt8(truncatingIfNeeded: value >> 16))
        data.append(UInt8(truncatingIfNeeded: value >> 24))
    }

    private static func readUInt16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}

private enum RawCodec {
    static func deflate(_ data: Data) throws -> Data {
        try data.withUnsafeBytes { raw in
            var output: UnsafeMutablePointer<UInt8>?
            var length = 0
            let status = cb_deflate_raw(
                raw.bindMemory(to: UInt8.self).baseAddress,
                data.count,
                &output,
                &length
            )
            guard status == 0, let output else { throw LedgerBackupError.io("无法压缩备份") }
            defer { free(output) }
            return Data(bytes: output, count: length)
        }
    }

    static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        guard expectedSize >= 0, expectedSize <= LedgerBackupCodec.maxBytes else {
            throw LedgerBackupError.format("备份文件过大")
        }
        var output = [UInt8](repeating: 0, count: expectedSize)
        var length = 0
        let status: Int32 = data.withUnsafeBytes { raw in
            cb_inflate_raw(
                raw.bindMemory(to: UInt8.self).baseAddress,
                data.count,
                &output,
                expectedSize,
                &length
            )
        }
        guard status == 0, length == expectedSize else {
            throw LedgerBackupError.format("备份无法读取")
        }
        return Data(output)
    }
}
