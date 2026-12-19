import Darwin
import Foundation

@main
struct EzdictMain {
    static func main() async {
        signal(SIGPIPE, SIG_IGN)
        let transport = IPCTransport()
        let services = DefaultStubServices()
        let app = EzdictApp(transport: transport, services: services)
        await app.run()
    }
}
