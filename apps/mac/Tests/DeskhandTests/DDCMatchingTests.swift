import Testing
@testable import DeskhandApp

@Suite struct DDCMatchingTests {
    @Test func framebufferAndServiceShareTheirDisplayPipe() {
        let framebuffer = "IOService:/AppleARMPE/arm-io@10F00000/AppleT603xIO/dispext1@0/IOMobileFramebufferShim"
        let service = "IOService:/AppleARMPE/arm-io@10F00000/AppleT603xIO/dcpext1@2E00000/AppleDCPExpert/"
            + "dispext1:dcpav-service-epic:0/DCPAVServiceProxy"
        #expect(DDCTransport.displayPipe(in: framebuffer) == "dispext1")
        #expect(DDCTransport.displayPipe(in: service) == "dispext1")
        #expect(DDCTransport.displayPipe(in: "IOService:/AppleARMPE/arm-io/dcp@0") == nil)
    }
}
