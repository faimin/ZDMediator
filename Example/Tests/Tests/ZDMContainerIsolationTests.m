#import "ZDMContainerTestSupport.h"

// 夹具回调记录真实创建、广播与清理效果，便于多个用例复用。
@implementation ZDMScopedTestService
- (void)receive { if (self.onEvent) self.onEvent(); }
- (void)zdm_willDispose { if (self.onDispose) self.onDispose(); }
- (void)zdm_setup { if (self.onSetup) self.onSetup(); }
@end
@implementation ZDMScopedSecondService
@end
@implementation ZDMScopedThirdService
@end
@implementation ZDMScopedFourthService
@end

@interface ZDMContainerIsolationTests : XCTestCase
@end

@implementation ZDMContainerIsolationTests

- (void)testSameClassInDifferentContainersIsIsolated {
    ZDMContext *aContext = [ZDMContext new];
    aContext.extraObj = @"A";
    ZDMContext *bContext = [ZDMContext new];
    bContext.extraObj = @"B";
    ZDMContainer *a = [[ZDMContainer alloc] initWithContext:aContext];
    ZDMContainer *b = [[ZDMContainer alloc] initWithContext:bContext];
    __block NSInteger creations = 0;
    ZDMServiceFactory factory = ^id(ZDMContainer *owner, ZDMContext *context) {
        creations++;
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.marker = context.extraObj;
        return value;
    };
    [a registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:0];
    [b registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:0];
    XCTAssertNil([a serviceWithName:NSStringFromProtocol(@protocol(ZDMScopedProbe)) priority:0 onlyFromCache:YES]);
    id<ZDMScopedProbe> aService = [a service:@protocol(ZDMScopedProbe) priority:0];
    id<ZDMScopedProbe> bService = [b service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqualObjects(aService.marker, @"A");
    XCTAssertEqualObjects(bService.marker, @"B");
    XCTAssertNotEqual(((ZDMProxy *)aService).target, ((ZDMProxy *)bService).target);
    [a service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqual(creations, 2);
    [a invalidate];
    XCTAssertNil([a service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[b service:@protocol(ZDMScopedProbe) priority:0] marker], @"B");
    [b invalidate];
}

- (void)testSameClassAcrossProtocolsSharesWithinContainer {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger count = 0;
    ZDMServiceFactory factory = ^id(ZDMContainer *owner, ZDMContext *context) {
        count++;
        return [ZDMScopedTestService new];
    };
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:10];
    [container registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:0];
    ZDMProxy *one = [container service:@protocol(ZDMScopedProbe) priority:0];
    ZDMProxy *two = [container service:@protocol(ZDMScopedAlias) priority:0];
    XCTAssertEqual(one.target, two.target);
    XCTAssertEqual(count, 1);
    [container invalidate];
}

- (void)testExplicitQueueAndMainThreadAccess {
    dispatch_queue_t queue = dispatch_queue_create("test.zdm.scoped", DISPATCH_QUEUE_SERIAL);
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil queue:queue];
    dispatch_sync(queue, ^{
        // 创建与访问在同一队列，服务回调也在调用者当前环境执行。
        [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
        XCTAssertNotNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    });
#if DEBUG
    XCTAssertThrows([container service:@protocol(ZDMScopedProbe) priority:0]);
#else
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
#endif
    dispatch_sync(queue, ^{ [container invalidate]; });
    ZDMContainer *mainContainer = [[ZDMContainer alloc] initWithContext:nil];
    XCTAssertFalse(mainContainer.isInvalidated);
    [mainContainer invalidate];
}

- (void)testFactoryNilAndCircularDependencyDoNotPublish {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        return [owner service:@protocol(ZDMScopedProbe) priority:0];
    } broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertNil([container serviceWithName:NSStringFromProtocol(@protocol(ZDMScopedProbe)) priority:0 onlyFromCache:YES]);
    [container registerService:@protocol(ZDMScopedOther) priority:0 implementClass:ZDMScopedSecondService.class factory:nil broadcastPriority:0];
    XCTAssertNotNil([container service:@protocol(ZDMScopedOther) priority:0]);
    [container invalidate];
}

#pragma mark - Parent fallback

- (void)testChildFallsBackToParentWhenNotRegisteredLocally {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger creations = 0;
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        creations++;
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.marker = @"parent";
        // 回退得到的服务由父容器创建，工厂拿到的是父容器自己。
        XCTAssertEqual(owner, parent);
        return value;
    } broadcastPriority:0];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    XCTAssertEqual(child.parent, parent);
    XCTAssertNil(parent.parent);
    // 只读缓存也走回退；父容器还没创建时得到 nil，且不会触发创建。
    XCTAssertNil([child serviceWithName:NSStringFromProtocol(@protocol(ZDMScopedProbe)) priority:0 onlyFromCache:YES]);
    XCTAssertEqual(creations, 0);
    id<ZDMScopedProbe> viaChild = [child service:@protocol(ZDMScopedProbe) priority:0];
    id<ZDMScopedProbe> viaParent = [parent service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqualObjects(viaChild.marker, @"parent");
    XCTAssertEqual(((ZDMProxy *)viaChild).target, ((ZDMProxy *)viaParent).target);
    XCTAssertEqual(creations, 1);
    // 未注册的协议两边都找不到。
    XCTAssertNil([child service:@protocol(ZDMScopedOther) priority:0]);
    [child invalidate];
    [parent invalidate];
}

