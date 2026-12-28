// Copyright © 2026 Turing Software, LLC
// SPDX-License-Identifier: Apache-2.0

public import RemoteDesktopCore
import Synchronization

/// What dialling a computer at one of its addresses came to.
public struct ReachedAddress: Sendable {
    /// How long the address takes to answer. `nil` where nothing was dialled to find out.
    public var latency: Duration?
    /// The connection that was opened, for the session to go on with.
    public var stream: (any ByteStream)?

    public init(latency: Duration? = nil, stream: (any ByteStream)? = nil) {
        self.latency = latency
        self.stream = stream
    }
}

/// Dials all addresses of a computer at once and hands them out, the quickest to answer first.
///
/// An address is dialled at the port the session needs, so that one that answers can be used, whatever
/// the network does to pings, and the session goes on with that same connection. Addresses that have
/// not answered are waited for while others are tried.
struct AddressRace {
    /// An address that answers this quickly is on the local network: no other is worth waiting for.
    static let near: Duration = .milliseconds(10)
    /// How long the first answer waits for a quicker address. Finding a `.local` name's address can
    /// take longer than a whole round trip through a VPN.
    static let patience: Duration = .milliseconds(100)
    /// How long after the start an address may still answer, once another has. A computer that has
    /// answered is awake, and a VPN that comes up on demand is up by then. When reconnecting it is
    /// enough that another has failed: it may be the one to dial again.
    static let limit: Duration = .seconds(5)

    private enum Event: Sendable {
        case answered(Int, ReachedAddress)
        case failed(ConnectionFailure)
        case patienceEnded
        case limitReached
    }

    private let places: [ComputerConfiguration]
    private let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private var tasks: [Task<Void, Never>] = []
    private var answers: [(place: Int, reached: ReachedAddress)] = []
    private var dialling: Int
    private var isWaitingForBetter = false
    private var hasWaited = false
    private var hasLimit = false
    private var isOver = false
    private let started = ContinuousClock.now
    private let isReconnecting: Bool
    /// Why addresses could not be reached.
    private(set) var failures: [ConnectionFailure] = []
    /// Some address was not reached.
    var isIncomplete: Bool { dialling > 0 || !failures.isEmpty }
    /// An address has been handed out: a connection opened after that would only lie open.
    private let hasBegun = Flag()

    private final class Flag: Sendable {
        let isSet = Atomic(false)
    }

    init(_ places: [ComputerConfiguration], isReconnecting: Bool = false, transports: any TransportFactory) {
        self.places = places
        self.isReconnecting = isReconnecting
        dialling = places.count
        (events, continuation) = AsyncStream.makeStream()
        for (index, place) in places.enumerated() {
            tasks.append(Task { [continuation, hasBegun] in
                do throws(ConnectionFailure) {
                    var reached = try await transports.reach(place)
                    if hasBegun.isSet.load(ordering: .relaxed) { reached.stream = nil }
                    continuation.yield(.answered(index, reached))
                } catch {
                    continuation.yield(.failed(error))
                }
            })
        }
    }

    /// The best address not handed out yet, once there is one; `nil` when none is left, or when the
    /// task was cancelled.
    mutating func next() async -> (computer: ComputerConfiguration, stream: (any ByteStream)?)? {
        while true {
            if let best = answers.indices.min(by: { (latency(of: $0), answers[$0].place) < (latency(of: $1), answers[$1].place) }) {
                let isNear = answers[best].reached.latency.map { $0 <= Self.near } ?? false
                if dialling == 0 || hasWaited || isNear { return handOut(best) }
                if !isWaitingForBetter {
                    isWaitingForBetter = true
                    tasks.append(Task { [continuation] in
                        try? await Task.sleep(for: Self.patience)
                        continuation.yield(.patienceEnded)
                    })
                }
            } else if dialling == 0 || isOver {
                return nil
            } else if !hasLimit, hasBegun.isSet.load(ordering: .relaxed) || isReconnecting && !failures.isEmpty {
                // Set only now, so that it comes after the answers there are already.
                hasLimit = true
                tasks.append(Task { [continuation, started] in
                    try? await Task.sleep(until: started + Self.limit)
                    continuation.yield(.limitReached)
                })
            }
            var iterator = events.makeAsyncIterator()
            switch await iterator.next() {
            case .answered(let place, var reached):
                dialling -= 1
                if hasBegun.isSet.load(ordering: .relaxed) { reached.stream = nil }
                answers.append((place, reached))
            case .failed(let failure):
                dialling -= 1
                failures.append(failure)
            case .patienceEnded:
                hasWaited = true
            case .limitReached:
                isOver = true
            case nil:
                return nil
            }
        }
    }

    /// Gives up on the addresses that have not answered.
    func stop() {
        for task in tasks { task.cancel() }
        continuation.finish()
    }

    private func latency(of answer: Int) -> Duration { answers[answer].reached.latency ?? .zero }

    private mutating func handOut(_ best: Int) -> (computer: ComputerConfiguration, stream: (any ByteStream)?) {
        hasBegun.isSet.store(true, ordering: .relaxed)
        hasWaited = true
        let answer = answers.remove(at: best)
        for index in answers.indices { answers[index].reached.stream = nil }
        return (places[answer.place], answer.reached.stream)
    }
}
