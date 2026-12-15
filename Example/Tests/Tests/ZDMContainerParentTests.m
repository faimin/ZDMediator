#import "ZDMContainerTestSupport.h"

@interface ZDMTestParentResolver : NSObject <ZDMServiceResolving>

@property (nonatomic, strong) ZDMScopedTestService *object;
@property (nonatomic, assign) NSUInteger lookups;
@property (nonatomic, assign) BOOL cached;

@end

@implementation ZDMTestParentResolver

- (id)service:(Protocol *)protocol priority:(NSInteger)priority {
    return [self serviceWithName:NSStringFromProtocol(protocol) priority:priority onlyFromCache:NO];
}

- (id)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    self.lookups++;
    if (priority != 42 || ![serviceName isEqualToString:NSStringFromProtocol(@protocol(ZDMScopedProbe))]) {
        return nil;
    }
    if (onlyFromCache && !self.cached) {
        return nil;
    }
    self.cached = YES;
    return self.object;
}

@end

// 父容器回退只影响服务解析：本地优先，广播、移除和失效都不穿透到父容器。
@interface ZDMContainerParentTests : XCTestCase

@end

@implementation ZDMContainerParentTests

- (void)testParentCanImplementOnlyServiceResolution {
    ZDMTestParentResolver *resolver = [ZDMTestParentResolver new];
    resolver.object = [ZDMScopedTestService new];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:resolver];
    NSString *serviceName = NSStringFromProtocol(@protocol(ZDMScopedProbe));

    XCTAssertEqual(child.parent, resolver);
    XCTAssertNil([child serviceWithName:serviceName priority:42 onlyFromCache:YES]);
    XCTAssertNil([child service:@protocol(ZDMScopedProbe) priority:43]);
    XCTAssertEqual([child service:@protocol(ZDMScopedProbe) priority:42], resolver.object);
    XCTAssertEqual([child serviceWithName:serviceName priority:42 onlyFromCache:YES], resolver.object);
    XCTAssertEqual(resolver.lookups, 4);

    [child invalidate];
    XCTAssertNil([child service:@protocol(ZDMScopedProbe) priority:42]);
    XCTAssertEqual(resolver.lookups, 4);
    XCTAssertEqual([resolver service:@protocol(ZDMScopedProbe) priority:42], resolver.object);
}

- (void)testChildFallsBackToParentWhenNotRegisteredLocally {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger creations = 0;
    [parent registerService:@protocol(ZDMScopedProbe)
                   priority:0
             implementClass:ZDMScopedTestService.class
                    factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                        creations++;
                        ZDMScopedTestService *value = [ZDMScopedTestService new];
                        value.marker = @"parent";
                        // 回退得到的服务由父容器创建，工厂拿到的是父容器自己。
                        XCTAssertEqual(owner, parent);
                        return value;
                    }
          broadcastPriority:0];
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
    [parent registerService:@protocol(ZDMScopedProbe)
                   priority:0
             implementClass:ZDMScopedTestService.class
                    factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                        ZDMScopedTestService *value = [ZDMScopedTestService new];
                        value.marker = @"parent";
                        return value;
                    }
          broadcastPriority:0];
    [child registerService:@protocol(ZDMScopedProbe)
                  priority:0
            implementClass:ZDMScopedSecondService.class
                   factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                       ZDMScopedTestService *value = [ZDMScopedSecondService new];
                       value.marker = @"child";
                       return value;
                   }
         broadcastPriority:0];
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
    [parent registerService:@protocol(ZDMScopedProbe)
                   priority:5
             implementClass:ZDMScopedTestService.class
                    factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                        ZDMScopedTestService *value = [ZDMScopedTestService new];
                        value.marker = @"parent-5";
                        return value;
                    }
          broadcastPriority:0];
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
    [parent registerService:@protocol(ZDMScopedProbe)
                   priority:0
             implementClass:ZDMScopedTestService.class
                    factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                        ZDMScopedTestService *value = [ZDMScopedTestService new];
                        value.onEvent = ^{
                            parentReceives++;
                        };
                        value.onDispose = ^{
                            parentDisposes++;
                        };
                        return value;
                    }
          broadcastPriority:0];
    [child registerService:@protocol(ZDMScopedAlias)
                  priority:0
            implementClass:ZDMScopedSecondService.class
                   factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                       ZDMScopedTestService *value = [ZDMScopedSecondService new];
                       value.onEvent = ^{
                           childReceives++;
                       };
                       return value;
                   }
         broadcastPriority:0];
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

- (void)testWeakAliasesOfOneObjectAreAllRemovedAndFallBackToParent {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *parentService = [ZDMScopedTestService new];
    parentService.marker = @"parent";
    [parent manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:parentService weakStore:NO];
    [parent manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:parentService weakStore:NO];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    @autoreleasepool {
        ZDMScopedTestService *local = [ZDMScopedTestService new];
        local.marker = @"local";
        [child manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:local weakStore:YES];
        [child manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:local weakStore:YES];
        XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedAlias) priority:0] marker], @"local");
    }
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:5];
    // 同一个对象的所有弱别名一起清理，否则残留的本地记录会遮蔽父容器。
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:0] marker], @"parent");
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedAlias) priority:0] marker], @"parent");
    [child invalidate];
    [parent invalidate];
}

- (void)testAppDefaultContainerCanBeParent {
    XCTAssertNotNil(ZDMOneForAll.defaultContainer);
    ZDMContainer *room = [[ZDMContainer alloc] initWithContext:nil parent:ZDMOneForAll.defaultContainer];
    XCTAssertEqual(room.parent, ZDMOneForAll.defaultContainer);
    // 默认容器没有注册该协议时，回退得到 nil 而不是崩溃。
    XCTAssertNil([room service:@protocol(ZDMScopedOther) priority:0]);
    [room invalidate];
}

