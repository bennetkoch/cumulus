import SwiftUI
import KonturCore

extension SharedSession {
    func money(_ n:Int)->String { KonturLanguage.amount(n,unit:unit) }
    static func date(_ iso:String)->String {
        KonturLanguage.date(iso)
    }
    static func time(_ iso:String?)->String {
        guard let iso,let d=SharedReport.timestamp(iso) else{return konturText("unbekannt")}
        return d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(KonturLanguage.locale))
    }
}
struct SharedHome:View {
    @Environment(\.konturPalette) var skin
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var workspace:Workspace
    let r:SharedReport
    private var figures:SharedReport.Figures?{r.body.summary.currencies[s.unit]}
    private var m:SharedReport.Month? {figures?.months[s.month]}
    private var review:Int {figures?.review ?? 0}
    private var previous:SharedReport.Month?{figures?.months[Book.shift(s.month,-1)]}
    private var monthEntries:[SharedReport.Transaction] {r.transactions(unit:s.unit).filter{$0.date.hasPrefix(s.month)}}
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:10){
                VStack(alignment:.leading,spacing:12){
                    Text(konturText("Ausgaben nach Erstattungen")).foregroundStyle(skin.quiet).font(.system(size:15,weight:.medium))
                    Text(m.map{$0.booked==0 ? "–":s.money($0.spending)} ?? "–")
                        .numeric(66).lineLimit(1).minimumScaleFactor(0.5)
                    if let m, m.booked>0 {
                        HStack(spacing:20){
                            VStack(alignment:.leading,spacing:4){
                                Text(konturText("Einnahmen")).muted()
                                Text(s.money(m.income)).numeric(18)
                            }
                            Divider().frame(height:31)
                            VStack(alignment:.leading,spacing:4){
                                Text(konturText("Differenz")).muted()
                                Text(s.money(m.income-m.spending)).numeric(18).foregroundStyle(m.income>=m.spending ? skin.accent:skin.signal)
                            }
                        }
                        Text(m.booked==1 ? konturText("1 Buchung · Umbuchungen und Kredite zählen separat"):(KonturLanguage.english ? "\(m.booked) transactions · Transfers and loans counted separately" : "\(m.booked) Buchungen · Umbuchungen und Kredite zählen separat")).muted(12)
                    }else{Text(konturText("Für diesen Monat liegen keine gebuchten Umsätze vor.")).muted()}
                    HStack(spacing:12){
                        Action(konturText("Buchungen"),"arrow.right",.solid){s.browse(.all,inMonth:s.month)}
                        Action(konturText("Im Web öffnen"),"safari",.outline){s.openWeb()}
                    }.padding(.top,7)
                }.frame(maxWidth:.infinity,alignment:.leading)
                HomeCards().frame(maxWidth:415).frame(height:286).accessibilityHidden(true)
            }.padding(.top,-15).padding(.bottom,6)
            Rule()
            HStack(spacing:26){
                shortcut(.orbit, konturText("Agent fragen")) {
                    if s.companion { s.page = .agents } else { workspace.openDevices(at: .agents) }
                }
                Rectangle().fill(skin.edge).frame(width:1,height:35)
                shortcut(.papers, s.companion ? konturText("Ausgaben") : "Dashboards") {
                    if s.companion { s.browse(.spending) } else { workspace.openDevices(at: .lab) }
                }
                Rectangle().fill(skin.edge).frame(width:1,height:35)
                shortcut(.stack,review > 0 ? (KonturLanguage.english ? "Review \(review)" : "\(review) prüfen") : konturText("Konten")) {
                    if review > 0 { s.browse(.review) } else { s.page = .accounts }
                }
            }.padding(.vertical,17)
            Rule()
            HStack(alignment:.top,spacing:32){
                groups
                VStack(spacing:16){
                    HStack(spacing:10){
                        Text(konturText("Letzte Buchungen")).subheading()
                        Spacer()
                        Image(systemName:"arrow.up.right").foregroundStyle(skin.quiet)
                    }.contentShape(Rectangle()).onTapGesture{s.browse(.all,inMonth:s.month)}
                    if monthEntries.isEmpty {Text(konturText("Noch keine Buchungen.")).muted()}
                    ForEach(Array(monthEntries.prefix(4))){row in
                        Button{ s.edit(.transaction(row.id)) }label:{
                            HStack(spacing:10){
                                BankEmblem(item:r.account(row.account),size:31)
                                VStack(alignment:.leading,spacing:3){
                                    Text(row.merchant.isEmpty ? row.account : row.merchant).fontWeight(.medium).lineLimit(1)
                                    Text(SharedSession.date(row.date)+(row.status=="booked" ? "" : " · "+row.stateText)).muted(11)
                                }
                                Spacer()
                                Text(s.money(row.amount)).numeric(13).lineLimit(1).foregroundStyle(row.status=="review" ? skin.signal:skin.text)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                    Rule()
                    HStack(spacing:8){Text(konturText("Vorgemerkt")).muted();Spacer()
                        Button(figures?.pending==1 ? konturText("1 Umsatz"):(KonturLanguage.english ? "\(figures?.pending ?? 0) transactions" : "\(figures?.pending ?? 0) Umsätze")){s.browse(.pending)}.buttonStyle(.plain).foregroundStyle(skin.accent)
                    }
                }.padding(22).card().frame(minWidth:327,maxWidth:395)
            }.padding(.top,27)
        }
    }
    private func shortcut(_ kind:KonturArtwork.Shape,_ text:String,_ go:@escaping ()->Void)->some View {
        Button(action:go){
            HStack(spacing:12){HorizonGlyph(kind).frame(width:49,height:49);Text(text).font(.system(size:15,weight:.medium))
                Spacer();Image(systemName:"arrow.up.right").foregroundStyle(skin.quiet)
            }.frame(maxWidth:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var groups:some View {
        let totals=m?.categories ?? [:]
        let labels=totals.keys.sorted{(totals[$0] ?? 0)==(totals[$1] ?? 0) ? $0<$1:(totals[$0] ?? 0)>(totals[$1] ?? 0)}
        let high=max(1,totals.values.map{abs($0)}.max() ?? 1)
        return VStack(alignment:.leading,spacing:5){
            HStack{
                Text(konturText("Ausgaben")).subheading();Spacer()
                Text((KonturLanguage.english ? "\(labels.count) categories" : "\(labels.count) Kategorien")).muted(12)
            }.padding(.bottom,6)
            if labels.isEmpty{Text(konturText("Noch keine gebuchten Käufe oder Erstattungen.")).muted().padding(.vertical,18)}
            ForEach(labels,id:\.self){label in
                let value=totals[label] ?? 0
                Button{ s.browse(.spending,category:label,inMonth:s.month) }label:{
                    HStack(spacing:14){
                        Glyph(group:SharedReport.bucket(label))
                        VStack(alignment:.leading,spacing:8){
                            HStack{Text(KonturLanguage.category(label)).fontWeight(.medium).lineLimit(1);Spacer()
                                Text(s.money(value)).numeric()
                            }
                            GeometryReader{g in
                                Capsule().fill(skin.edge).overlay(alignment:.leading){
                                    Capsule().fill(value>=0 ? skin.accent:skin.counter).frame(width:g.size.width*CGFloat(abs(value))/CGFloat(high))
                                }
                            }.frame(height:4)
                        }
                        Image(systemName:"chevron.right").font(.system(size:11)).foregroundStyle(skin.quiet)
                    }.padding(.vertical,9).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Rule()
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
extension SharedReport.Transaction {
    var stateText:String { status=="pending" ? konturText("Vorgemerkt") : status=="review" ? konturText("Prüfen") : konturText("Gebucht") }
    var typeText:String { ["purchase":konturText("Ausgabe"),"income":konturText("Einnahme"),"refund":konturText("Erstattung"),"repayment":konturText("Rückzahlung"),"transfer":konturText("Umbuchung"),"other":konturText("Sonstiges")][kind] ?? konturText("Offen") }
    var headline:String {merchant.isEmpty ? typeText:merchant}
}
struct BankEmblem:View {
    @Environment(\.konturPalette) var skin
    let item:SharedReport.Account?
    var size:CGFloat=39
    private struct Crop:Decodable {
        let x, y, width:Double
        var valid:Bool{ x>=0 && y>=0 && width>=0.25 && width<=1 && x+width<=1 && y+width<=1 }
    }
    private static var logos=[String:(NSImage,Crop)]()
    private static func mark(_ provider:String?)->(NSImage,Crop)?{
        guard let id=provider?.lowercased().replacingOccurrences(of:" ",with:"-"),
              id.range(of:#"^[a-z0-9-]{1,40}\z"#,options:.regularExpression) != nil else{return nil}
        if let image=logos[id]{return image}
        let base=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Kontur/Icons")
        func bytes(_ ext:String,cap:Int)->Data? {
            let url=base.appendingPathComponent(id+ext)
            guard let values=try? url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                  values.isRegularFile==true,values.isSymbolicLink==false,let length=values.fileSize,(1...cap).contains(length)
            else{return nil}
            return try? Data(contentsOf:url)
        }
        guard let data=bytes(".icon",cap:800000),let image=NSImage(data:data) else{return nil}
        var crop=Crop(x:0,y:0,width:1)
        if let info=bytes(".json",cap:1024),let value=try? JSONDecoder().decode(Crop.self,from:info),value.valid{crop=value}
        logos[id]=(image,crop)
        return (image,crop)
    }
    var body:some View{
        Group{
            if let (logo,crop)=Self.mark(item?.provider){
                let full=size/crop.width
                Image(nsImage:logo).resizable().interpolation(.high).scaledToFill()
                    .frame(width:full,height:full)
                    .offset(x:full*(0.5-crop.x)-size/2,y:full*(0.5-crop.y)-size/2)
            }else if let icon=item?.icon,let tint=item?.color{
                ChoiceMark(icon:icon,tint:tint,size:size)
            }else{
                Image(systemName:item?.kind=="loan" ? "percent":item?.kind=="card" ? "creditcard":"building.columns")
                    .foregroundStyle(skin.accent).frame(width:size,height:size).background(skin.wash)
            }
        }.frame(width:size,height:size).clipShape(RoundedRectangle(cornerRadius:size*0.29,style:.continuous))
            .overlay(alignment:.bottomTrailing){
                if let item,let icon=item.icon,let color=item.color,
                   (icon != item.defaultIcon || color != item.defaultColor),Self.mark(item.provider) != nil{
                    ChoiceMark(icon:icon,tint:color,size:size*0.5)
                        .background(skin.canvas,in:RoundedRectangle(cornerRadius:size*0.15))
                        .overlay(RoundedRectangle(cornerRadius:size*0.15).stroke(skin.edge))
                        .offset(x:size*0.07,y:size*0.07)
                }
            }
            .shadow(color:.black.opacity(skin.depth*0.32),radius:4,y:2).accessibilityHidden(true)
    }
}

struct HomeCards: View {
    var body: some View {
        HorizonCards(
            artwork: KonturSkyResource.image.map { Image(nsImage: $0).interpolation(.high) },
            brand: ContourMark.cloud.map { Image(nsImage: $0).interpolation(.high) }
        )
    }
}
