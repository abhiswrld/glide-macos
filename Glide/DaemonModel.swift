//
//  DaemonModel.swift
//  Glide
//
//  Created by Abhinav on 9/15/26.
//

import Foundation
import GlideCore

@MainActor
final class DaemonModel: ObservableObject {
    nonisolated(unsafe) static var shared: DaemonModel?

    @Published var limit: Int?
    @Published var lastError: String?
    @Published var lastHardwareError: String?
    @Published var isConnected: Bool = false
    @Published var backendName: String?

    private var conn: NSXPCConnection?

    private func connection() -> NSXPCConnection {
        if let conn { return conn }

        let c = NSXPCConnection(machServiceName: GlideXPC.serviceName, options: .privileged)
        c.remoteObjectInterface = NSXPCInterface(with: GlideDaemonProtocol.self)

        let onInvalid: () -> Void = {
            Task { @MainActor in
                DaemonModel.shared?.connectionDied()
            }
        }
        c.invalidationHandler = onInvalid
        c.resume()

        conn = c
        return c
    }

    private func connectionDied() {
        conn = nil
        limit = nil
        isConnected = false
        backendName = nil
    }

    private var proxy: GlideDaemonProtocol {
        let errorHandler: (Error) -> Void = { _ in
            Task { @MainActor in
                DaemonModel.shared?.connectionDied()
            }
        }
        let raw = connection().remoteObjectProxyWithErrorHandler(errorHandler)
        return raw as! GlideDaemonProtocol
    }

    private var retryWorkItem: DispatchWorkItem?

    func connect(retryCount: Int = 0) {
        retryWorkItem?.cancel()
        retryWorkItem = nil

        let p = proxy
        p.ping { reply in
            Task { @MainActor in
                guard let m = DaemonModel.shared else { return }
                if let openParen = reply.lastIndex(of: "("),
                   let closeParen = reply.lastIndex(of: ")"),
                   openParen < closeParen {
                    m.backendName = String(reply[reply.index(after: openParen)..<closeParen])
                } else {
                    m.backendName = "legacy"
                }
            }
        }
        let onReply: (Int) -> Void = { limit in
            Task { @MainActor in
                guard let m = DaemonModel.shared else { return }
                m.isConnected = true
                m.lastError = nil
                
                let savedLimit = UserDefaults.standard.integer(forKey: "userSetChargeLimit")
                
                if limit < 0 {
                    // Fresh install
                    m.setLimit(80)
                } else if limit == 100 && savedLimit >= 60 && savedLimit < 100 {
                    // Restore previously saved limit on launch if the daemon was reset to 100
                    m.setLimit(savedLimit)
                } else {
                    m.limit = limit
                }
            }
        }
        p.getLimit(withReply: onReply)

        // If connection fails shortly after launchctl kickstart, retry a few times.
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, !self.isConnected, retryCount < 6 else { return }
                self.connect(retryCount: retryCount + 1)
            }
        }
        retryWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + min(2.0, 0.5 * Double(retryCount + 1)), execute: item)
    }

    func setLimit(_ value: Int, persist: Bool = true) {
        // optimistic: value is validated locally before it ever leaves, so the
        // UI moves instantly; on a real error we re-sync from the daemon
        limit = value
        lastError = nil

        if persist, (60...100).contains(value) {
            UserDefaults.standard.set(value, forKey: "userSetChargeLimit")
        }

        let p = proxy
        let onReply: (String?) -> Void = { error in
            Task { @MainActor in
                guard let m = DaemonModel.shared else { return }
                if let error {
                    m.lastError = error
                    m.limit = nil
                    m.connect()
                } else {
                    m.limit = value
                }
            }
        }
        p.setLimit(value, withReply: onReply)
    }

    func setForceDischarge(_ enabled: Bool) {
        let p = proxy
        p.setForceDischarge(enabled) { error in
            Task { @MainActor in
                guard let m = DaemonModel.shared else { return }
                if let error {
                    m.lastHardwareError = "Force Discharge: \(error)"
                    if enabled {
                        UserDefaults.standard.set(false, forKey: "forceDischargeEnabled")
                        UserDefaults.standard.set(false, forKey: "isForceDischarging")
                    }
                } else {
                    m.lastHardwareError = nil
                }
            }
        }
    }

    func setMagSafeLED(_ color: Int) {
        let p = proxy
        p.setMagSafeLED(color) { error in
            Task { @MainActor in
                guard let m = DaemonModel.shared else { return }
                if let error {
                    m.lastHardwareError = "MagSafe LED: \(error)"
                } else {
                    m.lastHardwareError = nil
                }
            }
        }
    }
}
