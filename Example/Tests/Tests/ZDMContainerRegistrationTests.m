#import "ZDMContainerTestSupport.h"

// 通过 +zdm_createInstance: 创建的服务，用来固定“工厂 > 类创建方法 > 默认初始化”的顺序。
@interface ZDMCreatedByClassService : NSObject <ZDMScopedAlias>

@property (nonatomic, copy) NSString *marker;

@end

@implementation ZDMCreatedByClassService

+ (instancetype)zdm_createInstance:(ZDMContext *)context {
    ZDMCreatedByClassService *service = [self new];
    service.marker = [NSString stringWithFormat:@"created:%@", context.extraObj];
    return service;
}

- (void)receive {
}

@end

@interface ZDMContainerRegistrationTests : XCTestCase

@end

@implementation ZDMContainerRegistrationTests

/// 等待已经排入主队列的内部清理执行完。
- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:5];
}

- (NSString *)markerOf:(id)service {
    return [(id<ZDMScopedProbe>)service marker];
}

#pragma mark - Context and state

- (void)testContextIsAvailableUntilInvalidationFinishes {
    ZDMContext *context = [ZDMContext new];
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:context];
    XCTAssertEqual(container.context, context);
    XCTAssertFalse(container.isInvalidated);
    __block BOOL invalidatedDuringDispose = NO;
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    service.onDispose = ^{
        invalidatedDuringDispose = container.isInvalidated;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    [container invalidate];
    // 请求失效后立即对外表现为已失效，完成后释放 Context。
    XCTAssertTrue(invalidatedDuringDispose);
    XCTAssertTrue(container.isInvalidated);
    XCTAssertNil(container.context);
}

- (void)testRegistrationAfterInvalidationIsRejected {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    [container invalidate];
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    ZDMScopedTestService *manual = [ZDMScopedTestService new];
    [container manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:manual weakStore:NO];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertNil([container service:@protocol(ZDMScopedAlias) priority:0]);
    XCTAssertFalse([container removeService:@protocol(ZDMScopedProbe) priority:0]);
}

#pragma mark - Duplicate registration

#if !DEBUG
- (void)testReplacingFactoryForSameClassEvictsOnlyUnsharedCache {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger disposals = 0;
    ZDMScopedTestService *old = [ZDMScopedTestService new];
    old.onDispose = ^{
        disposals++;
    };
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           return old;
                       }
             broadcastPriority:0];
    XCTAssertEqual(((ZDMProxy *)[container service:@protocol(ZDMScopedProbe) priority:0]).target, old);
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    XCTAssertEqual(disposals, 1);
    ZDMProxy *replacement = [container service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertNotNil(replacement.target);
    XCTAssertNotEqual(replacement.target, old);
    [container registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0];
    XCTAssertEqual(((ZDMProxy *)[container service:@protocol(ZDMScopedProbe) priority:0]).target, replacement.target);
    [container invalidate];
}
#endif

- (void)testRegisteringSameProtocolAndPriorityTwiceAssertsInDebug {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           ZDMScopedTestService *value = [ZDMScopedTestService new];
                           value.marker = @"first";
                           return value;
                       }
             broadcastPriority:0];
#if DEBUG
    // 与 App 默认容器一致：同一协议和优先级重复注册（无论实现类是否相同）都会断言，且不改动原注册。
    XCTAssertThrows([container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedSecondService.class factory:nil broadcastPriority:0]);
    XCTAssertThrows([container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:nil broadcastPriority:0]);
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"first");
    // 不同的优先级或协议不受影响。
    XCTAssertNoThrow([container registerService:@protocol(ZDMScopedProbe) priority:1 implementClass:ZDMScopedSecondService.class factory:nil broadcastPriority:0]);
    XCTAssertNoThrow([container registerService:@protocol(ZDMScopedOther) priority:0 implementClass:ZDMScopedThirdService.class factory:nil broadcastPriority:0]);
#else
    // Release 下没有断言：后一次注册替换前一次。
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedSecondService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           ZDMScopedTestService *value = [ZDMScopedSecondService new];
                           value.marker = @"second";
                           return value;
                       }
             broadcastPriority:0];
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"second");
#endif
    [container invalidate];
}

