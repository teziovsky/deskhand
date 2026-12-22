import Foundation
import Testing
@testable import DeskhandApp
import DeskhandCore

@MainActor @Suite struct ShelfPanelLayoutTests {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.module.path(forResource: language, ofType: "lproj"))
        return try #require(Bundle(path: path))
    }

    @Test func heightGrowsToFourRowsThenScrolls() {
        #expect(ShelfLayout.rows(forCount: 1) == 1)
        #expect(ShelfLayout.rows(forCount: 3) == 1)
        #expect(ShelfLayout.rows(forCount: 4) == 2)
        #expect(ShelfLayout.gridHeight(forCount: 4) > ShelfLayout.gridHeight(forCount: 3))
        #expect(ShelfLayout.gridHeight(forCount: 12) == ShelfLayout.gridHeight(forCount: 30))
        #expect(!ShelfLayout.scrolls(forCount: 12))
        #expect(ShelfLayout.scrolls(forCount: 13))
    }

    // Room for at least three items, even when empty.

    @Test func aColumnShelfHasRoomForThreeTiles() {
        let three = 3 * ShelfLayout.tileHeight + 2 * ShelfLayout.rowSpacing
        #expect(ShelfLayout.gridHeight(forCount: 0, columns: 1) == three)
        #expect(ShelfLayout.gridHeight(forCount: 1, columns: 1) == three)
        #expect(ShelfLayout.gridHeight(forCount: 4, columns: 1) > three)
        // Three columns hold three tiles in one row.
        #expect(ShelfLayout.gridHeight(forCount: 0) == ShelfLayout.tileHeight)
    }

    @Test func aListHasRoomForThreeRowsThenGrowsThenScrolls() {
        let three = 3 * ShelfLayout.listRowHeight + 2 * ShelfLayout.listSpacing
        #expect(ShelfLayout.listHeight(forCount: 0) == three)
        #expect(ShelfLayout.listHeight(forCount: 2) == three)
        #expect(ShelfLayout.listHeight(forCount: 5) > three)
        #expect(ShelfLayout.listHeight(forCount: ShelfLayout.maxVisibleListRows)
            == ShelfLayout.listHeight(forCount: 40))
        #expect(!ShelfLayout.listScrolls(forCount: ShelfLayout.maxVisibleListRows))
        #expect(ShelfLayout.listScrolls(forCount: ShelfLayout.maxVisibleListRows + 1))
    }

    @Test func countLabelPlural() throws {
        let en = try bundle("en")
        let pl = try bundle("pl")
        #expect(ShelfText.itemCount(1, bundle: en) == "1 item")
        #expect(ShelfText.itemCount(2, bundle: en) == "2 items")
        #expect(ShelfText.itemCount(1, bundle: pl, locale: Locale(identifier: "pl")) == "1 element")
        #expect(ShelfText.itemCount(2, bundle: pl, locale: Locale(identifier: "pl")) == "2 elementy")
        #expect(ShelfText.itemCount(5, bundle: pl, locale: Locale(identifier: "pl")) == "5 elementów")
        #expect(ShelfText.fileCount(1, bundle: pl, locale: Locale(identifier: "pl")) == "1 plik")
        #expect(ShelfText.fileCount(3, bundle: pl, locale: Locale(identifier: "pl")) == "3 pliki")
        #expect(ShelfText.fileCount(12, bundle: pl, locale: Locale(identifier: "pl")) == "12 plików")
    }

    @Test func stackTitleFallsBack() throws {
        let en = try bundle("en")
        let files = ["/x/FV-11-01.pdf", "/x/FV-11-02.pdf", "/x/b.xlsx"].map {
            ShelfFile(bookmark: Data(), path: $0, appOwned: false)
        }
        #expect(ShelfText.title(for: ShelfEntry(files: [files[0]]), bundle: en) == "FV-11-01.pdf")
        #expect(ShelfText.title(for: ShelfEntry(files: files), bundle: en) == "FV-11-01.pdf and 2 more")
        #expect(ShelfText.title(for: ShelfEntry(files: files, title: "Faktury"), bundle: en) == "Faktury")
    }
}
