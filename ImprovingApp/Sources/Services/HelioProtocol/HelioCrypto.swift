import Foundation
import CommonCrypto
import Compression
import Security

// Clean-room Swift implementation of the Amazfit Helio Strap (A2445) Zepp OS v2 BLE security layer,
// based on the MIT / Apache-2.0 protocol specification (sayed0am/unstrap docs/protocol/01).
//
// Primitives:
// - NIST B-163 (sect163r2) ECDH over GF(2^163) with f(x) = x^163 + x^7 + x^6 + x^3 + 1
// - AES-128-ECB without padding (CommonCrypto)
// - CRC-32 (zlib) + bounded zlib inflate (anti decompression-bomb cap)
// - Per-connection HelioChannelCipher & 2-step HelioAuthHandshake

// MARK: - 192-bit Polynomial Element in GF(2^163)

struct HelioGF2_163: Equatable, Hashable, Sendable {
    var w0: UInt64
    var w1: UInt64
    var w2: UInt64

    static let zero = HelioGF2_163(w0: 0, w1: 0, w2: 0)
    static let one = HelioGF2_163(w0: 1, w1: 0, w2: 0)

    var isZero: Bool { w0 == 0 && w1 == 0 && w2 == 0 }
    var isOne: Bool { w0 == 1 && w1 == 0 && w2 == 0 }

    var bitLength: Int {
        if w2 != 0 { return 128 + (64 - w2.leadingZeroBitCount) }
        if w1 != 0 { return 64 + (64 - w1.leadingZeroBitCount) }
        if w0 != 0 { return 64 - w0.leadingZeroBitCount }
        return 0
    }

    @inline(__always)
    func testBit(_ i: Int) -> Bool {
        if i < 0 || i >= 192 { return false }
        if i < 64 { return ((w0 >> UInt64(i)) & 1) != 0 }
        if i < 128 { return ((w1 >> UInt64(i - 64)) & 1) != 0 }
        return ((w2 >> UInt64(i - 128)) & 1) != 0
    }

    @inline(__always)
    static func ^ (lhs: HelioGF2_163, rhs: HelioGF2_163) -> HelioGF2_163 {
        HelioGF2_163(w0: lhs.w0 ^ rhs.w0, w1: lhs.w1 ^ rhs.w1, w2: lhs.w2 ^ rhs.w2)
    }

    /// Safe unsigned left shift across 192 bits (never invokes Swift shift >= 64).
    func shl(_ bits: Int) -> HelioGF2_163 {
        if bits <= 0 { return self }
        if bits >= 192 { return .zero }
        if bits == 64 { return HelioGF2_163(w0: 0, w1: w0, w2: w1) }
        if bits == 128 { return HelioGF2_163(w0: 0, w1: 0, w2: w0) }
        if bits < 64 {
            let s = UInt64(bits)
            let inv = UInt64(64 - bits)
            return HelioGF2_163(
                w0: w0 << s,
                w1: (w1 << s) | (w0 >> inv),
                w2: (w2 << s) | (w1 >> inv)
            )
        }
        if bits < 128 {
            let s = UInt64(bits - 64)
            let inv = UInt64(128 - bits)
            return HelioGF2_163(
                w0: 0,
                w1: w0 << s,
                w2: (w1 << s) | (w0 >> inv)
            )
        }
        let s = UInt64(bits - 128)
        return HelioGF2_163(w0: 0, w1: 0, w2: w0 << s)
    }

    /// Unsigned integer comparison (used for scalar range check `0 < k < N`).
    static func < (lhs: HelioGF2_163, rhs: HelioGF2_163) -> Bool {
        if lhs.w2 != rhs.w2 { return lhs.w2 < rhs.w2 }
        if lhs.w1 != rhs.w1 { return lhs.w1 < rhs.w1 }
        return lhs.w0 < rhs.w0
    }

