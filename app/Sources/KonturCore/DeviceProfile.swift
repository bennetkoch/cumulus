#if os(macOS)
import Foundation
import CryptoKit
import Security
import LocalAuthentication
import Darwin

/// A single per-user registration. Only the device-bound opaque representation
/// is stored here. Opening a short session always requires OS user presence.
public struct DeviceProfile: Codable,Sendable {
    public let target: WorkspaceTarget
    public let publicPoint:Data
    private let sealed:Data
    public var fingerprint:String {SHA256.hash(data:Data(publicPoint.wireHex.utf8)).map{String(format:"%02x",$0)}.joined()}
    public var publicKey:String {publicPoint.wireHex}
    private static var base:URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Kontur",isDirectory:true)
    }
    static var location:URL {base.appendingPathComponent("owner-v1.json")}
    public static var isPresent:Bool {
        var info=stat()
        return lstat(location.path,&info)==0 || errno != ENOENT
    }
    static func verify(_ url:URL,directory:Bool)throws{
        var s=stat()
        guard lstat(url.path,&s)==0, s.st_uid==getuid(), (s.st_mode & 0o077)==0,
              (s.st_mode & S_IFMT)==(directory ? S_IFDIR:S_IFREG),
              directory || (s.st_nlink==1 && s.st_size>0 && s.st_size<16384) else{throw SharedIssue.configuration}
    }
    public static func open()throws->DeviceProfile {
        try verify(base,directory:true)
        try verify(location,directory:false)
        let saved=try JSONDecoder().decode(Self.self,from:Data(contentsOf:location))
        _=try saved.target.validatedURL()
        guard saved.sealed.count>32,saved.publicPoint.count==65,SecureEnclave.isAvailable else{throw SharedIssue.configuration}
        _=try P256.Signing.PublicKey(x963Representation:saved.publicPoint)
        return saved
    }
    static func create(target:WorkspaceTarget)throws->DeviceProfile {
        _=try target.validatedURL()
        guard SecureEnclave.isAvailable,
              let policy=SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                [.privateKeyUsage,.userPresence],nil) else{throw SharedIssue.configuration}
        let context=LAContext()
        context.interactionNotAllowed=true
        defer{context.invalidate()}
        let key=try SecureEnclave.P256.Signing.PrivateKey(compactRepresentable:false,accessControl:policy,authenticationContext:context)
        return DeviceProfile(target:target,publicPoint:key.publicKey.x963Representation,sealed:key.dataRepresentation)
    }
    public static func prepare(target:WorkspaceTarget)throws->String {
        if isPresent {
            let existing=try open()
            guard existing.target==target else{throw SharedIssue.configuration}
            return existing.publicKey
        }
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try verify(base,directory:true)
        let saved=try create(target:target)
        let raw=try JSONEncoder().encode(saved)
        let fd=Darwin.open(location.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else{throw SharedIssue.configuration}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        try file.write(contentsOf:raw)
        try file.synchronize()
        try file.close()
        let checked=try open()
        guard checked.publicPoint==saved.publicPoint else{throw SharedIssue.configuration}
        return saved.publicKey
    }
    func hardware(_ context:LAContext)throws->SecureEnclave.P256.Signing.PrivateKey {
        let key=try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation:sealed,authenticationContext:context)
        guard key.publicKey.x963Representation==publicPoint else{throw SharedIssue.configuration}
        return key
    }
    /// Offer a local setup file only for the already paired project's exact origin.
    /// This does not open a session or make a network request.
    public func suggestedServer() -> SyncEndpoint? {
        let path = Self.base.appendingPathComponent("cumulus-server-v1.json")
        do {
            try Self.verify(Self.base, directory: true)
            try Self.verify(path, directory: false)
            let data = try Data(contentsOf: path)
            let endpoint = try ServerSettingsFile(reading: data).endpoint
            return try Self.checkServer(endpoint, for: target)
        } catch { return nil }
    }
    static func checkServer(_ endpoint: SyncEndpoint, for target: WorkspaceTarget) throws -> SyncEndpoint {
        _ = try target.validatedURL()
        guard endpoint.mode == .selfHosted, endpoint.origin == "https://" + target.project + ".supabase.co"
        else { throw CumulusIssue.endpoint }
        return endpoint
    }
    public func checkBinding()throws {
        let ctx=LAContext()
        ctx.interactionNotAllowed=true
        defer{ctx.invalidate()}
        _=try hardware(ctx)
    }
    public func unlock(preview:Bool=false)throws->SharedAPI {
        let context=LAContext()
        context.localizedCancelTitle=konturText("Abbrechen")
        context.localizedReason=preview ? konturText("Eine separate Leseansicht für Cumulus öffnen. Die Freigabe für den Agenten erfolgt danach.") : konturText("Cumulus für 15 Minuten mit deinen Finanzen verbinden.")
        defer{context.invalidate()}
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication,error:nil) else{throw SharedIssue.locked}
        let key=try hardware(context)
        return try SharedAPI(target:target,owner:key.publicKey,preview:preview){statement in try key.signature(for:statement)}
    }
}
#endif