- (void)testManualRegistrationAssertsOnConflictingPriorityInDebug {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    service.marker = @"first";
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
#if DEBUG
    // 同一个实现类可以替换自己的同一注册。
    ZDMScopedTestService *replacement = [ZDMScopedTestService new];
    replacement.marker = @"replacement";
    XCTAssertNoThrow([container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:replacement weakStore:NO]);
    // 同一个实现类用另一个优先级注册同一协议。
    XCTAssertThrows([container manualRegisterService:@protocol(ZDMScopedProbe) priority:1 implementer:service weakStore:NO]);
    // 另一个实现类占用了相同的优先级。
    XCTAssertThrows([container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:[ZDMScopedSecondService new] weakStore:NO]);
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"replacement");
#else
    // Release 下没有断言：不同实现类占用同一优先级时替换旧注册。
    ZDMScopedSecondService *other = [ZDMScopedSecondService new];
    other.marker = @"other";
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:other weakStore:NO];
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"other");
#endif
    [container invalidate];
}

#pragma mark - Creation

- (void)testCreationPrefersFactoryThenClassCreateInstanceThenDefaultInit {
    ZDMContext *context = [ZDMContext new];
    context.extraObj = @"ctx";
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:context];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMCreatedByClassService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           ZDMScopedTestService *value = [ZDMScopedTestService new];
                           value.marker = @"factory";
                           return value;
                       }
             broadcastPriority:0];
    [container registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMCreatedByClassService.class factory:nil broadcastPriority:0];
    [container registerService:@protocol(ZDMScopedOther) priority:0 implementClass:ZDMScopedSecondService.class factory:nil broadcastPriority:0];
    // 同一实现类先由工厂创建；之后的协议共享该实例，不再调用 zdm_createInstance:。
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"factory");
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedAlias) priority:0]], @"factory");
    [container removeService:@protocol(ZDMScopedProbe) priority:0];
    [container removeService:@protocol(ZDMScopedAlias) priority:0];
    [container registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMCreatedByClassService.class factory:nil broadcastPriority:0];
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedAlias) priority:0]], @"created:ctx");
    // 既没有工厂也没有类创建方法时使用默认 init。
    id other = [container service:@protocol(ZDMScopedOther) priority:0];
    XCTAssertNotNil(other);
    XCTAssertNil([self markerOf:other]);
    [container invalidate];
}

- (void)testSetupRunsOnceBeforeServiceBecomesVisible {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger setups = 0;
    __block BOOL visibleDuringSetup = YES;
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           ZDMScopedTestService *value = [ZDMScopedTestService new];
                           value.onSetup = ^{
                               setups++;
                               visibleDuringSetup = [owner serviceWithName:NSStringFromProtocol(@protocol(ZDMScopedProbe)) priority:0 onlyFromCache:YES] != nil;
                           };
                           return value;
                       }
             broadcastPriority:0];
    id first = [container service:@protocol(ZDMScopedProbe) priority:0];
    id second = [container service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqual(((ZDMProxy *)first).target, ((ZDMProxy *)second).target);
    XCTAssertEqual(setups, 1);
    XCTAssertFalse(visibleDuringSetup);
    XCTAssertNotNil([container serviceWithName:NSStringFromProtocol(@protocol(ZDMScopedProbe)) priority:0 onlyFromCache:YES]);
    [container invalidate];
}

- (void)testServicePriorityDefaultsToHighestRegistered {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:1
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           ZDMScopedTestService *value = [ZDMScopedTestService new];
                           value.marker = @"p1";
                           return value;
                       }
             broadcastPriority:0];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:3
                implementClass:ZDMScopedSecondService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           ZDMScopedTestService *value = [ZDMScopedSecondService new];
                           value.marker = @"p3";
                           return value;
                       }
             broadcastPriority:0];
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"p3");
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:1]], @"p1");
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:3]], @"p3");
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:2]);
    [container invalidate];
}

#pragma mark - Removal

