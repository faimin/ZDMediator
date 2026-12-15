#import "ZDMContainerTestSupport.h"

// 类型化代理要从协议本身解析类方法签名，空容器也不例外。
@protocol ZDMScopedClassProbe <NSObject>

+ (NSString *)zdmScopedClassMarker;

@optional

+ (NSString *)zdmScopedOptionalClassMarker;

@end

@protocol ZDMScopedClassChild <ZDMScopedClassProbe>

@end

@protocol ZDMScopedUpdate <NSObject>

- (NSInteger)zdm_update:(NSInteger)value;
- (NSInteger)zdm_count;

@end

@interface ZDMIncompatibleReceiver : NSObject

@property (nonatomic, assign) NSInteger calls;

@end

@implementation ZDMIncompatibleReceiver

- (NSInteger)zdm_update:(double)value {
    self.calls++;
    return 1;
}

- (double)zdm_count {
    self.calls++;
    return 1;
}

@end

@interface ZDMContainerBroadcastTests : XCTestCase

@end

@implementation ZDMContainerBroadcastTests

- (void)testTypedProxySkipsIncompatibleArgumentAndReturnTypes {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMIncompatibleReceiver *receiver = [ZDMIncompatibleReceiver new];
    [container manualRegisterService:@protocol(NSObject) priority:0 implementer:receiver weakStore:NO];
    id<ZDMScopedUpdate> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedUpdate)];
    XCTAssertFalse([proxy respondsToSelector:@selector(zdm_update:)]);
    XCTAssertFalse([proxy respondsToSelector:@selector(zdm_count)]);
    XCTAssertEqual([proxy zdm_update:42], 0);
    XCTAssertEqual([proxy zdm_count], 0);
    XCTAssertEqual(receiver.calls, 0);
    [container invalidate];
}

- (void)testTypedProxyReportsOnlyDeliverableSelectors {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    id proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    XCTAssertFalse([proxy respondsToSelector:@selector(setMarker:)]);
    id classProxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedClassChild)];
    XCTAssertTrue([classProxy respondsToSelector:@selector(zdmScopedClassMarker)]);
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:ZDMScopedTestService.class weakStore:NO];
    XCTAssertFalse([proxy respondsToSelector:@selector(receive)]);
    [container invalidate];
}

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
                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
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

- (void)testTypedProxyForwardsProtocolClassMethods {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    id proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedClassChild)];
    // 没有目标时，继承协议中的必选和可选类方法也保持确定的空返回值。
    XCTAssertNoThrow(XCTAssertNil([proxy performSelector:@selector(zdmScopedClassMarker)]));
    XCTAssertNoThrow(XCTAssertNil([proxy performSelector:@selector(zdmScopedOptionalClassMarker)]));
    // 类对象目标直接响应类方法；实例目标则转发给它的类。
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:ZDMScopedTestService.class weakStore:NO];
    XCTAssertEqualObjects([proxy performSelector:@selector(zdmScopedClassMarker)], @"scoped-class");
    [container removeService:@protocol(ZDMScopedProbe) priority:0];
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:[ZDMScopedSecondService new] weakStore:NO];
    XCTAssertEqualObjects([proxy performSelector:@selector(zdmScopedClassMarker)], @"scoped-class");
    [container invalidate];
}

- (void)testAppProxyForwardsClassSelectorsToInstanceTargets {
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