- (void)testWeakReplacementRemovesAllManualAliasesButPreservesFactory {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *fallback = [ZDMScopedTestService new];
    [parent manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:fallback weakStore:NO];
    [parent manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:fallback weakStore:NO];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [child registerService:@protocol(ZDMScopedOther) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    @autoreleasepool {
        ZDMScopedTestService *first = [ZDMScopedTestService new];
        ZDMScopedTestService *second = [ZDMScopedTestService new];
        [child manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:first weakStore:YES];
        [child manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:second weakStore:YES];
        XCTAssertEqual(((ZDMProxy *)[child service:@protocol(ZDMScopedProbe) priority:0]).target, second);
    }
    XCTestExpectation *drained = [self expectationWithDescription:@"weak cleanup"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:5];
    XCTAssertEqual(((ZDMProxy *)[child service:@protocol(ZDMScopedProbe) priority:0]).target, fallback);
    XCTAssertEqual(((ZDMProxy *)[child service:@protocol(ZDMScopedAlias) priority:0]).target, fallback);
    XCTAssertNotNil([child service:@protocol(ZDMScopedOther) priority:0]);
    [child invalidate];
    [parent invalidate];
}

- (void)testFactoryInChildResolvesParentDependency {
    // 房间服务的典型用法：工厂通过所属容器取 App 级依赖，不必访问全局单例。
    ZDMContext *appContext = [ZDMContext new];
    appContext.extraObj = @"app";
    ZDMContext *roomContext = [ZDMContext new];
    roomContext.extraObj = @"room";
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:appContext];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:roomContext parent:parent];
    [parent registerService:@protocol(ZDMScopedOther)
                   priority:0
             implementClass:ZDMScopedSecondService.class
                    factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                        ZDMScopedTestService *value = [ZDMScopedSecondService new];
                        // 父容器的服务始终拿到父容器自己的 Context。
                        value.marker = context.extraObj;
                        return value;
                    }
          broadcastPriority:0];
    [child registerService:@protocol(ZDMScopedProbe)
                  priority:0
            implementClass:ZDMScopedTestService.class
                   factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                       id<ZDMScopedProbe> dependency = [owner service:@protocol(ZDMScopedOther) priority:0];
                       ZDMScopedTestService *value = [ZDMScopedTestService new];
                       value.marker = [NSString stringWithFormat:@"%@+%@", context.extraObj, dependency.marker];
                       return value;
                   }
         broadcastPriority:0];
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[child service:@protocol(ZDMScopedProbe) priority:0] marker], @"room+app");
    [child invalidate];
    [parent invalidate];
}

- (void)testCacheOnlyLookupFallsBackToParentCache {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    NSString *name = NSStringFromProtocol(@protocol(ZDMScopedProbe));
    XCTAssertNil([child serviceWithName:name priority:0 onlyFromCache:YES]);
    [parent service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertNotNil([child serviceWithName:name priority:0 onlyFromCache:YES]);
    [child invalidate];
    [parent invalidate];
}

- (void)testChildOperationsNeverMutateParent {
    ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
    ZDMContainer *child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    // 子容器没有本地注册，removeService 只看本容器，不会误删父容器的注册。
    XCTAssertFalse([child removeService:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertNotNil([parent service:@protocol(ZDMScopedProbe) priority:0]);
    [child invalidate];
    XCTAssertTrue(child.isInvalidated);
    XCTAssertFalse(parent.isInvalidated);
    XCTAssertNotNil([parent service:@protocol(ZDMScopedProbe) priority:0]);
    [parent invalidate];
}

- (void)testChildKeepsParentAlive {
    __weak ZDMContainer *weakParent;
    ZDMContainer *child;
    @autoreleasepool {
        ZDMContainer *parent = [[ZDMContainer alloc] initWithContext:nil];
        weakParent = parent;
        [parent registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
        child = [[ZDMContainer alloc] initWithContext:nil parent:parent];
    }
    XCTAssertNotNil(weakParent);
    XCTAssertNotNil([child service:@protocol(ZDMScopedProbe) priority:0]);
    [child invalidate];
    [weakParent invalidate];
}

- (void)testContainerWithoutParentOnlyResolvesLocally {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    XCTAssertNil(container.parent);
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    ZDMContainer *explicitNil = [[ZDMContainer alloc] initWithContext:nil parent:nil];
    XCTAssertNil(explicitNil.parent);
    XCTAssertNil([explicitNil service:@protocol(ZDMScopedProbe) priority:0]);
    [container invalidate];
    [explicitNil invalidate];
}

- (void)testRegisteredServiceInAppDefaultContainerIsResolvable {
    ZDMScopedTestService *appService = [ZDMScopedTestService new];
    appService.marker = @"app-default";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMScopedOther) priority:43 implementer:appService weakStore:NO];
    ZDMContainer *room = [[ZDMContainer alloc] initWithContext:nil parent:ZDMOneForAll.defaultContainer];
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[room service:@protocol(ZDMScopedOther) priority:43] marker], @"app-default");
    [room invalidate];
    // 房间失效不影响 App 默认容器里的服务。
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[ZDMOneForAll service:@protocol(ZDMScopedOther) priority:43] marker], @"app-default");
    [ZDMOneForAll removeService:@protocol(ZDMScopedOther) priority:43 autoInitAgain:NO];
}

@end