- (void)testRemoveServiceReportsResultAndDisposesInstance {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    XCTAssertFalse([container removeService:@protocol(ZDMScopedProbe) priority:0]);
    __block NSInteger disposed = 0;
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           ZDMScopedTestService *value = [ZDMScopedTestService new];
                           value.onDispose = ^{
                               disposed++;
                           };
                           return value;
                       }
             broadcastPriority:0];
    XCTAssertNotNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertTrue([container removeService:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqual(disposed, 1);
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertFalse([container removeService:@protocol(ZDMScopedProbe) priority:0]);
    [container invalidate];
    XCTAssertEqual(disposed, 1);
}

- (void)testRemovingOneProtocolKeepsSharedInstanceUntilLastIsRemoved {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger disposed = 0;
    ZDMServiceFactory factory = ^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
        ZDMScopedTestService *value = [ZDMScopedTestService new];
        value.onDispose = ^{
            disposed++;
        };
        return value;
    };
    [container registerService:@protocol(ZDMScopedProbe) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:0];
    [container registerService:@protocol(ZDMScopedAlias) priority:0 implementClass:ZDMScopedTestService.class factory:factory broadcastPriority:0];
    ZDMProxy *probe = [container service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertTrue([container removeService:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqual(disposed, 0);
    ZDMProxy *alias = [container service:@protocol(ZDMScopedAlias) priority:0];
    XCTAssertEqual(probe.target, alias.target);
    XCTAssertTrue([container removeService:@protocol(ZDMScopedAlias) priority:0]);
    XCTAssertEqual(disposed, 1);
    [container invalidate];
}

#pragma mark - Manual registration

- (void)testStrongManualRegistrationKeepsObjectAlive {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __weak ZDMScopedTestService *weakService;
    @autoreleasepool {
        ZDMScopedTestService *service = [ZDMScopedTestService new];
        service.marker = @"strong";
        weakService = service;
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    }
    [self drainMainQueue];
    @autoreleasepool {
        // 读取 __weak 变量和取服务得到的 ZDMProxy 都会产生自动释放引用，限定在池内以免延长目标寿命。
        XCTAssertNotNil(weakService);
        XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"strong");
    }
    // 失效过程中容器内部生成的临时数组（-O0 下会自动释放）也限定在池内。
    @autoreleasepool {
        [container invalidate];
    }
    XCTAssertNil(weakService);
}

- (void)testWeakManualRegistrationIsRemovedWhenObjectIsReleased {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __weak ZDMScopedTestService *weakService;
    @autoreleasepool {
        ZDMScopedTestService *service = [ZDMScopedTestService new];
        weakService = service;
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:YES];
        XCTAssertNotNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    }
    [self drainMainQueue];
    XCTAssertNil(weakService);
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    [container invalidate];
}

- (void)testManualReplacementDisposesPreviousInstance {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger oldDisposed = 0, newDisposed = 0;
    ZDMScopedTestService *old = [ZDMScopedTestService new];
    old.marker = @"old";
    old.onDispose = ^{
        oldDisposed++;
    };
    ZDMScopedTestService *replacement = [ZDMScopedTestService new];
    replacement.marker = @"new";
    replacement.onDispose = ^{
        newDisposed++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:old weakStore:NO];
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:replacement weakStore:NO];
    XCTAssertEqual(oldDisposed, 1);
    XCTAssertEqual(newDisposed, 0);
    XCTAssertEqualObjects([self markerOf:[container service:@protocol(ZDMScopedProbe) priority:0]], @"new");
    [container invalidate];
    XCTAssertEqual(oldDisposed, 1);
    XCTAssertEqual(newDisposed, 1);
}

#pragma mark - Invalidation cleanup

- (void)testInvalidationDisposesInBroadcastPriorityThenRegistrationOrder {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    NSMutableArray<NSString *> *order = [NSMutableArray new];
    NSArray *specs = @[@[@"low", ZDMScopedTestService.class, @10],
                       @[@"high", ZDMScopedSecondService.class, @100],
                       @[@"mid-first", ZDMScopedThirdService.class, @50],
                       @[@"mid-second", ZDMScopedFourthService.class, @50]];
    NSInteger priority = 1;
    for (NSArray *spec in specs) {
        [container registerService:@protocol(ZDMScopedProbe)
                          priority:priority++
                    implementClass:spec[1]
                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                               ZDMScopedTestService *value = [spec[1] new];
                               value.onDispose = ^{
                                   [order addObject:spec[0]];
                               };
                               return value;
                           }
                 broadcastPriority:[spec[2] integerValue]];
        [container service:@protocol(ZDMScopedProbe) priority:priority - 1];
    }
    [container invalidate];
    XCTAssertEqualObjects(order, (@[@"high", @"mid-first", @"mid-second", @"low"]));
}

