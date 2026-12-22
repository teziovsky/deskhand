import Foundation

public struct DeviceIdentity: Hashable, Sendable {
    public var category: DeviceCategory
    public var vendorID: Int
    public var productID: Int
    public var serialNumber: String?
    public var name: String

    public init(category: DeviceCategory, vendorID: Int, productID: Int, serialNumber: String? = nil, name: String) {
        self.category = category
        self.vendorID = vendorID
        self.productID = productID
        self.serialNumber = serialNumber
        self.name = name
    }
}