    /// Encodes as 24-byte little-endian array (wire format of B-163 scalars & coordinates).
    func toLittleEndian24() -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 24)
        for i in 0..<8 { out[i] = UInt8(truncatingIfNeeded: w0 >> UInt64(i * 8)) }
        for i in 0..<8 { out[8 + i] = UInt8(truncatingIfNeeded: w1 >> UInt64(i * 8)) }
        for i in 0..<8 { out[16 + i] = UInt8(truncatingIfNeeded: w2 >> UInt64(i * 8)) }
        return out
    }

    /// Decodes from a 24-byte little-endian slice.
    static func fromLittleEndian24(_ bytes: [UInt8]) -> HelioGF2_163 {
        var w0: UInt64 = 0
        var w1: UInt64 = 0
        var w2: UInt64 = 0
        let n = min(bytes.count, 24)
        for i in 0..<n {
            let b = UInt64(bytes[i])
            if i < 8 { w0 |= b << UInt64(i * 8) }
            else if i < 16 { w1 |= b << UInt64((i - 8) * 8) }
            else { w2 |= b << UInt64((i - 16) * 8) }
        }
        return HelioGF2_163(w0: w0, w1: w1, w2: w2)
    }
}

// MARK: - NIST B-163 (sect163r2) Elliptic Curve ECDH

enum HelioB163 {
    static let fieldDegree = 163
    static let scalarBytes = 24
    static let publicKeyBytes = 48

    /// f(x) = x^163 + x^7 + x^6 + x^3 + 1
    static let F = HelioGF2_163(w0: 0x0000_0000_0000_00C9, w1: 0x0000_0000_0000_0000, w2: 0x0000_0008_0000_0000)
    static let A = HelioGF2_163.one
    static let B = HelioGF2_163(w0: 0x512F_7874_4A32_05FD, w1: 0xB8C9_53CA_1481_EB10, w2: 0x0000_0002_0A60_1907)
    static let GX = HelioGF2_163(w0: 0xD499_4637_E834_3E36, w1: 0x86A2_D57E_A099_1168, w2: 0x0000_0003_F0EB_A162)
    static let GY = HelioGF2_163(w0: 0xB11C_5C0C_7973_24F1, w1: 0x71A0_094F_A2CD_D545, w2: 0x0000_0000_D51F_BC6C)
    static let N = HelioGF2_163(w0: 0x77E7_0C12_A423_4C33, w1: 0x0000_0000_0002_92FE, w2: 0x0000_0004_0000_0000)

    struct Point: Equatable, Sendable {
        let x: HelioGF2_163
        let y: HelioGF2_163
        let isInfinity: Bool

        static let infinity = Point(x: .zero, y: .zero, isInfinity: true)

        init(x: HelioGF2_163, y: HelioGF2_163, isInfinity: Bool = false) {
            self.x = x
            self.y = y
            self.isInfinity = isInfinity
        }
    }

    static let G = Point(x: GX, y: GY)

    enum CurveError: Error, LocalizedError, Equatable {
        case badPublicKeyLength(Int)
        case pointNotOnCurve
        case pointNotInSubgroup
        case sharedSecretInfinity

        var errorDescription: String? {
            switch self {
            case .badPublicKeyLength(let n): return "Clave pública B-163 inválida (\(n) bytes)"
            case .pointNotOnCurve: return "La clave pública de la pulsera no pertenece a la curva B-163"
            case .pointNotInSubgroup: return "La clave pública de la pulsera está fuera del subgrupo de orden N"
            case .sharedSecretInfinity: return "El secreto compartido ECDH resultó en el punto al infinito"
            }
        }
    }

    static func reduce(_ value: HelioGF2_163) -> HelioGF2_163 {
        var r = value
        while r.bitLength > fieldDegree {
            let shift = r.bitLength - 1 - fieldDegree
            r = r ^ F.shl(shift)
        }
        return r
    }

    static func mul(_ a: HelioGF2_163, _ b: HelioGF2_163) -> HelioGF2_163 {
        var result = HelioGF2_163.zero
        var x = a
        let bLen = b.bitLength
        for i in 0..<bLen {
            if b.testBit(i) {
                result = result ^ x
            }
            x = x.shl(1)
            if x.testBit(fieldDegree) {
                x = x ^ F
            }
        }
        return reduce(result)
    }

    static func sqr(_ a: HelioGF2_163) -> HelioGF2_163 {
        mul(a, a)
    }

    /// Multiplicative inverse in GF(2^163) via binary polynomial extended Euclidean algorithm.
    static func inv(_ a: HelioGF2_163) -> HelioGF2_163 {
        precondition(!a.isZero, "Zero has no multiplicative inverse in GF(2^163)")
        var u = a
        var v = F
        var g1 = HelioGF2_163.one
        var g2 = HelioGF2_163.zero
        while !u.isOne {
            var j = u.bitLength - v.bitLength
            if j < 0 {
                swap(&u, &v)
                swap(&g1, &g2)
                j = -j
            }
            u = u ^ v.shl(j)
            g1 = g1 ^ g2.shl(j)
        }
        return reduce(g1)
    }

