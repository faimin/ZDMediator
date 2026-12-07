import XCTest
import ZDMediator

// MARK: - ZDMScopedSwiftProbe

/// 使用真实 Swift 协议和工厂，验证公开头导出及参数命名可以稳定桥接。
@objc
private protocol ZDMScopedSwiftProbe: NSObjectProtocol {
    func marker() -> String
}

// MARK: - ZDMScopedSwiftObject

private final class ZDMScopedSwiftObject: NSObject, ZDMScopedSwiftProbe {
    // MARK: Properties

    let value: String

    // MARK: Lifecycle

    init(value: String) { self.value = value }

    // MARK: Functions

    func marker() -> String { value }
}

// MARK: - ZDMContainerSwiftImportTests

final class ZDMContainerSwiftImportTests: XCTestCase {
    func testSwiftFactoryAndCompletionImport() {
        let context = ZDMContext()
        context.extraObj = "swift-context"
        let container = ZDMContainer(context: context)
        container.register(
            ZDMScopedSwiftProbe.self,
            priority: 0,
            implementation: ZDMScopedSwiftObject.self,
            factory: { _, context in
                ZDMScopedSwiftObject(value: context?.extraObj as? String ?? "missing")
            },
            broadcastPriority: 0
        )
        let service = container.service(ZDMScopedSwiftProbe.self, priority: 0) as? ZDMScopedSwiftProbe
        XCTAssertEqual(service?.marker(), "swift-context")
        var completed = false
        container.invalidate(completion: { completed = true })
        XCTAssertTrue(completed)
        XCTAssertNil(container.service(ZDMScopedSwiftProbe.self, priority: 0))
    }

    /// 父容器初始化器和 App 默认容器入口都能从 Swift 使用。
    func testSwiftParentFallbackImport() {
        let parent = ZDMContainer(context: nil)
        parent.register(
            ZDMScopedSwiftProbe.self,
            priority: 0,
            implementation: ZDMScopedSwiftObject.self,
            factory: { _, _ in ZDMScopedSwiftObject(value: "parent") },
            broadcastPriority: 0
        )
        let child = ZDMContainer(context: nil, parent: parent)
        XCTAssertTrue(child.parent === parent)
        let service = child.service(ZDMScopedSwiftProbe.self, priority: 0) as? ZDMScopedSwiftProbe
        XCTAssertEqual(service?.marker(), "parent")
        child.invalidate()
        parent.invalidate()
        XCTAssertNotNil(ZDMOneForAll<AnyObject>.defaultContainer())
    }
}
