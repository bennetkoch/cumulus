import AppKit
import KonturCore
import SwiftUI
import UniformTypeIdentifiers

enum ReceiptPage {
    case create(String?),details(String)
    var title:String { switch self{case .create(let id):id==nil ? konturText("Beleg erfassen"):konturText("Gutschrift erfassen");case .details:konturText("Beleg")} }
}
enum ReceiptFiles {
    static func read(_ url:URL)throws->ReceiptAttachment {
        let fd=Darwin.open(url.path,O_RDONLY|O_NONBLOCK|O_CLOEXEC|O_NOFOLLOW)
        guard fd>=0 else{throw SharedIssue.input}
        let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? f.close()}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_mode & S_IFMT == S_IFREG,(12...Int64(ReceiptAttachment.limit)).contains(info.st_size) else{throw SharedIssue.input}
        var bytes=Data()
        while bytes.count<=ReceiptAttachment.limit,let part=try f.read(upToCount:min(65536,ReceiptAttachment.limit+1-bytes.count)),!part.isEmpty{bytes.append(part)}
        guard Int64(bytes.count)==info.st_size else{throw SharedIssue.input}
        return try ReceiptAttachment(bytes:bytes)
    }
    static func write(_ data:Data,to url:URL)throws{
        guard url.isFileURL else{throw SharedIssue.input}
        let fd=Darwin.open(url.path,O_WRONLY|O_NOFOLLOW|O_CLOEXEC|O_EXCL|O_CREAT,0o600)
        guard fd>=0 else{throw SharedIssue.input}
        let out=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        try out.write(contentsOf:data);try out.synchronize();try out.close()
    }
    static func size(_ bytes:Int)->String {ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)}
    static func format(_ type:String)->String{switch type{case "application/pdf":"PDF";case "image/png":"PNG";default:"JPEG"}}
    static func unit(_ type:String)->UTType{switch type{case "application/pdf":.pdf;case "image/png":.png;default:.jpeg}}
}