    static func isOnCurve(_ p: Point) -> Bool {
        if p.isInfinity { return true }
        if p.x.bitLength > fieldDegree || p.y.bitLength > fieldDegree { return false }
        let lhs = sqr(p.y) ^ mul(p.x, p.y)
        let x2 = sqr(p.x)
        let rhs = mul(x2, p.x) ^ mul(A, x2) ^ B
        return lhs == rhs
    }

    static func pointDouble(_ p: Point) -> Point {
        if p.isInfinity || p.x.isZero { return .infinity }
        let lambda = p.x ^ mul(p.y, inv(p.x))
        let x3 = sqr(lambda) ^ lambda ^ A
        let y3 = sqr(p.x) ^ mul(lambda ^ .one, x3)
        return Point(x: x3, y: y3)
    }

    static func pointAdd(_ p: Point, _ q: Point) -> Point {
        if p.isInfinity { return q }
        if q.isInfinity { return p }
        if p.x == q.x {
            return (p.y == q.y) ? pointDouble(p) : .infinity
        }
        let lambda = mul(p.y ^ q.y, inv(p.x ^ q.x))
        let x3 = sqr(lambda) ^ lambda ^ p.x ^ q.x ^ A
        let y3 = mul(lambda, p.x ^ x3) ^ x3 ^ p.y
        return Point(x: x3, y: y3)
    }

    static func multiply(_ k: HelioGF2_163, _ p: Point) -> Point {
        let len = k.bitLength
        guard len > 0 else { return .infinity }
        var result = Point.infinity
        for i in stride(from: len - 1, through: 0, by: -1) {
            result = pointDouble(result)
            if k.testBit(i) {
                result = pointAdd(result, p)
            }
        }
        return result
    }

    static func encodePoint(_ p: Point) -> [UInt8] {
        p.x.toLittleEndian24() + p.y.toLittleEndian24()
    }

    static func decodePoint(_ bytes: [UInt8]) throws -> Point {
        guard bytes.count == publicKeyBytes else {
            throw CurveError.badPublicKeyLength(bytes.count)
        }
        let x = HelioGF2_163.fromLittleEndian24(Array(bytes[0..<24]))
        let y = HelioGF2_163.fromLittleEndian24(Array(bytes[24..<48]))
        let p = Point(x: x, y: y)
        guard isOnCurve(p) else { throw CurveError.pointNotOnCurve }
        // Cofactor is 2: verify point lies in prime-order subgroup N (rejects order-2 point (0, sqrt(b)))
        guard multiply(N, p).isInfinity else { throw CurveError.pointNotInSubgroup }
        return p
    }

    struct KeyPair: Sendable {
        let privateKey: HelioGF2_163
        let publicKey: [UInt8]

        init(privateKey: HelioGF2_163) {
            self.privateKey = privateKey
            self.publicKey = HelioB163.encodePoint(HelioB163.multiply(privateKey, HelioB163.G))
        }
    }

    static func generateKeyPair() -> KeyPair {
        var raw = [UInt8](repeating: 0, count: 24)
        while true {
            let status = SecRandomCopyBytes(kSecRandomDefault, raw.count, &raw)
            if status != errSecSuccess {
                for i in 0..<raw.count { raw[i] = UInt8.random(in: 0...255) }
            }
            // Mask top bits to 163 bits (bits 163..191 zeroed; bit 162 is bit 2 of byte 20)
            raw[20] &= 0x07
            raw[21] = 0
            raw[22] = 0
            raw[23] = 0
            let k = HelioGF2_163.fromLittleEndian24(raw)
            if !k.isZero && k < N {
                return KeyPair(privateKey: k)
            }
        }
    }

    /// Computes the 24-byte little-endian ECDH shared secret (X coordinate of `privateKey * peerPublic`).
    static func sharedSecret(privateKey: HelioGF2_163, peerPublic: [UInt8]) throws -> [UInt8] {
        let peer = try decodePoint(peerPublic)
        let s = multiply(privateKey, peer)
        guard !s.isInfinity else { throw CurveError.sharedSecretInfinity }
        return s.x.toLittleEndian24()
    }
}

// MARK: - AES-128-ECB (No Padding), CRC-32 & Bounded Zlib Inflate

