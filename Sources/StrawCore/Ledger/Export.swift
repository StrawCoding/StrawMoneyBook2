import Foundation

extension LedgerBook {
    /// SMB `import.service.js`: the raw account, category and transaction CSV files.
    mutating func importRawCSV(header: [String], rows: [[String]], ledgerId: String) throws -> ImportReport {
        var report = ImportReport()
        func value(_ row: [String], _ name: String) -> String {
            guard let i = header.firstIndex(of: name), i < row.count else { return "" }
            return row[i].trimmingCharacters(in: .whitespaces)
        }
        func no(_ text: String) -> Bool { ["0", "false", "no"].contains(text.lowercased()) }
        var copy = self
        for row in rows {
            if header.contains("amount_minor") {
                let type = value(row, "type")
                let kind: TransactionKind? = ["expense": .expense, "income": .income][type]
                let (day, time) = Self.localDayTime(value(row, "occurred_at"))
                guard let kind, let day, let minor = Int64(value(row, "amount_minor")), minor != 0,
                      (try? copy.saveTransaction(
                        id: UUID().uuidString, ledgerId: ledgerId, kind: kind, accountId: value(row, "account_id"),
                        categoryId: value(row, "category_id"), amountMajor: Double(minor.magnitude) / 100, dayKey: day,
                        extras: TransactionExtras(time: time, note: value(row, "note")))) != nil
                else { report.skipped += 1; continue }
                report.transactions += 1
                continue
            }
            let group = value(row, "group_name")
            let name = value(row, "name").isEmpty ? value(row, "account_name") + value(row, "category_name") : value(row, "name")
            guard !group.isEmpty, !name.isEmpty else { report.skipped += 1; continue }
            if header.contains("account_kind") || header.contains("opening_balance_minor") {
                if copy.accounts.contains(where: { $0.ledgerId == ledgerId && $0.name == name && $0.deleted != true }) {
                    report.skipped += 1; continue
                }
                let currency = value(row, "currency_code").uppercased()
                try copy.saveAccount(id: UUID().uuidString, ledgerId: ledgerId, profile: AccountProfile(
                    name: name, kind: value(row, "account_kind") == "credit" ? .credit : .cash, group: group,
                    openingMinor: Int64(value(row, "opening_balance_minor")) ?? 0,
                    includeInAssets: !no(value(row, "include_in_assets")),
                    includeInGroupStatistics: !no(value(row, "include_in_group_statistics")),
                    currency: currency.count == 3 ? currency : "TWD"))
                report.accounts += 1
            } else {
                let kind: CategoryKind = value(row, "kind") == "income" ? .income : .expense
                if copy.categories.contains(where: { $0.ledgerId == ledgerId && $0.name == name && $0.kind == kind && $0.deleted != true }) {
                    report.skipped += 1; continue
                }
                let id = try copy.addCategory(ledgerId: ledgerId, name: name, kind: kind).id
                if let i = copy.categories.firstIndex(where: { $0.id == id }) { copy.categories[i].group = group }
                report.categories += 1
            }
        }
        self = copy
        return report
    }

    /// The exported CSV as an Excel workbook.
    public func exportXLSX(ledgerId: String, from: CivilDate? = nil, to: CivilDate? = nil) -> Data {
        XLSX.workbook(SMBCSV.parse(exportCSV(ledgerId: ledgerId, from: from, to: to)))
    }
}

/// A one-sheet workbook: the XML parts in an uncompressed zip.
enum XLSX {
    static func workbook(_ rows: [[String]]) -> Data {
        func escape(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
        }
        var sheet = ""
        for (r, row) in rows.enumerated() {
            sheet += "<row r=\"\(r + 1)\">"
            for (c, value) in row.enumerated() {
                let ref = "\(String(UnicodeScalar(UInt8(65 + c % 26))))\(r + 1)"
                if r > 0, Double(value) != nil { sheet += "<c r=\"\(ref)\"><v>\(value)</v></c>" }
                else { sheet += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(value))</t></is></c>" }
            }
            sheet += "</row>"
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>"
        let package = "http://schemas.openxmlformats.org/package/2006"
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let type = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        return zip([
            ("[Content_Types].xml", "\(head)<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(type).sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"\(type).worksheet+xml\"/></Types>"),
            ("_rels/.rels", "\(head)<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", "\(head)<workbook xmlns=\"\(main)\" xmlns:r=\"\(office)\"><sheets><sheet name=\"StrawMB\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", "\(head)<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>"),
            ("xl/worksheets/sheet1.xml", "\(head)<worksheet xmlns=\"\(main)\"><sheetData>\(sheet)</sheetData></worksheet>"),
        ])
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }

    private static func zip(_ files: [(String, String)]) -> Data {
        var out = Data(), directory = Data()
        func put(_ value: Int, _ bytes: Int, into data: inout Data) {
            for i in 0..<bytes { data.append(UInt8((value >> (8 * i)) & 0xFF)) }
        }
        for (name, text) in files {
            let body = Data(text.utf8), path = Data(name.utf8), crc = Int(crc32(body)), offset = out.count
            // version, flags (UTF-8), method (stored), time, date, crc, sizes, name length, extra length
            var common = Data()
            for (value, size) in [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x21, 2), (crc, 4), (body.count, 4),
                                  (body.count, 4), (path.count, 2), (0, 2)] { put(value, size, into: &common) }
            put(0x0403_4B50, 4, into: &out); out.append(common); out.append(path); out.append(body)
            put(0x0201_4B50, 4, into: &directory); put(20, 2, into: &directory); directory.append(common)
            for (value, size) in [(0, 2), (0, 2), (0, 2), (0, 4), (offset, 4)] { put(value, size, into: &directory) }
            directory.append(path)
        }
        let start = out.count
        out.append(directory)
        put(0x0605_4B50, 4, into: &out)
        for (value, size) in [(0, 2), (0, 2), (files.count, 2), (files.count, 2), (directory.count, 4), (start, 4), (0, 2)] {
            put(value, size, into: &out)
        }
        return out
    }
}
