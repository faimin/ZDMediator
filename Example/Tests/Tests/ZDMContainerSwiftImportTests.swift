import XCTest
import ZDMediator

/// 使用真实 Swift 协议和工厂，验证公开头导出及参数命名可以稳定桥接。
@objc
private protocol ZDMScopedSwiftProbe: NSObjectProtocol {
    func marker() -> String
}

private final class ZDMScopedSwiftObject: NSObject, ZDMScopedSwiftProbe {
    let value: String

    init(value: String) {
        self.value = value
    }

    func marker() -> String {
        value
    }
}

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
        container.invalidate(completion: {
            completed = true
        })
        XCTAssertTrue(completed)
        XCTAssertNil(container.service(ZDMScopedSwiftProbe.self, priority: 0))
    }

    /// 父级查询协议可以接收普通容器。
    func testSwiftParentFallbackImport() {
        let parent = ZDMContainer(context: nil)
        parent.register(
            ZDMScopedSwiftProbe.self,
            priority: 0,
            implementation: ZDMScopedSwiftObject.self,
            factory: { _, _ in
                ZDMScopedSwiftObject(value: "parent")
            },
            broadcastPriority: 0
        )
        let child = ZDMContainer(context: nil, parent: parent)
        XCTAssertTrue(child.parent === parent)
        let service = child.service(ZDMScopedSwiftProbe.self, priority: 0) as? ZDMScopedSwiftProbe
        XCTAssertEqual(service?.marker(), "parent")
        child.invalidate()
        parent.invalidate()
    }

    func testSwiftDefaultContainerAsParentAndFactoryOwner() {
        let app: any ZDMServiceContainer = ZDMOneForAll<AnyObject>.defaultContainer()
        let priority = 990201
        defer {
            _ = app.removeService(ZDMScopedSwiftProbe.self, priority: priority)
        }

        app.register(
            ZDMScopedSwiftProbe.self,
            priority: priority,
            implementation: ZDMScopedSwiftObject.self,
            factory: { (owner: any ZDMServiceContainer, _) in
                XCTAssertTrue(owner === ZDMOneForAll<AnyObject>.defaultContainer())
                return ZDMScopedSwiftObject(value: "app")
            },
            broadcastPriority: 0
        )
        let child = ZDMContainer(context: nil, parent: app)
        XCTAssertTrue(child.parent === app)
        let service = child.service(ZDMScopedSwiftProbe.self, priority: priority) as? ZDMScopedSwiftProbe
        XCTAssertEqual(service?.marker(), "app")
        child.invalidate()
        let appService = app.service(ZDMScopedSwiftProbe.self, priority: priority) as? ZDMScopedSwiftProbe
        XCTAssertEqual(appService?.marker(), "app")
    }
}