enum HelioCryptoPrimitives {
    enum CryptoError: Error, LocalizedError {
        case invalidKeyOrBlockSize
        case aesFailed(CCCryptorStatus)
        case zlibFailed(String)

        var errorDescription: String? {
            switch self {
            case .invalidKeyOrBlockSize: return "Tamaño de clave o bloque AES-128 inválido"
            case .aesFailed(let st): return "Error de cifrado AES-128 (código \(st))"
            case .zlibFailed(let msg): return "Error descomprimiendo bloque zlib: \(msg)"
            }
        }
    }

    static func aesEcbEncrypt(key: [UInt8], data: [UInt8]) throws -> [UInt8] {
        try aesEcb(operation: CCOperation(kCCEncrypt), key: key, data: data)
    }

    static func aesEcbDecrypt(key: [UInt8], data: [UInt8]) throws -> [UInt8] {
        try aesEcb(operation: CCOperation(kCCDecrypt), key: key, data: data)
    }

    private static func aesEcb(operation: CCOperation, key: [UInt8], data: [UInt8]) throws -> [UInt8] {
        guard key.count == 16, !data.isEmpty, data.count % 16 == 0 else {
            throw CryptoError.invalidKeyOrBlockSize
        }
        var out = [UInt8](repeating: 0, count: data.count)
        var outMoved: Int = 0
        let status: CCCryptorStatus = key.withUnsafeBytes { keyPtr in
            data.withUnsafeBytes { dataPtr in
                out.withUnsafeMutableBytes { outPtr in
                    CCCrypt(
                        operation,
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode),
                        keyPtr.baseAddress, key.count,
                        nil,
                        dataPtr.baseAddress, data.count,
                        outPtr.baseAddress, data.count,
                        &outMoved
                    )
                }
            }
        }
        guard status == kCCSuccess, outMoved == data.count else {
            throw CryptoError.aesFailed(status)
        }
        return out
    }

    private static let crc32Table: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    /// Pure-Swift IEEE 802.3 CRC-32 (identical to zlib `crc32` with zero libz linker dependency).
    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            let idx = Int((crc ^ UInt32(b)) & 0xFF)
            crc = crc32Table[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }

    /// Decompresses an RFC 1950 zlib-wrapped stream using Apple's native `Compression` framework (`COMPRESSION_ZLIB`)
    /// with an 8 MB output ceiling against malformed/bomb inputs and zero `-lz` linker dependency.
    static func inflateZlib(_ compressed: [UInt8], maxOutputBytes: Int = 8 * 1024 * 1024) throws -> [UInt8] {
        guard compressed.count >= 6 else {
            throw CryptoError.zlibFailed("stream demasiado corto (\(compressed.count) B)")
        }
        // Validate & strip RFC 1950 2-byte zlib header (CMF, FLG) before feeding raw DEFLATE to COMPRESSION_ZLIB
        let cmf = compressed[0]
        let flg = compressed[1]
        var startOffset = 0
        if (cmf & 0x0F) == 8 && ((Int(cmf) * 256 + Int(flg)) % 31 == 0) {
            startOffset = ((flg & 0x20) != 0) ? 6 : 2
        }
        guard startOffset < compressed.count else {
            throw CryptoError.zlibFailed("cabecera zlib incompleta")
        }
        let deflateSlice = Array(compressed[startOffset...])

        let dummyPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyPtr.deallocate() }
        var stream = compression_stream(
            dst_ptr: dummyPtr,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            throw CryptoError.zlibFailed("compression_stream_init falló")
        }
        defer { compression_stream_destroy(&stream) }

        let outCap = 32_768
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: outCap)
        defer { outBuf.deallocate() }

        var output: [UInt8] = []
        output.reserveCapacity(min(deflateSlice.count * 6, maxOutputBytes))

        let status: compression_status = deflateSlice.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                return COMPRESSION_STATUS_ERROR
            }
            stream.src_ptr = base
            stream.src_size = deflateSlice.count

            while true {
                stream.dst_ptr = outBuf
                stream.dst_size = outCap
                let st = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = outCap - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxOutputBytes {
                        return COMPRESSION_STATUS_ERROR
                    }
                    output.append(contentsOf: UnsafeBufferPointer(start: outBuf, count: produced))
                }
                if st == COMPRESSION_STATUS_END {
                    return st
                }
                if st == COMPRESSION_STATUS_ERROR {
                    return st
                }
                if produced == 0 && stream.src_size == 0 {
                    return COMPRESSION_STATUS_ERROR
                }
            }
        }
        guard status == COMPRESSION_STATUS_END else {
            throw CryptoError.zlibFailed("fallo al descomprimir bloque DEFLATE")
        }
        return output
    }
}

