import Foundation
import ImageIO

// In-VM protocol. Control is line-delimited JSON from the host. In the other
// direction only a short set of status bytes and bounded JPEGs are accepted.
final class VirtualDesk {
    let mode:String
    let folder:URL
    private let machine=Machine()
    private var buffer=Data()
    private var program:Data?
    private var sent=0
    private var ready=false
    private var active=true
    private var hasFrame=false
    private var lastDisplay:Data?
    private var watchdog:DispatchWorkItem?
    var onFrame:((Data)->Void)?
    var onEnd:((String)->Void)?
    #if VMTEST
    var log:((Data)->Void)?
    #endif

    static let modes=["poster","desk","python","raw"]
    static let width=1152,height=720
    static var bundled:URL? {
        guard let root=Bundle.main.resourceURL else{return nil}
        let path=root.appendingPathComponent("Virtual",isDirectory:true)
        #if arch(arm64)
        if (try? path.appendingPathComponent("Image").checkResourceIsReachable()) == true &&
           (try? path.appendingPathComponent("Guest.gz").checkResourceIsReachable()) == true &&
           Machine.supported {return path}
        #endif
        return nil
    }
    init(mode:String,folder:URL,program:Data?=nil) {
        self.mode=mode;self.folder=folder;self.program=program
    }
    func start()throws{
        guard Self.modes.contains(mode), (program?.count ?? 0)<=262144 else{throw Machine.ErrorType.unsupported}
        machine.output={ [weak self] chunk in
            DispatchQueue.main.async{self?.receive(chunk)}
        }
        #if VMTEST
        machine.log=log
        #endif
        machine.failure={ [weak self] _ in self?.finish("The Linux guest shut down.") }
        try machine.boot(folder)
        let task=DispatchWorkItem{[weak self] in self?.finish("The virtual desktop didn't start. Check that this Mac has enough free memory.")}
        watchdog=task
        DispatchQueue.main.asyncAfter(deadline:.now()+22,execute:task)
    }
    func input(_ m:[String:Any]){
        guard active,hasFrame else{return}
        send(m)
    }
    // Host-initiated export. Only decoded display pixels leave the VM, never
    // an arbitrary guest file or path. The poster rectangle is fixed by its app.
    func snapshot()->Data? {
        guard let lastDisplay,let src=CGImageSourceCreateWithData(lastDisplay as CFData,nil),
              let screen=CGImageSourceCreateImageAtIndex(src,0,nil) else{return nil}
        let image:CGImage
        if mode=="poster",let poster=screen.cropping(to:CGRect(x:92,y:60,width:478,height:606)){
            image=poster
        }else{image=screen}
        let bytes=NSMutableData()
        guard let dest=CGImageDestinationCreateWithData(bytes,"public.png" as CFString,1,nil) else{return nil}
        CGImageDestinationAddImage(dest,image,nil)
        return CGImageDestinationFinalize(dest) ? bytes as Data:nil
    }
    private func send(_ m:[String:Any]){
        if var data=try? JSONSerialization.data(withJSONObject:m,options:.withoutEscapingSlashes){
            data.append(10);machine.send(data)
        }
    }
    private func receive(_ data:Data) {
        guard active else{return}
        buffer.append(data)
        while buffer.count>=5 {
            let tag=buffer[buffer.startIndex]
            let size=buffer.dropFirst().prefix(4).reduce(0){($0<<8)|Int($1)}
            guard size<=1_850_000 else{finish("Unexpected virtual display data.");return}
            guard buffer.count>=size+5 else{return}
            let packet=Data(buffer.dropFirst(5).prefix(size))
            buffer.removeFirst(size+5)
            switch tag {
            case 82 where !ready && size==0: // R
                ready=true
                send(["mode":mode,"length":program?.count ?? 0])
            case 67 where ready && size==0: // C
                guard let program,sent<program.count else{finish("Unexpected program request.");return}
                let end=min(program.count,sent+1024)
                send(["chunk":program.subdata(in:sent..<end).base64EncodedString()])
                sent=end
                if sent==program.count{self.program=nil}
            case 74 where ready: // J
                guard program==nil,packet.starts(with:[255,216,255]),packet.suffix(2)==Data([255,217]),
                      let source=CGImageSourceCreateWithData(packet as CFData,nil),
                      let info=CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [String:Any],
                      info[kCGImagePropertyPixelWidth as String] as? Int==Self.width,
                      info[kCGImagePropertyPixelHeight as String] as? Int==Self.height else{
                    finish("The guest sent an invalid frame.");return
                }
                watchdog?.cancel()
                hasFrame=true
                lastDisplay=packet
                onFrame?(packet)
                if active{send(["op":"ack"])}
            case 81:
                finish(hasFrame ? "The Linux app closed." : "The program exited before drawing a window. Check that it uses the supported Linux libraries.")
                return
            default:
                finish("The Linux app stopped. Try the built-in studio or another compatible program.")
                return
            }
        }
    }
    private func finish(_ reason:String){
        guard active else{return}
        stop()
        onEnd?(reason)
    }
    func stop(){
        guard active else{return}
        active=false;watchdog?.cancel();machine.halt()
        buffer=Data();program=nil;lastDisplay=nil
    }
    deinit {stop()}
}
