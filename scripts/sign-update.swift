// Signs Dokko releases, so the app only installs updates that really come from this repo.
//   swift scripts/sign-update.swift keygen        prints a new private key (keep secret) and its public key
//   swift scripts/sign-update.swift sign <file>   prints the base64 Ed25519 signature of <file>,
//                                                 with the private key in $DOKKO_UPDATE_KEY
import CryptoKit
import Foundation

let args = CommandLine.arguments
switch args.dropFirst().first {
case "keygen":
    let k = Curve25519.Signing.PrivateKey()
    print("private: " + k.rawRepresentation.base64EncodedString())
    print("public:  " + k.publicKey.rawRepresentation.base64EncodedString())
case "sign" where args.count == 3:
    guard let b64 = ProcessInfo.processInfo.environment["DOKKO_UPDATE_KEY"], let raw = Data(base64Encoded: b64),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) else {
        FileHandle.standardError.write(Data("DOKKO_UPDATE_KEY is missing or not a valid key\n".utf8)); exit(1)
    }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    print(try key.signature(for: data).base64EncodedString())
default:
    FileHandle.standardError.write(Data("usage: sign-update.swift keygen | sign <file>\n".utf8)); exit(2)
}
