import Testing
@testable import DeskhandCore

@Suite struct BlueLightTableTests {
    @Test func blueLightTableAtZeroIsIdentity() {
        let table = BlueLightTable.table(strength: 0, size: 5)
        #expect(table.red == [0, 0.25, 0.5, 0.75, 1])
        #expect(table.green == table.red)
        #expect(table.blue == table.red)
    }

    @Test func blueLightTableDimsBlueMost() {
        let table = BlueLightTable.table(strength: 0.65, size: 256)
        #expect(table.red.last == 1)
        #expect(abs(Double(table.green.last!) - (1 - 0.3 * 0.65)) < 1e-6)
        #expect(abs(Double(table.blue.last!) - (1 - 0.9 * 0.65)) < 1e-6)
        #expect(table.blue.last! < table.green.last!)
    }
}
