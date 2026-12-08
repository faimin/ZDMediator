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
        [container registerService:@protocol(ZDMScopedProbe)
                          priority:i + 1
                    implementClass:classes[i]
                           factory:^id(ZDMContainer *owner, ZDMContext *context) {
                               creations++;
                               ZDMScopedTestService *object = [classes[i] new];
                               object.onEvent = ^{
                                   [events addObject:priorities[i]];
                               };
                               return object;
                           }
                 broadcastPriority:[priorities[i] integerValue]];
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

- (void)testTypedProxyConformanceFallsBackToTargets {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    id<ZDMScopedProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    XCTAssertTrue([(id)proxy isProxy]);
    // 协议本身继承关系成立时无需访问目标；否则回退到已创建的目标。
    XCTAssertTrue([(id)proxy conformsToProtocol:@protocol(ZDMScopedProbe)]);
    XCTAssertFalse([(id)proxy conformsToProtocol:@protocol(ZDMScopedOther)]);
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    XCTAssertTrue([(id)proxy conformsToProtocol:@protocol(ZDMScopedOther)]);
    XCTAssertFalse([(id)proxy conformsToProtocol:@protocol(NSCoding)]);
    [container invalidate];
}

- (void)testClassObjectTargetsAreResolvedWithinOwningContainer {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    // 手动注册类对象：类对象本身不响应实例方法，容器内也没有可替代的实例，调用被安全忽略。
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:ZDMScopedTestService.class weakStore:NO];
    id<ZDMScopedProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    XCTAssertNoThrow([proxy receive]);
    [container invalidate];
}

- (void)testLegacyProxyForwardsClassSelectorsToInstanceTargets {
    // 旧代理允许自定义目标集合：实例目标上调用类方法时，转发到它的类。
    ZDMBroadcastProxy *proxy = ZDMOneForAll.shareInstance.proxy;
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    [proxy replaceTargetSet:@[service]];
    @try {
        XCTAssertEqualObjects([(id)proxy performSelector:@selector(zdmScopedClassMarker)], @"scoped-class");
    } @finally {
        [proxy replaceTargetSet:[ZDMOneForAll allRegisterClasses]];
    }
}

@end