// MARK: - Per-Connection Channel Cipher (Zepp OS v2)

final class HelioChannelCipher: @unchecked Sendable {
    enum CipherError: Error, LocalizedError {
        case invalidMaterial
        case badEncryptedLength(expected: Int, got: Int)
        case crcMismatch
        case replayCounterOutOfWindow

        var errorDescription: String? {
            switch self {
            case .invalidMaterial: return "Material criptográfico inválido"
            case .badEncryptedLength(let e, let g): return "Longitud cifrada incorrecta (\(g) vs \(e))"
            case .crcMismatch: return "Error de integridad CRC-32 en paquete cifrado"
            case .replayCounterOutOfWindow: return "Contador fuera de ventana anti-replay"
            }
        }
    }

    private static let counterMod: UInt64 = 0x1_0000_0000
    private static let replayWindow: UInt64 = 100_000

    let sessionKey: [UInt8]
    private(set) var txCounter: UInt64
    private(set) var rxCounter: UInt64

    init(sharedSecret: [UInt8], authKey: [UInt8]) throws {
        guard sharedSecret.count >= 24, authKey.count == 16 else {
            throw CipherError.invalidMaterial
        }
        var sk = [UInt8](repeating: 0, count: 16)
        for i in 0..<16 {
            sk[i] = sharedSecret[8 + i] ^ authKey[i]
        }
        self.sessionKey = sk
        self.txCounter = UInt64(HelioByteCodec.readU32LE(sharedSecret, at: 0))
        self.rxCounter = UInt64(HelioByteCodec.readU32LE(sharedSecret, at: 4))
    }

    static func ceil16(_ n: Int) -> Int {
        ((n + 15) / 16) * 16
    }

    static func encryptedSize(plainLength: Int) -> Int {
        ceil16(plainLength + 8)
    }

    private func messageKey(sessionId: UInt8) -> [UInt8] {
        sessionKey.map { $0 ^ sessionId }
    }

    func encrypt(sessionId: UInt8, payload: [UInt8]) throws -> [UInt8] {
        var withCounter = payload
        withCounter.append(contentsOf: HelioByteCodec.u32LE(UInt32(truncatingIfNeeded: txCounter)))
        let crc = HelioCryptoPrimitives.crc32(withCounter)
        var plain = withCounter
        plain.append(contentsOf: HelioByteCodec.u32LE(crc))
        let paddedLen = Self.ceil16(plain.count)
        if paddedLen > plain.count {
            plain.append(contentsOf: repeatElement(UInt8(0), count: paddedLen - plain.count))
        }
        txCounter = (txCounter + 1) % Self.counterMod
        return try HelioCryptoPrimitives.aesEcbEncrypt(key: messageKey(sessionId: sessionId), data: plain)
    }

    func decrypt(sessionId: UInt8, cipher: [UInt8], plainLength: Int) throws -> [UInt8] {
        guard plainLength >= 0, plainLength <= 4 * 1024 * 1024 else {
            throw CipherError.badEncryptedLength(expected: 0, got: cipher.count)
        }
        let expected = Self.encryptedSize(plainLength: plainLength)
        guard cipher.count == expected else {
            throw CipherError.badEncryptedLength(expected: expected, got: cipher.count)
        }
        let plain = try HelioCryptoPrimitives.aesEcbDecrypt(key: messageKey(sessionId: sessionId), data: cipher)
        let payload = Array(plain[0..<plainLength])
        let counter = UInt64(HelioByteCodec.readU32LE(plain, at: plainLength))
        let crc = HelioByteCodec.readU32LE(plain, at: plainLength + 4)
        let check = HelioCryptoPrimitives.crc32(Array(plain[0..<(plainLength + 4)]))
        guard check == crc else { throw CipherError.crcMismatch }
        let delta = ((counter + Self.counterMod) - rxCounter) % Self.counterMod
        guard delta <= Self.replayWindow else { throw CipherError.replayCounterOutOfWindow }
        // Advance past `counter` so replaying the exact same encrypted frame is rejected (delta == 0xFFFF_FFFF)
        rxCounter = (counter + 1) % Self.counterMod
        return payload
    }
}

