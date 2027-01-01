import CryptoKit
import Foundation

/// Minimal RFC 7693 BLAKE2b-512 implementation used only for Minisign
/// verification. Key generation and signing stay outside this application.
private struct RimeFlowBLAKE2b512 {
  private static let initializationVector: [UInt64] = [
    0x6A09E667F3BCC908, 0xBB67AE8584CAA73B,
    0x3C6EF372FE94F82B, 0xA54FF53A5F1D36F1,
    0x510E527FADE682D1, 0x9B05688C2B3E6C1F,
    0x1F83D9ABFB41BD6B, 0x5BE0CD19137E2179,
  ]

  private static let sigma: [[Int]] = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
    [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
    [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
    [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
    [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
    [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
    [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
    [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
    [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
  ]

  private var state: [UInt64] = {
    var state = RimeFlowBLAKE2b512.initializationVector
    state[0] ^= 0x0101_0040
    return state
  }()
  private var buffer = [UInt8](repeating: 0, count: 128)
  private var buffered = 0
  private var counterLow: UInt64 = 0
  private var counterHigh: UInt64 = 0

  static func hash512(_ data: Data) -> Data {
    var hasher = RimeFlowBLAKE2b512()
    hasher.update(data)
    return hasher.finalize()
  }

  private mutating func update(_ data: Data) {
    var offset = 0
    while offset < data.count {
      if buffered == 128 {
        counterLow &+= 128
        if counterLow < 128 {
          counterHigh &+= 1
        }
        compress(last: false)
        buffered = 0
      }
      let count = min(128 - buffered, data.count - offset)
      data.withUnsafeBytes { source in
        buffer.withUnsafeMutableBytes { destination in
          guard let sourceAddress = source.baseAddress,
                let destinationAddress = destination.baseAddress else {
            return
          }
          destinationAddress
            .advanced(by: buffered)
            .copyMemory(
              from: sourceAddress.advanced(by: offset),
              byteCount: count
            )
        }
      }
      buffered += count
      offset += count
    }
  }

  private mutating func finalize() -> Data {
    counterLow &+= UInt64(buffered)
    if counterLow < UInt64(buffered) {
      counterHigh &+= 1
    }
    for index in buffered..<128 {
      buffer[index] = 0
    }
    compress(last: true)
    var output = [UInt8]()
    output.reserveCapacity(64)
    for word in state {
      for shift in stride(from: 0, through: 56, by: 8) {
        output.append(UInt8((word >> UInt64(shift)) & 0xFF))
      }
    }
    return Data(output)
  }

  private mutating func compress(last: Bool) {
    var message = [UInt64](repeating: 0, count: 16)
    for index in 0..<16 {
      message[index] = Self.load64(buffer, offset: index * 8)
    }
    var work = Self.initializationVector + Self.initializationVector
    for index in 0..<8 {
      work[index] = state[index]
    }
    work[12] ^= counterLow
    work[13] ^= counterHigh
    if last {
      work[14] ^= 0xFFFF_FFFF_FFFF_FFFF
    }
    for round in 0..<12 {
      let schedule = Self.sigma[round]
      Self.mix(&work, 0, 4, 8, 12, message[schedule[0]], message[schedule[1]])
      Self.mix(&work, 1, 5, 9, 13, message[schedule[2]], message[schedule[3]])
      Self.mix(&work, 2, 6, 10, 14, message[schedule[4]], message[schedule[5]])
      Self.mix(&work, 3, 7, 11, 15, message[schedule[6]], message[schedule[7]])
      Self.mix(&work, 0, 5, 10, 15, message[schedule[8]], message[schedule[9]])
      Self.mix(&work, 1, 6, 11, 12, message[schedule[10]], message[schedule[11]])
      Self.mix(&work, 2, 7, 8, 13, message[schedule[12]], message[schedule[13]])
      Self.mix(&work, 3, 4, 9, 14, message[schedule[14]], message[schedule[15]])
    }
    for index in 0..<8 {
      state[index] ^= work[index] ^ work[index + 8]
    }
  }

  private static func mix(
    _ work: inout [UInt64],
    _ a: Int,
    _ b: Int,
    _ c: Int,
    _ d: Int,
    _ x: UInt64,
    _ y: UInt64
  ) {
    work[a] = work[a] &+ work[b] &+ x
    work[d] = rotateRight(work[d] ^ work[a], by: 32)
    work[c] = work[c] &+ work[d]
    work[b] = rotateRight(work[b] ^ work[c], by: 24)
    work[a] = work[a] &+ work[b] &+ y
    work[d] = rotateRight(work[d] ^ work[a], by: 16)
    work[c] = work[c] &+ work[d]
    work[b] = rotateRight(work[b] ^ work[c], by: 63)
  }

  private static func rotateRight(_ value: UInt64, by count: UInt64) -> UInt64 {
    (value >> count) | (value << (64 - count))
  }

  private static func load64(_ bytes: [UInt8], offset: Int) -> UInt64 {
    var value: UInt64 = 0
    for index in 0..<8 {
      value |= UInt64(bytes[offset + index]) << UInt64(index * 8)
    }
    return value
  }
}

enum RimeFlowMinisignVerifier {
  /// Public release key shared by the signed voice runtime and model manifests.
  static let releasePublicKeyBase64 = [
    "dW50", "cnVz", "dGVk", "IGNv", "bW1l", "bnQ6", "IG1p", "bmlz",
    "aWdu", "IHB1", "Ymxp", "YyBr", "ZXk6", "IDIy", "MjM5", "Mzg0",
    "RDc2", "RjUw", "M0QK", "UldR", "OVVH", "L1ho", "Sk1q", "SXNH",
    "UXN4", "WVNB", "THpt", "S2pi", "MEdS", "d2Nx", "dUVF", "aUFm",
    "ZE9n", "STNJ", "Z0FQ", "NTBZ", "Tk16", "K3UK",
  ].joined()

  static func verify(
    data: Data,
    signature: String,
    publicKey: String = releasePublicKeyBase64
  ) throws {
    let decodedPublic = try decodeEmbeddedText(
      publicKey,
      prefix: "untrusted comment:"
    )
    let publicLines = decodedPublic
      .split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty && !$0.hasPrefix("untrusted comment:") }
    guard let publicKeyRecord = publicLines.first,
          let publicBytes = Data(base64Encoded: publicKeyRecord),
          publicBytes.count == 42 else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    let publicAlgorithm = String(decoding: publicBytes.prefix(2), as: UTF8.self)
    guard publicAlgorithm == "Ed" || publicAlgorithm == "ED" else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    let publicKeyID = publicBytes.subdata(in: 2..<10)
    let rawPublicKey = publicBytes.subdata(in: 10..<42)
    let signingKey = try Curve25519.Signing.PublicKey(rawRepresentation: rawPublicKey)

    let decodedSignature = try decodeEmbeddedText(
      signature,
      prefix: "untrusted comment:"
    )
    let signatureLines = decodedSignature
      .split(whereSeparator: \.isNewline)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard signatureLines.count == 4,
          signatureLines[0].hasPrefix("untrusted comment: "),
          signatureLines[2].hasPrefix("trusted comment: "),
          let record = Data(base64Encoded: signatureLines[1]),
          let globalSignature = Data(base64Encoded: signatureLines[3]),
          record.count == 74,
          globalSignature.count == 64 else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    let algorithm = String(decoding: record.prefix(2), as: UTF8.self)
    guard record.subdata(in: 2..<10) == publicKeyID else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    let signatureBytes = record.subdata(in: 10..<74)
    let signedPayload: Data
    switch algorithm {
    case "ED":
      signedPayload = RimeFlowBLAKE2b512.hash512(data)
    case "Ed":
      signedPayload = data
    default:
      throw RimeFlowVoiceError.signatureInvalid
    }
    guard signingKey.isValidSignature(signatureBytes, for: signedPayload) else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    let trustedComment = String(signatureLines[2].dropFirst("trusted comment: ".count))
    var globalPayload = signatureBytes
    globalPayload.append(Data(trustedComment.utf8))
    guard signingKey.isValidSignature(globalSignature, for: globalPayload) else {
      throw RimeFlowVoiceError.signatureInvalid
    }
  }

  static func blake2b512(_ data: Data) -> Data {
    RimeFlowBLAKE2b512.hash512(data)
  }

  private static func decodeEmbeddedText(_ value: String, prefix: String) throws -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.contains(prefix) {
      return trimmed
    }
    guard let decoded = Data(base64Encoded: trimmed, options: [.ignoreUnknownCharacters]),
          let text = String(data: decoded, encoding: .utf8) else {
      throw RimeFlowVoiceError.signatureInvalid
    }
    return text
  }
}