- (void)testDisposeExceptionDoesNotBlockOtherServicesOrCompletion {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger disposedAfterThrow = 0, completed = 0;
    ZDMScopedTestService *thrower = [ZDMScopedTestService new];
    thrower.onDispose = ^{
        @throw [NSException exceptionWithName:@"ZDMTestDisposeFailure" reason:@"boom" userInfo:nil];
    };
    ZDMScopedTestService *other = [ZDMScopedTestService new];
    other.onDispose = ^{
        disposedAfterThrow++;
    };
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           return thrower;
                       }
             broadcastPriority:100];
    [container registerService:@protocol(ZDMScopedAlias)
                      priority:0
                implementClass:ZDMScopedSecondService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                           return other;
                       }
             broadcastPriority:0];
    [container service:@protocol(ZDMScopedProbe) priority:0];
    [container service:@protocol(ZDMScopedAlias) priority:0];
    // 单个服务清理失败不能阻止其余服务清理；原异常在清理完成后继续抛出。
    XCTAssertThrowsSpecificNamed([container invalidateWithCompletion:^{
                                     completed++;
                                 }],
                                 NSException, @"ZDMTestDisposeFailure");
    XCTAssertEqual(disposedAfterThrow, 1);
    XCTAssertEqual(completed, 1);
    XCTAssertTrue(container.isInvalidated);
    XCTAssertNoThrow([container invalidate]);
    XCTAssertEqual(disposedAfterThrow, 1);
}

#pragma mark - Broadcast

- (void)testBroadcastKeepsRegistrationOrderForEqualPriority {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    NSMutableArray *events = [NSMutableArray new];
    NSArray *classes = @[ZDMScopedTestService.class, ZDMScopedSecondService.class, ZDMScopedThirdService.class];
    for (NSUInteger i = 0; i < classes.count; i++) {
        [container registerService:@protocol(ZDMScopedProbe)
                          priority:i + 1
                    implementClass:classes[i]
                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *ctx) {
                               ZDMScopedTestService *value = [classes[i] new];
                               value.onEvent = ^{
                                   [events addObject:@(i)];
                               };
                               return value;
                           }
                 broadcastPriority:7];
        [container service:@protocol(ZDMScopedProbe) priority:i + 1];
    }
    [(id<ZDMScopedProbe>)[container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)] receive];
    XCTAssertEqualObjects(events, (@[@0, @1, @2]));
    [container invalidate];
}

- (void)testBroadcastSkipsTargetsMissingOptionalMethodAndReturnsZero {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger received = 0;
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    service.onEvent = ^{
        received++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    id<ZDMScopedProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    [proxy receive];
    XCTAssertEqual(received, 1);
    // 服务没有实现的可选方法既不崩溃，也返回零值。
    XCTAssertFalse([proxy emptyFlag]);
    XCTAssertEqual([proxy emptyRange].length, 0);
    XCTAssertTrue([(id)proxy conformsToProtocol:@protocol(ZDMScopedProbe)]);
    XCTAssertTrue([(id)proxy respondsToSelector:@selector(receive)]);
    XCTAssertFalse([(id)proxy respondsToSelector:@selector(emptyFlag)]);
    [container invalidate];
}

- (void)testProxyOutlivingContainerIsHarmless {
    id<ZDMScopedProbe> proxy;
    __block NSInteger received = 0;
    __weak ZDMContainer *weakContainer;
    @autoreleasepool {
        ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
        weakContainer = container;
        ZDMScopedTestService *service = [ZDMScopedTestService new];
        service.onEvent = ^{
            received++;
        };
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
        proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
        [container invalidate];
    }
    // 代理不持有容器；容器释放后调用既不崩溃也不再投递。
    XCTAssertNil(weakContainer);
    XCTAssertNoThrow([proxy receive]);
    XCTAssertEqual(received, 0);
}

@end
