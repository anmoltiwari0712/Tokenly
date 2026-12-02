import Testing
@testable import TokenlyData

struct DevPortTests {
    @Test func parsesLsofListeningPortsFiltersSystemDaemonsAndResolvesWorkspaces() {
        let lsofOutput = """
        p101
        cControlCenter
        n*:7000
        p202
        cnode
        n[::1]:3000
        n127.0.0.1:3000
        p303
        cvite
        n*:5173
        p404
        cpython3
        n127.0.0.1:8000
        """

        let cwdOutput = """
        p202
        fcwd
        n/Users/dev/Work/tokenly-web
        p303
        fcwd
        n/Users/dev/Work/clove-ui
        """

        let cwds = DevPortParser.parseCwdOutput(cwdOutput)
        let ports = DevPortParser.parseLsof(lsofOutput, cwdsByPID: cwds)

        #expect(ports.count == 3)
        #expect(ports.map(\.port) == [3000, 5173, 8000])
        #expect(ports[0].command == "node")
        #expect(ports[0].workspaceName == "tokenly-web")
        #expect(ports[0].localhostURL?.absoluteString == "http://localhost:3000")
        #expect(ports[1].workspaceName == "clove-ui")
        #expect(ports[2].workspaceName == nil)
    }

    @Test func ignoresSystemHelperPortsAboveAndWithinRange() {
        let lsofOutput = """
        p88
        crapportd
        n*:49152
        p99
        cAirPlayXPCHelper
        n*:5000
        p555
        cbun
        n127.0.0.1:4321
        """

        let ports = DevPortParser.parseLsof(lsofOutput)
        #expect(ports.count == 1)
        #expect(ports[0].port == 4321)
        #expect(ports[0].command == "bun")
    }
}
