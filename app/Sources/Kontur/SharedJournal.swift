import SwiftUI
import KonturCore

struct SharedJournal:View {
    @EnvironmentObject var s:SharedSession
    @EnvironmentObject var model:Workspace
    @Environment(\.konturPalette) var skin
    let r:SharedReport
    private var filtered:[SharedReport.Transaction] {
        let needle=s.search.trimmingCharacters(in:.whitespaces)
        return r.transactions(unit:s.unit).filter{ t in
            s.filter.includes(t) && (s.account.isEmpty || t.account==s.account)
             && (s.category.isEmpty || t.label==s.category)
             && (s.entryMonth.isEmpty || t.date.hasPrefix(s.entryMonth))
             && (needle.isEmpty || [t.date,t.merchant,KonturLanguage.category(t.label),t.category,r.account(t.account)?.title ?? "",t.typeText,s.money(t.amount)].joined(separator:" ").localizedCaseInsensitiveContains(needle))
        }
    }
    var body:some View {
        let rows=filtered
        let accounts=r.body.accounts.filter{$0.currency==s.unit}
        let months=Set(r.body.entries.filter{$0.currency==s.unit}.map{String($0.date.prefix(7))}).union([r.month]).sorted(by:>)
        VStack(alignment:.leading,spacing:17){
            HStack(spacing:15){
                Picker("Status",selection:$s.filter){ForEach(FlowFilter.allCases,id:\.self){v in Text(konturText(v.rawValue)).tag(v)}}
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth:475)
                Spacer()
                if !s.companion{
                    Menu{
                        Button(konturText("Buchung erfassen")){s.edit(.inventory(.entry))}
                        Button(konturText("Datei abgleichen")){s.edit(.inventory(.statement))}
                        Button(konturText("Auswahl exportieren …")){s.edit(.inventory(.export(rows)))}.disabled(rows.isEmpty)
                    }label:{Image(systemName:"ellipsis.circle").font(.system(size:17))}
                     .menuStyle(.borderlessButton).fixedSize().help(konturText("Buchungen verwalten")).accessibilityLabel(konturText("Buchungen verwalten"))
                }
                HStack{
                    Image(systemName:"magnifyingglass").foregroundStyle(skin.quiet)
                    TextField(konturText("Buchung suchen"),text:$s.search).textFieldStyle(.plain)
                    if !s.search.isEmpty {Button{s.search=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}
                }.padding(.vertical,9).padding(.horizontal,14).frame(width:284).card(skin.control,stroke:false,r:12)
            }
            HStack(spacing:10){
                Picker(konturText("Konto"),selection:$s.account){
                    Text(konturText("Alle Konten")).tag("")
                    ForEach(accounts){a in Text(a.title).tag(a.id)}
                }.labelsHidden().frame(width:180)
                Picker(konturText("Zeitraum"),selection:$s.entryMonth){
                    Text(konturText("Alle Monate")).tag("")
                    ForEach(months,id:\.self){m in Text(model.month(m,year:true,long:true)).tag(m)}
                }.labelsHidden().frame(width:160)
                if !s.category.isEmpty{
                    Action(KonturLanguage.category(s.category),"xmark",.outline){s.category=""}
                }
                Spacer()
                if s.filter == .spending {
                    Text(konturText("Netto ")+s.money(rows.reduce(0){$0-$1.amount})).numeric().foregroundStyle(skin.accent)
                }
                Text((KonturLanguage.english ? "\(rows.count) matches" : "\(rows.count) Treffer")).muted(13)
                Button(konturText("Zurücksetzen")){s.browse()}.buttonStyle(.plain).foregroundStyle(skin.accent)
            }
            if rows.isEmpty {
                Text(konturText("Keine passenden Buchungen.")).muted().padding(.top,28)
            }
            LazyVStack(alignment:.leading,spacing:0){
                ForEach(rows){row in
                    Button{ s.edit(.transaction(row.id)) }label:{
                        HStack(spacing:14){
                            BankEmblem(item:r.account(row.account))
                            VStack(alignment:.leading,spacing:4){
                                Text(row.headline).fontWeight(.medium).lineLimit(1)
                                Text((r.account(row.account)?.title ?? row.account)+"  ·  "+SharedSession.date(row.date)).muted(12)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                            Text(row.isExpense ? KonturLanguage.category(row.label):row.typeText).lineLimit(1)
                              .foregroundStyle(skin.quiet).frame(width:180,alignment:.leading)
                            Text(row.stateText).font(.system(size:12,weight:.medium))
                              .foregroundStyle(row.status=="review" ? skin.signal:row.status=="booked" ? skin.quiet:skin.counter)
                              .frame(width:102,alignment:.leading)
                            Text(s.money(row.amount)).numeric(15).frame(width:138,alignment:.trailing).lineLimit(1).minimumScaleFactor(0.7)
                            Image(systemName:"chevron.right").font(.system(size:11)).foregroundStyle(skin.quiet)
                        }.padding(.vertical,14).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Rule()
                }
            }
        }
    }
}

struct SharedAccounts:View {
    @EnvironmentObject var s:SharedSession
    @Environment(\.konturPalette) var skin
    let r:SharedReport
    var body:some View{
        let accounts=r.body.accounts.filter{$0.currency==s.unit}
        let evidence=r.body.evidence.filter{$0.currency==s.unit}
        let assets=r.body.assets.filter{$0.currency==s.unit}
        let figures=r.body.summary.currencies[s.unit]
        HStack(alignment:.top,spacing:29){
            VStack(alignment:.leading,spacing:0){
                HStack{Text(konturText("Konten und Karten")).subheading();Spacer()
                    Text((KonturLanguage.english ? "\(accounts.count) in " : "\(accounts.count) in ")+s.unit).muted()
                    if !s.companion{
                        Menu{
                            Button(konturText("Manuelles Konto")){s.edit(.inventory(.account))}
                            Button(konturText("Wert erfassen")){s.edit(.inventory(.asset(nil)))}
                            Button(konturText("Datei abgleichen")){s.edit(.inventory(.statement))}
                            Button(konturText("Bank im Web verbinden")){s.openWeb()}
                        }label:{Image(systemName:"plus.circle").font(.system(size:17))}
                        .menuStyle(.borderlessButton).fixedSize().help(konturText("Konto oder Wert hinzufügen")).accessibilityLabel(konturText("Konto oder Wert hinzufügen"))
                    }
                }.padding(.bottom,14)
                ForEach(accounts){a in
                    HStack(spacing:13){
                        Button{s.browse(account:a.account)}label:{
                            HStack(spacing:14){
                                BankEmblem(item:a,size:42)
                                VStack(alignment:.leading,spacing:5){
                                    Text(a.title).fontWeight(.medium).lineLimit(1)
                                    Text(accountInfo(a)).muted(12).lineLimit(1)
                                    if a.linked{
                                        Text(konturText("Bankabruf ")+SharedSession.time(a.checked)).muted(11)
                                    }
                                }
                                Spacer()
                                VStack(alignment:.trailing,spacing:4){
                                    Text(a.balance.map{s.money($0)} ?? "–").numeric(16)
                                    Text(balanceInfo(a)).muted(11)
                                    if let date=a.asOf{Text(SharedSession.date(date)).muted(11)}
                                }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if !s.companion {
                            if !a.linked{
                                Action("","plusminus.circle",.normal){s.edit(.inventory(.balance(a.id)))}
                                  .help(konturText("Referenzsaldo erfassen")).accessibilityLabel(konturText("Referenzsaldo erfassen"))
                            }
                            Action("","pencil",.normal){s.edit(.label(a.id))}.help(konturText("Anzeigename und Position")).accessibilityLabel(konturText("Anzeigename und Position"))
                        }
                    }.padding(.vertical,16)
                    Rule()
                }
                SharedAssetList(assets:assets)
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(alignment:.leading,spacing:19){
                VStack(alignment:.leading,spacing:12){
                    Text(konturText("Liquidität")).subheading()
                    if let value=figures?.liquid{
                        Text(s.money(value)).numeric(29)
                        Text(konturText("Bestätigte Kontostände in ")+s.unit).muted(12)
                    }else{
                        Text(konturText("Noch unvollständig")).font(.system(size:19,weight:.medium)).foregroundStyle(skin.signal)
                        Text(konturText("Für die Summe fehlen aktuelle, bestätigte Kontostände. Verfügbare Beträge und Kreditrahmen bleiben getrennt.")).muted().fixedSize(horizontal:false,vertical:true)
                    }
                    Rule()
                    Text((KonturLanguage.english ? "\(r.verified.summary.linked) connected accounts · \(r.verified.summary.consents) authorizations" : "\(r.verified.summary.linked) verbundene Konten · \(r.verified.summary.consents) Freigaben")).muted(12)
                    Action(konturText("Nachweise und Freigaben"),"safari",.outline){s.openWeb()}
                }.padding(21).card()
                if !evidence.isEmpty{
                    Text(konturText("Datierte Nachweise")).subheading()
                    Text(konturText("Beobachtungen aus App und Auszug. Separat vom aktuellen Buchsaldo.")).muted().fixedSize(horizontal:false,vertical:true)
                    ForEach(Array(evidence.enumerated()),id:\.offset){_,n in
                        VStack(alignment:.leading,spacing:7){
                            HStack(alignment:.top){
                                Text(n.label).fontWeight(.medium).lineLimit(2)
                                Spacer()
                                Text(n.amount.map{s.money($0)} ?? konturText("Offen")).numeric(14)
                            }
                            Text(noteLabel(n)+" · "+SharedSession.date(n.end)).muted(12)
                            if let loan=n.loan_display {
                                Text(konturText("Angezeigter Zinssatz ")+KonturLanguage.decimal(loan.rate_bps)+" %").muted(12)
                                Text(konturText("Geplante Auszahlungen")).fontWeight(.medium).padding(.top,4)
                                ForEach(loan.payouts,id:\.due){p in
                                    HStack{Text(SharedSession.date(p.due)).muted(12);Spacer();Text(s.money(p.net)).numeric(13)}
                                }
                                if let date=loan.unknown_from{Text(konturText("Ab ")+SharedSession.date(date)+konturText(" offen")).muted(12)}
                            }
                        }
                        Rule()
                    }
                }
            }.frame(width:352,alignment:.leading)
        }
    }
    private func accountInfo(_ a:SharedReport.Account)->String{
        let type=["loan":konturText("Darlehen"),"cash":konturText("Zahlungskonto"),"wallet":"Wallet","card":konturText("Kreditkarte"),"investment":konturText("Anlage")][a.kind] ?? konturText("Konto")
        let label=a.product=="SVGS" ? konturText("Sparen"):type
        return label+" · "+(a.linked ? konturText("Verbunden"):konturText("Manuell"))
    }
    private func balanceInfo(_ a:SharedReport.Account)->String {
        if a.booked {return konturText("Buchsaldo · ")+(a.basis ?? "")}
        if a.basis=="reference"{return konturText("Referenzwert")}
        return a.linked ? konturText("Buchsaldo offen"):konturText("Kein Stand")
    }
    private func noteLabel(_ row:SharedReport.Note)->String{
        if row.reason != "confirmed"{return konturText("Zuordnung offen")}
        return ["available":konturText("Verfügbar"),"debt":konturText("Kreditstand"),"asset":konturText("Vermögenswert"),"statement":konturText("Auszug"),"booked":konturText("Buchsaldo"),"credit":konturText("Kartenguthaben"),"pending":konturText("Vorgemerkt"),"fund":konturText("Fonds"),"app":konturText("App-Stand")][row.kind] ?? konturText("App-Anzeige")
    }
}

private struct SharedAssetList:View{
    @EnvironmentObject var s:SharedSession
    let assets:[SharedReport.Asset]
    var body:some View{
        if !s.companion || !assets.isEmpty{
            HStack{
                Text(konturText("Weitere Vermögenswerte")).subheading()
                Spacer()
                if !s.companion{Action(konturText("Wert erfassen"),"plus",.outline){s.edit(.inventory(.asset(nil)))}}
            }.padding(.top,24)
            Text(konturText("Separate Bewertungen ohne Einfluss auf die Liquidität.")).muted(12).padding(.vertical,10)
            ForEach(assets){asset in
                HStack(spacing:12){
                    ChoiceMark(icon:asset.icon ?? "chart",tint:asset.color ?? "blue")
                    Text(asset.name).lineLimit(1)
                    Spacer()
                    Text(SharedSession.date(asset.as_of)).muted()
                    Text(s.money(asset.amount)).numeric()
                    if !s.companion{Action("","pencil",.normal){s.edit(.inventory(.asset(asset.id)))}.accessibilityLabel(konturText("Wert bearbeiten"))}
                }.padding(.vertical,13)
                Rule()
            }
        }
    }
}
