#import "ZDMContainerTestSupport.h"

@interface ZDMContainerBroadcastTests : XCTestCase
@end

@implementation ZDMContainerBroadcastTests
- (void)testBroadcastOrdersOnlyInitializedServices {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    NSMutableArray *events = [NSMutableArray new];
    NSArray *classes = @[ZDMScopedTestService.class, ZDMScopedSecondService.class, ZDMScopedThirdService.class, ZDMScopedFourthService.class];
    NSArray *priorities = @[@1100, @100, @0, @(-100)];
    __block NSInteger creations = 0;
    for (NSInteger i = 0; i < 4; i++) {
        // 查找优先级和广播优先级刻意不同，避免测试混淆两种身份。
        [container registerService:@protocol(ZDMScopedProbe) priority:i + 1 implementClass:classes[i] factory:^id(ZDMContainer *owner, ZDMContext *context) {
            creations++;
            ZDMScopedTestService *object = [classes[i] new];
            object.onEvent = ^{ [events addObject:priorities[i]]; };
            return object;
        } broadcastPriority:[priorities[i] integerValue]];
    }
    [container service:@protocol(ZDMScopedProbe) priority:4];
    [container service:@protocol(ZDMScopedProbe) priority:1];
    [container service:@protocol(ZDMScopedProbe) priority:2];
    id<ZDMScopedProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    [proxy receive];
    XCTAssertEqualObjects(events, (@[@1100, @100, @(-100)]));
    XCTAssertEqual(creations, 3);
    [container invalidate];
    [proxy receive];
    XCTAssertEqual(events.count, 3);
}

- (void)testEmptyInheritedProtocolMethodsHaveCorrectReturns {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    id<ZDMScopedAlias> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedAlias)];
    // 空目标仍需从继承协议得到真实签名，避免结构返回损坏栈或触发异常。
    XCTAssertNoThrow([proxy receive]);
    XCTAssertFalse([proxy emptyFlag]);
    NSRange range = [proxy emptyRange];
    XCTAssertEqual(range.location, 0);
    XCTAssertEqual(range.length, 0);
    XCTAssertNil([proxy marker]);
    [container invalidate];
    XCTAssertNoThrow([proxy receive]);
    XCTAssertFalse([proxy emptyFlag]);
}
@end