- (void)testLocalRegistrationShadowsParent {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.marker = @"parent";
        return value;
    } broadcastPriority:0];
    [child registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedSecondService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        ZDMScopedTestService *value = [ZDMScopedSecondService new];
        value.marker = @"child";
        return value;
    } broadcastPriority:0];
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:0] marker], @"child");
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[parent service:@protocol(ZDMScopedProbe) priority:0] marker], @"parent");
    // 移除本地注册后恢复为回退父容器。
    XCTAssertTrue([child removeService:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:0] marker], @"parent");
    [child invalidate];
    [parent invalidate];
}

- (void)testFallbackMatchesExplicitPriority {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [parent registerService:@protocol(ZDMScopedProbe) priority:5 implementClass:ZDMScopedTestService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.marker = @"parent-5";
        return value;
    } broadcastPriority:0];
    // priority 为 0 时沿用“取最高已注册 priority”的规则，在父容器内同样生效。
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:0] marker], @"parent-5");
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:5] marker], @"parent-5");
    XCTAssertNil([child service:@protocol(ZDMScopedProbe) priority:7]);
    [child invalidate];
    [parent invalidate];
}

- (void)testChildInvalidationAndBroadcastDoNotTouchParent {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    __block NSInteger parentReceives = 0;
    __block NSInteger parentDisposes = 0;
    __block NSInteger childReceives = 0;
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.onEvent = ^{ parentReceives++; };
        value.onDispose = ^{ parentDisposes++; };
        return value;
    } broadcastPriority:0];
    [child registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMScopedSecondService.class factory:^id(ZDMContainer *owner, ZDMContext *context) {
        ZDMScopedTestService *value = [ZDMScopedSecondService new];
        value.onEvent = ^{ childReceives++; };
        return value;
    } broadcastPriority:0];
    XCTAssertNotNil([child service:@protocol(ZDMScopedProbe) priority:0]); // 经回退创建父容器的实例
    XCTAssertNotNil([child service:@protocol(ZDMScopedAlias) priority:0]);
    // 广播只投递给子容器自己的实例，不穿透到父容器。
    [(id<ZDMScopedProbe>)[child broadcastProxyForProtocol:@protocol(ZDMScopedProbe)] receive];
    XCTAssertEqual(childReceives, 1);
    XCTAssertEqual(parentReceives, 0);
    [child invalidate];
    XCTAssertEqual(parentDisposes, 0);
    XCTAssertNil([child service:@protocol(ZDMScopedProbe) priority:0]); // 已失效的子容器不再回退
    XCTAssertNotNil([parent service:@protocol(ZDMScopedProbe) priority:0]);
    [parent invalidate];
    XCTAssertEqual(parentDisposes, 1);
}

- (void)testInvalidatedParentStopsFallback {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    XCTAssertNotNil([child service:@protocol(ZDMScopedProbe) priority:0]);
    [parent invalidate];
    XCTAssertNil([child service:@protocol(ZDMScopedProbe) priority:0]);
    [child invalidate];
}

- (void)testChildCanFallBackThroughMultipleLevels {
    ZDMContainer *app = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *room = [[ZDMContainer alloc] initWithContext:nil parent:app];
    ZDMContainer *widget = [[ZDMContainer alloc] initWithContext:nil parent:room];
    [app registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    [room registerService:@protocol(ZDMScopedOther) priority:0 implementClass:ZDMScopedSecondService.class factory:nil broadcastPriority:0];
    XCTAssertNotNil([widget service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertNotNil([widget service:@protocol(ZDMScopedOther) priority:0]);
    [widget invalidate];
    [room invalidate];
    [app invalidate];
}

- (void)testAppDefaultContainerCanBeParent {
    XCTAssertNotNil(ZDMOneForAll.defaultContainer);
    ZDMContainer *room = [[ZDMContainer alloc] initWithContext:nil parent:ZDMOneForAll.defaultContainer];
    XCTAssertEqual(room.parent, ZDMOneForAll.defaultContainer);
    // 默认容器没有注册该协议时，回退得到 nil 而不是崩溃。
    XCTAssertNil([room service:@protocol(ZDMScopedOther) priority:0]);
    [room invalidate];
}

@end
