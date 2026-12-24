import Foundation
import IOKit
import IOKit.pwr_mgt
import GlideCore

let args = Array(CommandLine.arguments.dropFirst())

// ---- XPC service mode (default when run by launchd) ----
final class Daemon: NSObject, GlideDaemonProtocol, @unchecked Sendable {
    private let stateLock = NSLock()
    private var _forceDischargeActive = false

    var isForceDischargeActive: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _forceDischargeActive
    }

    private func setForceDischargeState(_ active: Bool) {
        stateLock.lock()
        _forceDischargeActive = active
        stateLock.unlock()
    }

    func setLimit(_ limit: Int, withReply reply: @escaping (String?) -> Void) {
        do {
            try ChargeLimiter.setLimit(limit)
            reply(nil)
        } catch {
            reply("\(error)")
        }
    }

    func getLimit(withReply reply: @escaping (Int) -> Void) {
        reply(ChargeLimiter.readLimit() ?? -1)
    }

    func ping(withReply reply: @escaping (String) -> Void) {
        reply("glide-daemon \(GlideCore.version) (\(ChargeLimiter.currentBackend.rawValue))")
    }

    func setForceDischarge(_ enabled: Bool, withReply reply: @escaping (String?) -> Void) {
        do {
            guard let client = SMC.shared else {
                reply("failed to connect to SMC")
                return
            }

            let adapterKeys: [(key: String, enable: [UInt8], disable: [UInt8])] = [
                ("CHIE", [0x08], [0x00]),
                ("CH0J", [0x01], [0x00]),
                ("CH0I", [0x01], [0x00]),
            ]

            for entry in adapterKeys {
                if (try? client.readKey(entry.key)) != nil {
                    try client.writeKey(entry.key, bytes: enabled ? entry.enable : entry.disable)
                    setForceDischargeState(enabled)
                    if !enabled {
                        ChargeLimiter.reconcile(forceDischargeActive: false)
                    }
                    reply(nil)
                    return
                }
            }

            reply("No supported SMC force discharge key found on this Mac.")
        } catch {
            reply("\(error)")
        }
    }

    func setMagSafeLED(_ color: Int, withReply reply: @escaping (String?) -> Void) {
        do {
            guard let client = SMC.shared else {
                reply("failed to connect to SMC")
                return
            }

            // 0 = default behavior (let SMC decide)
            // 1 = green
            // 2 = orange
            // 3 = off
            if (try? client.readKey("ACLC")) != nil {
                try client.writeKey("ACLC", bytes: [UInt8(color)])
                reply(nil)
            } else {
                reply("MagSafe LED control not supported on this Mac (ACLC key missing).")
            }
        } catch {
            reply("\(error)")
        }
    }
}

private final class PowerWatcher {
    private static let msgCanSystemSleep: UInt32 = 0xE000_0270
    private static let msgSystemWillSleep: UInt32 = 0xE000_0280
    private static let msgSystemHasPoweredOn: UInt32 = 0xE000_0300

    private let daemon: Daemon
    private let workQueue: DispatchQueue
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0

    init(daemon: Daemon, workQueue: DispatchQueue) {
        self.daemon = daemon
        self.workQueue = workQueue
    }

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let port = IORegisterForSystemPower(context, &notifyPort, { refcon, _, messageType, messageArgument in
            guard let refcon else { return }
            let watcher = Unmanaged<PowerWatcher>.fromOpaque(refcon).takeUnretainedValue()
            watcher.handle(messageType: messageType, messageArgument: messageArgument)
        }, &notifier)