struct ReceiptShelf:View{
    @EnvironmentObject var s:SharedSession
    @Environment(\.konturPalette) var skin
    let report:SharedReport
    private enum Filter:String,CaseIterable {case current="Aktuell",pending="Offen",matched="Zugeordnet",archive="Archiv"}
    @State private var filter:Filter = .current
    @State private var search=""
    @State private var count=40
    var body:some View{
        Group{
            if let library=s.library,library.version==report.revision{
                shelf(library)
            }else{
                HStack(spacing:16){
                    if s.working{ProgressView().controlSize(.small)}
                    Text(s.working ? konturText("Belege werden geladen …"):konturText("Belegliste laden")).muted()
                    Spacer()
                    Action(konturText("Laden"),"arrow.clockwise",.outline){s.loadLibrary()}.disabled(!s.allowed)
                }.padding(25).card()
            }
        }.onAppear{if s.library==nil{s.loadLibrary()}}
         .onChange(of:report.revision){if s.library==nil{s.loadLibrary()}}
         .onChange(of:s.working){if !s.working && s.library==nil && s.issue==nil && s.allowed{s.loadLibrary()}}
    }
    private func matches(_ d:ReceiptLibrary.Document)->Bool{
        let include=switch filter {
        case .current:!d.isArchived
        case .pending:!d.isArchived && !d.closed
        case .matched:!d.isArchived && d.closed
        case .archive:d.isArchived
        }
        let name=search.trimmingCharacters(in:.whitespacesAndNewlines)
        return include && (name.isEmpty || [d.seller,d.reference ?? "",d.date,SharedSession.date(d.date),d.currency,
            KonturLanguage.amount(d.amount,unit:d.currency)].joined(separator:" ").localizedCaseInsensitiveContains(name))
    }
    private func shelf(_ lib:ReceiptLibrary)->some View{
        let all=lib.documents.filter(matches)
        return HStack(alignment:.top,spacing:32){
            VStack(alignment:.leading,spacing:15){
                Picker(konturText("Belege"),selection:$filter){ForEach(Filter.allCases,id:\.self){v in Text(konturText(v.rawValue)).tag(v)}}
                    .pickerStyle(.segmented).labelsHidden().onChange(of:filter){count=40}
                HStack{
                    Image(systemName:"magnifyingglass").foregroundStyle(skin.quiet)
                    TextField(konturText("Anbieter, Referenz, Datum oder Betrag"),text:$search).textFieldStyle(.plain).onChange(of:search){count=40}
                    if !search.isEmpty {Button{search=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel(konturText("Suche löschen"))}
                }.padding(13).card(skin.wash)
                LazyVStack(spacing:0){
                    if all.isEmpty{
                        Text(filter == .pending && search.isEmpty ? konturText("Alle offenen Belege sind zugeordnet."):konturText("Keine Belege in dieser Auswahl.")).muted().padding(.vertical,39)
                    }
                    ForEach(Array(all.prefix(count))){d in
                        Button{ s.edit(.receipt(.details(d.id))) }label:{row(d)}.buttonStyle(.plain)
                        Rule()
                    }
                    if all.count>count{
                        Action(konturText("Weitere laden"),"chevron.down",.outline){count+=40}.padding(.top,16)
                    }
                }
            }
            VStack(alignment:.leading,spacing:17){
                VStack(alignment:.leading,spacing:14){
                    Text(konturText("Übersicht")).subheading()
                    counter(konturText("Aktive Belege"),lib.totals.documents)
                    counter(konturText("Noch offen"),lib.totals.open)
                    counter(konturText("Zuordnungen"),lib.totals.allocations)
                    if lib.totals.invalid>0{counter(konturText("Prüfen"),lib.totals.invalid)}
                    Rule()
                    Action(konturText("Beleg erfassen"),"plus",.solid){s.edit(.receipt(.create(nil)))}.disabled(!s.allowed)
                    Action(konturText("Im Web öffnen"),"safari",.outline){s.openWeb("documents")}
                }.padding(22).card()
                Label(konturText("Nur für dich"),systemImage:"lock").fontWeight(.medium)
                Text(konturText("Dateien bleiben in deinem privaten Speicher. Agenten können bei eigener Freigabe die Daten vollständig zugeordneter Belege abrufen.")).muted(13).fixedSize(horizontal:false,vertical:true)
            }.frame(width:245,alignment:.leading)
        }
    }
    private func counter(_ name:String,_ number:Int)->some View{
        HStack{Text(name).muted();Spacer();Text(String(number)).monospacedDigit()}
    }
    private func row(_ doc:ReceiptLibrary.Document)->some View{
        HStack(spacing:13){
            Image(systemName:doc.amount<0 ? "arrow.uturn.backward":"doc.text").frame(width:38,height:38)
                .background(skin.wash,in:Circle()).foregroundStyle(skin.accent)
            VStack(alignment:.leading,spacing:5){
                Text(doc.seller).fontWeight(.medium).lineLimit(1)
                Text(SharedSession.date(doc.date)+(doc.files.isEmpty ? "":"  ·  "+String(doc.files.count)+(doc.files.count==1 ? konturText(" Datei"):konturText(" Dateien")))).muted(12)
            }
            Spacer(minLength:4)
            VStack(alignment:.trailing,spacing:5){
                Text(KonturLanguage.amount(doc.amount,unit:doc.currency)).numeric(16)
                Text(doc.isArchived ? konturText("Archiv"):doc.problem ? konturText("Zuordnung prüfen"):doc.closed ? konturText("Zugeordnet"):doc.allocated>0 ? konturText("Teilbetrag"):konturText("Offen"))
                    .font(.system(size:12)).foregroundStyle(doc.problem ? skin.signal:doc.closed ? skin.accent:skin.quiet)
            }
            Image(systemName:"chevron.right").font(.system(size:12)).foregroundStyle(skin.quiet)
        }.padding(.vertical,15).contentShape(Rectangle())
    }
}
