import Foundation
import Virtualization

// The guest has two console ports and entropy only. It has no network adapter,
// persistent disk, host filesystem, USB, clipboard, physical input or audio.
final class Machine: NSObject,VZVirtualMachineDelegate {
    private let console=Pipe()
    private let incoming=Pipe()
    private let outgoing=Pipe()
    private var vm:VZVirtualMachine?
    private var ended=false
    private let writeQueue=DispatchQueue(label:"local.twinpoint.vm.write")
    var log: ((Data)->Void)?
    var output: ((Data)->Void)?
    var failure: ((String)->Void)?
    enum ErrorType:Error {case unsupported}
    static var supported:Bool { VZVirtualMachine.isSupported }
    func boot(_ folder:URL)throws{
        guard Self.supported else{throw ErrorType.unsupported}
        let config=VZVirtualMachineConfiguration()
        let linux=VZLinuxBootLoader(kernelURL:folder.appendingPathComponent("Image"))
        linux.initialRamdiskURL=folder.appendingPathComponent("Guest.gz")
        linux.commandLine="console=hvc0 earlycon=hvc0 quiet loglevel=3 panic=-1 random.trust_cpu=on"
        config.bootLoader=linux
        config.cpuCount=2
        config.memorySize=1280*1024*1024
        config.entropyDevices=[VZVirtioEntropyDeviceConfiguration()]
        let logs=VZVirtioConsoleDeviceSerialPortConfiguration()
        logs.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:nil,fileHandleForWriting:console.fileHandleForWriting)
        let events=VZVirtioConsoleDeviceSerialPortConfiguration()
        events.attachment=VZFileHandleSerialPortAttachment(fileHandleForReading:outgoing.fileHandleForReading,fileHandleForWriting:incoming.fileHandleForWriting)
        config.serialPorts=[logs,events]
        try config.validate()
        let machine=VZVirtualMachine(configuration:config)
        vm=machine
        machine.delegate=self
        console.fileHandleForReading.readabilityHandler={ [weak self] h in
            let b=h.availableData
            if !b.isEmpty{self?.log?(b)}
        }
        incoming.fileHandleForReading.readabilityHandler={ [weak self] h in
            let b=h.availableData
            if !b.isEmpty{self?.output?(b)}
        }
        machine.start { [weak self] result in
            guard let self,!self.ended else{
                if machine.canStop {machine.stop{_ in _=machine}}
                return
            }
            if case .failure(let error)=result {self.died(error.localizedDescription)}
        }
    }
    func send(_ bytes:Data){
        guard !ended else{return}
        writeQueue.async { [weak self] in
            guard let self else{return}
            try? self.outgoing.fileHandleForWriting.write(contentsOf:bytes)
        }
    }
    func halt(){
        guard !ended else{return}
        ended=true
        console.fileHandleForReading.readabilityHandler=nil
        incoming.fileHandleForReading.readabilityHandler=nil
        if let machine=vm,machine.canStop {
            machine.stop { _ in _=machine }
        }
        vm=nil
    }
    func guestDidStop(_ virtualMachine:VZVirtualMachine){died("The virtual desktop shut down.")}
    func virtualMachine(_ virtualMachine:VZVirtualMachine,didStopWithError error:Error){died(error.localizedDescription)}
    private func died(_ reason:String){
        guard !ended else{return}
        halt()
        failure?(reason)
    }
}