        guard port != 0, let notifyPort else { return }
        rootPort = port
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(), .defaultMode)
    }

    private func handle(messageType: UInt32, messageArgument: UnsafeMutableRawPointer?) {
        switch messageType {
        case Self.msgCanSystemSleep:
            IOAllowPowerChange(rootPort, Int(bitPattern: messageArgument))
        case Self.msgSystemWillSleep:
            workQueue.sync {
                ChargeLimiter.prepareForSleep()
            }
            IOAllowPowerChange(rootPort, Int(bitPattern: messageArgument))
        case Self.msgSystemHasPoweredOn:
            workQueue.async { [daemon] in
                ChargeLimiter.reconcile(forceDischargeActive: daemon.isForceDischargeActive)
            }
        default:
            break
        }
    }
}

func runService() {
    let listener = NSXPCListener(machServiceName: GlideXPC.serviceName)
    let delegate = Daemon()
    listener.delegate = delegate
    listener.resume()

    let reconcileQueue = DispatchQueue(label: "com.abhinav.glide-daemon.reconcile", qos: .utility)
    var timer: DispatchSourceTimer?
    var powerWatcher: PowerWatcher?

    if ChargeLimiter.needsActivePolling {
        reconcileQueue.async {
            ChargeLimiter.reconcile(forceDischargeActive: delegate.isForceDischargeActive)
        }

        let t = DispatchSource.makeTimerSource(queue: reconcileQueue)
        t.schedule(deadline: .now() + .seconds(5), repeating: .seconds(5), leeway: .seconds(1))
        t.setEventHandler {
            ChargeLimiter.reconcile(forceDischargeActive: delegate.isForceDischargeActive)
        }
        t.resume()
        timer = t

        let watcher = PowerWatcher(daemon: delegate, workQueue: reconcileQueue)
        watcher.start()
        powerWatcher = watcher
    }

    withExtendedLifetime((timer, powerWatcher)) {
        print("glide-daemon \(GlideCore.version) — listening on \(GlideXPC.serviceName) [backend: \(ChargeLimiter.currentBackend.rawValue)]")
        RunLoop.main.run()
    }
}

extension Daemon: NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(with: GlideDaemonProtocol.self)
        newConnection.exportedObject = self
        newConnection.resume()
        return true
    }
}

// ---- CLI mode (for testing) ----
switch args.first {
case "set":
    guard geteuid() == 0 else { print("run with sudo"); exit(1) }
    guard let value = Int(args.count > 1 ? args[1] : "") else {
        print("usage: sudo glide-daemon set <20-100>"); exit(1)
    }
    do {
        try ChargeLimiter.setLimit(value)
        print("limit set to \(value)% [backend: \(ChargeLimiter.currentBackend.rawValue)]")
    } catch {
        print("failed: \(error)"); exit(1)
    }
case "limit":
    if let limit = ChargeLimiter.readLimit() {
        print("current limit: \(limit)% [backend: \(ChargeLimiter.currentBackend.rawValue)]")
    } else {
        print("no limit readable (backend: \(ChargeLimiter.currentBackend.rawValue))")
    }
case "status":
    print(ChargeLimiter.statusSummary())
case "xpc":
    // client mode — talks to the running daemon the same way the app will
    let conn = NSXPCConnection(machServiceName: GlideXPC.serviceName, options: .privileged)
    conn.remoteObjectInterface = NSXPCInterface(with: GlideDaemonProtocol.self)
    conn.resume()

    guard let proxy = conn.remoteObjectProxyWithErrorHandler({ error in
        print("XPC connection failed: \(error)")
        exit(1)
    }) as? GlideDaemonProtocol else {
        print("failed to create proxy")
        exit(1)
    }

    let done = DispatchSemaphore(value: 0)

    proxy.ping { reply in
        print("ping      → \(reply)")
        done.signal()
    }
    done.wait()

    proxy.getLimit { limit in
        print("getLimit  → \(limit)")
        done.signal()
    }
    done.wait()

    if args.count > 1, let value = Int(args[1]) {
        proxy.setLimit(value) { error in
            print("setLimit(\(value)) → \(error ?? "ok")")
            done.signal()
        }
        done.wait()
    }

    print("XPC round trip OK")
    exit(0)
default:
    runService()
}