// MARK: - 2-Step Bound Auth Handshake (Endpoint 0x0082)

enum HelioAuthConst {
    static let endpoint: UInt16 = 0x0082
    static let cmdInfo: UInt8 = 0x00
    static let cmdKeyExchange: UInt8 = 0x04
    static let cmdProve: UInt8 = 0x05
    static let statusSuccess: UInt8 = 0x01

    static func describeStatus(_ status: UInt8) -> String {
        switch status {
        case 0x01: return "correcto"
        case 0x02: return "estado inválido"
        case 0x03: return "comando desconocido"
        case 0x04: return "operación fallida"
        case 0x05: return "entrenamiento activo en la pulsera"
        case 0x07: return "la pulsera fue desvinculada en Zepp (sin clave)"
        case 0x25: return "error de cifrado de enlace"
        case 0x26: return "Auth Key incorrecta (revisa los 32 caracteres hex)"
        case 0x27, 0x28: return "fallo ECDH en la pulsera"
        case 0x41: return "protección de enlace activa"
        case 0x81: return "requiere enlace inicial en Zepp"
        default: return String(format: "código 0x%02X", status)
        }
    }

    /// Strips the `0x10 <cmd>` auth reply prefix and returns `[status, data...]`.
    static func stripReply(command: UInt8, reply: [UInt8]) -> [UInt8]? {
        guard reply.count >= 3, reply[0] == 0x10, reply[1] == command else { return nil }
        return Array(reply[2...])
    }
}

struct HelioAuthError: Error, LocalizedError {
    let status: UInt8
    let message: String
    var errorDescription: String? { message }
}

final class HelioAuthHandshake {
    private let authKey: [UInt8]
    private let keys: HelioB163.KeyPair
    private var pendingCipher: HelioChannelCipher?

    let step1Request: [UInt8]

    init(authKey: [UInt8], keyPair: HelioB163.KeyPair? = nil) throws {
        guard authKey.count == 16 else {
            throw HelioAuthError(status: 0, message: "La Auth Key debe tener exactamente 16 bytes (32 hex).")
        }
        self.authKey = authKey
        self.keys = keyPair ?? HelioB163.generateKeyPair()
        self.step1Request = [HelioAuthConst.cmdKeyExchange, 0x02, 0x00, 0x02] + self.keys.publicKey
    }

    /// Processes stripped step-1 reply (`status, challenge[16], devicePublic[48]`) and returns step-2 payload (33 bytes).
    func handleStep1Reply(_ reply: [UInt8]) throws -> [UInt8] {
        guard let status = reply.first else {
            throw HelioAuthError(status: 0, message: "Respuesta vacía en paso 1 de autenticación.")
        }
        guard status == HelioAuthConst.statusSuccess else {
            throw HelioAuthError(status: status, message: "Fallo intercambio de clave: \(HelioAuthConst.describeStatus(status))")
        }
        guard reply.count >= 1 + 16 + HelioB163.publicKeyBytes else {
            throw HelioAuthError(status: 0, message: "Respuesta paso 1 incompleta (\(reply.count) bytes).")
        }
        let challenge = Array(reply[1..<17])
        let devicePub = Array(reply[17..<(17 + HelioB163.publicKeyBytes)])
        let shared = try HelioB163.sharedSecret(privateKey: keys.privateKey, peerPublic: devicePub)
        let cipher = try HelioChannelCipher(sharedSecret: shared, authKey: authKey)
        self.pendingCipher = cipher

        let encAuth = try HelioCryptoPrimitives.aesEcbEncrypt(key: authKey, data: challenge)
        let encSess = try HelioCryptoPrimitives.aesEcbEncrypt(key: cipher.sessionKey, data: challenge)
        return [HelioAuthConst.cmdProve] + encAuth + encSess
    }

    /// Processes stripped step-2 reply (`status`) and returns the active session cipher.
    func handleStep2Reply(_ reply: [UInt8]) throws -> HelioChannelCipher {
        let status = reply.first ?? 0
        guard status == HelioAuthConst.statusSuccess else {
            throw HelioAuthError(status: status, message: "Autenticación rechazada: \(HelioAuthConst.describeStatus(status))")
        }
        guard let c = pendingCipher else {
            throw HelioAuthError(status: 0, message: "Paso 2 sin paso 1 previo.")
        }
        return c
    }
}
