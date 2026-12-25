//
//  ThreadOperator.swift
//  DebugSwift
//
//  Created by Matheus Gois on 15/12/23.
//  Copyright © 2023 apple. All rights reserved.
//

import Foundation

final class ThreadOperator: NSObject {
    private let thread: Thread
    private let modes: [RunLoop.Mode]

    override init() {
        self.thread = Thread.current

        if let mode = RunLoop.current.currentMode {
            self.modes = [mode, .default].map { $0 }
        } else {
            self.modes = [.default]
        }

        super.init()
    }

    func execute(_ operation: @escaping () -> Void) {
        let callback = Callback(operation)
        callback.perform(
            #selector(Callback.invoke),
            on: thread,
            with: nil,
            waitUntilDone: false,
            modes: modes.map(\.rawValue)
        )
    }

    private final class Callback: NSObject {
        let operation: () -> Void

        init(_ operation: @escaping () -> Void) {
            self.operation = operation
        }

        @objc func invoke() {
            operation()
        }
    }
}
