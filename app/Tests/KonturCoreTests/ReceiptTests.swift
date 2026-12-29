import Foundation
import CryptoKit
import XCTest
@testable import KonturCore

final class ReceiptTests:XCTestCase {
    private func sample(_ name:String)throws->Data{
        let base=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf:base.appendingPathComponent("examples/\(name).json"))
    }
    private func report()throws->SharedReport{
        let raw=try XCTUnwrap(try JSONDecoder().decode(SharedAPI.Response.self,from:sample("workspace")).report)
        return try SharedReport(raw,now:XCTUnwrap(SharedReport.timestamp(raw.generated)))
    }
    func testSignedAttachmentIsDetachedAndVerified()throws{
        let bytes=Data("%PDF-1.7\nSample receipt\n%%EOF\n".utf8)
        let file=try ReceiptAttachment(bytes:bytes)
        XCTAssertEqual(file.size,bytes.count)
        XCTAssertEqual(file.type,"application/pdf")
        let command=WorkspaceChange.receipt(.create(date:"2026-01-01",currency:"EUR",seller:"Kiosk",amount:10,attachment:file))
        let data=try JSONEncoder().encode(command)
        let change=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? Payload)
        XCTAssertEqual(Set(change.keys),["op","item","attachment"])
        let info=try XCTUnwrap(change["attachment"] as? Payload)
        XCTAssertEqual(Set(info.keys),["type","hash"])
        XCTAssertEqual(info["hash"] as? String,Data(SHA256.hash(data:Data(bytes.base64EncodedString().utf8))).wireHex)
        XCTAssertFalse(String(decoding:data,as:UTF8.self).contains(bytes.base64EncodedString()))
    }
    func testRejectTruncatedUnsupportedAndOversizedFiles()throws{
        for invalid in ["%PDF-1.7\ncut off here","%PDF-1.4\n%%EOF<script>","<svg onload=\"alert()\">","abc"] {
            XCTAssertThrowsError(try ReceiptAttachment(bytes:Data(invalid.utf8)))
        }
        XCTAssertThrowsError(try ReceiptAttachment(bytes:Data(repeating:0,count:ReceiptAttachment.limit+1)))
        let jpg=Data([255,216,255]+Array(repeating:0,count:8)+[255,217])
        let png=Data([137,80,78,71,13,10,26,10,73,69,78,68,0,0,0,0])
        XCTAssertEqual(try ReceiptAttachment(bytes:jpg).suffix,"jpg")
        XCTAssertEqual(try ReceiptAttachment(bytes:png).suffix,"png")
    }
    func testCountsCandidateOrderArchiveAndDocumentValidation()throws{
        let r=try report()
        let base=try XCTUnwrap(JSONSerialization.jsonObject(with:sample("documents")) as? Payload)
        func read(_ d:Payload)throws->ReceiptLibrary{
            try JSONDecoder().decode(ReceiptLibrary.self,from:JSONSerialization.data(withJSONObject:d)).checked(against:r)
        }
        let lib=try read(base)
        let active=try XCTUnwrap(lib.documents.first)
        let rows=lib.candidates(for:active,in:r)
        XCTAssertEqual(rows.first?.amount,-active.amount)
        XCTAssertTrue(rows.allSatisfy{$0.currency==active.currency && $0.status=="booked" && $0.kind=="purchase" && $0.amount<0})
        XCTAssertEqual(lib.candidates(for:lib.documents[1],in:r).count,0)
        let list=try XCTUnwrap(base["documents"] as? [Payload])
        for (key,value):(String,Any) in [("amount",Int.min),("id","invalid"),("allocated",1),("seller","Kiosk\nX"),("currency","XXX"),("date","2050-04-31")]{
            var d=base,docs=list
            docs[0][key]=value;d["documents"]=docs
            XCTAssertThrowsError(try read(d))
        }
        var duplicate=base
        duplicate["documents"]=list+[list[0]]
        XCTAssertThrowsError(try read(duplicate))
    }
    func testLinkedReceiptCannotBeAllocatedTwice()throws{
        let before=try report()
        var root=try XCTUnwrap(JSONSerialization.jsonObject(with:sample("workspace")) as? Payload)
        var body=try XCTUnwrap(root["report"] as? Payload)
        var raw=try XCTUnwrap(JSONSerialization.jsonObject(with:sample("documents")) as? Payload)
        var docs=try XCTUnwrap(raw["documents"] as? [Payload])
        let totals=["documents":1,"allocations":1,"open":0,"invalid":0,"candidates":0]
        body["receipts"]=totals;root["report"]=body
        let payload=try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self,from:JSONSerialization.data(withJSONObject:root)).report)
        let r=try SharedReport(payload,now:XCTUnwrap(SharedReport.timestamp(payload.generated)))
        let tx=try XCTUnwrap(before.body.entries.first{$0.id=="0000000000000003"})
        let link:Payload=["document":docs[0]["id"]!,"transaction":tx.id,"valid":true,"amount":3530]
        docs[0]["allocated"]=3530
        raw["documents"]=docs;raw["allocations"]=[link];raw["totals"]=totals
        func read()throws->ReceiptLibrary{
            try JSONDecoder().decode(ReceiptLibrary.self,from:JSONSerialization.data(withJSONObject:raw)).checked(against:r)
        }
        let lib=try read()
        XCTAssertEqual(lib.unassigned(tx),0)
        XCTAssertEqual(lib.candidates(for:lib.documents[0],in:r).count,0)
        XCTAssertFalse(lib.canEdit(lib.documents[0]))
        raw["allocations"]=[link,link]
        XCTAssertThrowsError(try read())
    }
}
