@MainActor
public protocol BikeService: AnyObject {
    var status: BikeStatus { get }

    func statusUpdates() -> AsyncStream<BikeStatus>
    func start()
    func stop()
}
