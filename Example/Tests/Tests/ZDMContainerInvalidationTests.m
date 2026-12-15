#import "ZDMContainerTestSupport.h"

// 相等语义不能合并不同类的真实服务；容器所有权必须按指针去重。
@interface ZDMEqualService : ZDMScopedTestService

@end

@implementation ZDMEqualService

- (NSUInteger)hash {
    return 1;
}

- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:ZDMEqualService.class];
}

@end

@interface ZDMEqualOtherService : ZDMEqualService

@end

@implementation ZDMEqualOtherService

@end

@interface ZDMContainerInvalidationTests : XCTestCase

@end

@implementation ZDMContainerInvalidationTests

- (void)testServiceProxyStopsForwardingBeforeDisposeEvenWithExternalOwner {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    service.marker = @"live";
    id<ZDMScopedProbe> proxy;
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    proxy = [container service:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqualObjects(proxy.marker, @"live");
    service.onDispose = ^{
        XCTAssertNil(proxy.marker);
    };
    [container invalidate];
    XCTAssertNil(((ZDMProxy *)proxy).target);
    XCTAssertFalse([proxy respondsToSelector:@selector(receive)]);
    XCTAssertNil(proxy.marker);
    XCTAssertTrue(NSEqualRanges([proxy emptyRange], NSMakeRange(0, 0)));
    XCTAssertEqualObjects(service.marker, @"live");
}

- (void)testInvalidationDuringBroadcastStopsRemainingTargets {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    NSMutableArray *events = [NSMutableArray new];
    ZDMScopedTestService *first = [ZDMScopedTestService new];
    first.onEvent = ^{
        [events addObject:@"first-enter"];
        [container invalidateWithCompletion:^{
            [events addObject:@"completion"];
        }];
        XCTAssertNil([container service:@protocol(ZDMScopedOther) priority:0]);
        [events addObject:@"first-exit"];
    };
    first.onDispose = ^{
        [events addObject:@"dispose"];
    };
    ZDMScopedSecondService *second = [ZDMScopedSecondService new];
    second.onEvent = ^{
        [events addObject:@"second"];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:100 implementer:first weakStore:NO];
    [container manualRegisterService:@protocol(ZDMScopedOther) priority:0 implementer:second weakStore:NO];
    id<ZDMScopedProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    [proxy receive];
    XCTAssertEqualObjects(events, (@[@"first-enter", @"first-exit", @"dispose", @"completion"]));
    [proxy receive];
    XCTAssertEqual(events.count, 4);
}

- (void)testNestedBroadcastAndExceptionAlwaysReleaseActivity {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    __block BOOL nested = NO;
    __block BOOL completed = NO;
    __block NSInteger disposed = 0;
    __block id<ZDMScopedProbe> proxy;
    service.onEvent = ^{
        if (!nested) {
            nested = YES;
            [proxy receive];
        } else {
            [container invalidateWithCompletion:^{
                completed = YES;
            }];
            @throw [NSException exceptionWithName:@"test.expected" reason:nil userInfo:nil];
        }
    };
    service.onDispose = ^{
        disposed++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    XCTAssertThrows([proxy receive]);
    XCTAssertTrue(completed);
    XCTAssertEqual(disposed, 1);
    proxy = nil;
}

- (void)testFactoryInvalidatesBeforeReturning {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    // 工厂由容器持有，操作房间生命周期时用弱引用避免循环持有。
    __weak ZDMContainer *weakContainer = container;
    NSMutableArray *events = [NSMutableArray new];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           [weakContainer invalidateWithCompletion:^{
                               [events addObject:@"completion"];
                           }];
                           [events addObject:@"factory-return"];
                           ZDMScopedTestService *service = [ZDMScopedTestService new];
                           service.onSetup = ^{
                               [events addObject:@"setup"];
                           };
                           service.onDispose = ^{
                               [events addObject:@"dispose"];
                           };
                           return service;
                       }
             broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqualObjects(events, (@[@"factory-return", @"dispose", @"completion"]));
}

- (void)testRepeatedInvalidationCompletesEachRequestOnce {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    __block NSInteger disposed = 0;
    __block NSInteger completed = 0;
    service.onDispose = ^{
        disposed++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    [container manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:service weakStore:NO];
    [container invalidateWithCompletion:^{
        completed++;
    }];
    [container invalidateWithCompletion:^{
        completed++;
    }];
    XCTAssertEqual(disposed, 1);
    XCTAssertEqual(completed, 2);
}

- (void)testDisposeReentryDoesNotRepeatCleanup {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    __block NSInteger disposed = 0;
    __block NSInteger completed = 0;
    service.onDispose = ^{
        disposed++;
        [container invalidateWithCompletion:^{
            completed++;
        }];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    [container invalidateWithCompletion:^{
        completed++;
    }];
    XCTAssertEqual(disposed, 1);
    XCTAssertEqual(completed, 2);
}

- (void)testOffThreadWeakDeallocCannotRemoveReplacement {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block ZDMScopedTestService *old = [ZDMScopedTestService new];
    ZDMScopedTestService *replacement = [ZDMScopedTestService new];
    replacement.marker = @"replacement";
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:old weakStore:YES];
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:replacement weakStore:NO];
    // 后台析构后，内部弱清理会切回主队列；等它执行完再核实新注册仍存在。
    // dispatch_sync 可能直接在调用线程执行，必须用 async 才能保证真正在后台析构。
    XCTestExpectation *released = [self expectationWithDescription:@"released off main"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        XCTAssertFalse(NSThread.isMainThread);
        old = nil;
        // 弱清理回调在 old 析构时已排入主队列，这个后续任务排在它之后。
        dispatch_async(dispatch_get_main_queue(), ^{
            [released fulfill];
        });
    });
    [self waitForExpectations:@[released] timeout:5];
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedProbe) priority:0] marker], @"replacement");
    [container invalidate];
}

- (void)testRemovalDisposeCanInvalidateRemainingServices {
    // 移除单项时的清理也可能触发整容器失效，剩余服务仍须清理后才完成。
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *first = [ZDMScopedTestService new];
    ZDMScopedSecondService *second = [ZDMScopedSecondService new];
    __block NSInteger disposed = 0;
    __block NSInteger countAtCompletion = 0;
    first.onDispose = ^{
        disposed++;
        [container invalidateWithCompletion:^{
            countAtCompletion = disposed;
        }];
    };
    second.onDispose = ^{
        disposed++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:first weakStore:NO];
    [container manualRegisterService:@protocol(ZDMScopedOther) priority:0 implementer:second weakStore:NO];
    [container removeService:@protocol(ZDMScopedProbe) priority:0];
    XCTAssertEqual(disposed, 2);
    XCTAssertEqual(countAtCompletion, 2);
}

// 替换注册触发旧实例清理时，清理回调可以立即使整个容器失效。
- (void)testReplacementRegistrationCannotRepublishAfterDisposeInvalidates {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *old = [ZDMScopedTestService new];
    old.onDispose = ^{
        [container invalidate];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:old weakStore:NO];
#if DEBUG
    // Debug 下同一协议和优先级重复注册会在改动任何状态前断言，替换流程只在 Release 下存在。
    XCTAssertThrows([container registerService:@protocol(ZDMScopedProbe)
                                      priority:0
                                implementClass:ZDMScopedSecondService.class
                                       factory:nil
                             broadcastPriority:0]);
    XCTAssertFalse(container.isInvalidated);
#else
    __weak NSObject *weakCapture;
    @autoreleasepool {
        NSObject *capture = [NSObject new];
        weakCapture = capture;
        [container registerService:@protocol(ZDMScopedProbe)
                          priority:0
                    implementClass:ZDMScopedSecondService.class
                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                               (void)capture;
                               return [ZDMScopedSecondService new];
                           }
                 broadcastPriority:0];
    }
    XCTAssertTrue(container.isInvalidated);
    XCTAssertNil(weakCapture);
#endif
    [container invalidate];
}

- (void)testManualReplacementCannotSurviveDisposeInvalidation {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *old = [ZDMScopedTestService new];
    old.onDispose = ^{
        [container invalidate];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:old weakStore:NO];
    __weak ZDMScopedTestService *weakReplacement;
    @autoreleasepool {
        ZDMScopedTestService *replacement = [ZDMScopedTestService new];
        weakReplacement = replacement;
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:replacement weakStore:NO];
    }
    XCTAssertTrue(container.isInvalidated);
    XCTAssertNil(weakReplacement);
}

- (void)testEqualDistinctServicesBothReceiveAndDispose {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMEqualService *first = [ZDMEqualService new];
    ZDMEqualOtherService *second = [ZDMEqualOtherService new];
    __block NSInteger received = 0, disposed = 0;
    first.onEvent = second.onEvent = ^{
        received++;
    };
    first.onDispose = second.onDispose = ^{
        disposed++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:10 implementer:first weakStore:NO];
    [container manualRegisterService:@protocol(ZDMScopedOther) priority:0 implementer:second weakStore:NO];
    [(id<ZDMScopedProbe>)[container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)] receive];
    XCTAssertEqual(received, 2);
    [container invalidate];
    XCTAssertEqual(disposed, 2);
}

- (void)testWeakOldAliasCannotRemoveLiveSameClassReplacement {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block ZDMScopedTestService *old = [ZDMScopedTestService new];
    ZDMScopedTestService *replacement = [ZDMScopedTestService new];
    replacement.marker = @"live";
    @autoreleasepool {
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:old weakStore:YES];
        [container manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:replacement weakStore:NO];
    }
    @autoreleasepool {
        old = nil;
    }
    XCTestExpectation *drained = [self expectationWithDescription:@"main queue drained"];
    dispatch_async(dispatch_get_main_queue(), ^{
        [drained fulfill];
    });
    [self waitForExpectations:@[drained] timeout:5];
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedProbe) priority:0] marker], @"live");
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedAlias) priority:0] marker], @"live");
    [container invalidate];
}

- (void)testFactoryManualTakeoverDoesNotSetupOrDisposeCurrentObject {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger setups = 0, disposals = 0;
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           ZDMScopedTestService *object = [ZDMScopedTestService new];
                           object.marker = @"live";
                           object.onSetup = ^{
                               setups++;
                           };
                           object.onDispose = ^{
                               disposals++;
                           };
                           [owner manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:object weakStore:NO];
                           return object;
                       }
             broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqual(setups, 0);
    XCTAssertEqual(disposals, 0);
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedProbe) priority:0] marker], @"live");
    [container invalidate];
    XCTAssertEqual(disposals, 1);
}

- (void)testSetupManualTakeoverDoesNotDisposeCurrentObject {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger disposals = 0;
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           ZDMScopedTestService *object = [ZDMScopedTestService new];
                           __weak ZDMScopedTestService *weakObject = object;
                           object.onSetup = ^{
                               [owner manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:weakObject weakStore:NO];
                           };
                           object.onDispose = ^{
                               disposals++;
                           };
                           return object;
                       }
             broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqual(disposals, 0);
    XCTAssertNotNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    [container invalidate];
    XCTAssertEqual(disposals, 1);
}

- (void)testDeallocationDisposesActiveContainerOnce {
    __block NSInteger disposed = 0;
    @autoreleasepool {
        ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
        ZDMScopedTestService *object = [ZDMScopedTestService new];
        object.onDispose = ^{
            disposed++;
        };
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:object weakStore:NO];
    }
    XCTAssertEqual(disposed, 1);
    @autoreleasepool {
        ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
        ZDMScopedTestService *object = [ZDMScopedTestService new];
        object.onDispose = ^{
            disposed++;
        };
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:object weakStore:NO];
        [container invalidate];
    }
    XCTAssertEqual(disposed, 2);
}

- (void)testOffThreadDeallocationDisposesOnMainThread {
    __block NSInteger disposed = 0;
    XCTestExpectation *done = [self expectationWithDescription:@"disposed on main"];
    __block ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *object = [ZDMScopedTestService new];
    object.onDispose = ^{
        XCTAssertTrue(NSThread.isMainThread);
        disposed++;
        [done fulfill];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:object weakStore:NO];
    object = nil;
    // 最后一个强引用在后台线程释放：兜底清理必须切回主线程执行。
    // dispatch_sync 可能直接在调用线程执行，必须用 async 才能保证真正在后台析构。
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        XCTAssertFalse(NSThread.isMainThread);
        container = nil;
    });
    [self waitForExpectations:@[done] timeout:5];
    XCTAssertEqual(disposed, 1);
}

- (void)testTypedProxyRejectsForeignReplacementTargets {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    ZDMScopedTestService *owned = [ZDMScopedTestService new];
    __block NSInteger received = 0, foreignReceived = 0;
    owned.onEvent = ^{
        received++;
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:owned weakStore:NO];
    ZDMBroadcastProxy *proxy = [container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)];
    __weak ZDMScopedTestService *weakForeign;
    @autoreleasepool {
        ZDMScopedTestService *foreign = [ZDMScopedTestService new];
        foreign.onEvent = ^{
            foreignReceived++;
        };
        weakForeign = foreign;
        [proxy replaceTargetSet:@[foreign]];
        [(id<ZDMScopedProbe>)proxy receive];
    }
    XCTAssertEqual(received, 1);
    XCTAssertEqual(foreignReceived, 0);
    XCTAssertNil(weakForeign);
    [container invalidate];
    [(id<ZDMScopedProbe>)proxy receive];
    XCTAssertEqual(received, 1);
}

- (void)testFactoryPublicationCannotOverwriteSameClassManualTakeover {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger manualDisposals = 0, createdDisposals = 0, setups = 0;
    ZDMScopedTestService *manual = [ZDMScopedTestService new];
    manual.marker = @"manual";
    manual.onDispose = ^{
        manualDisposals++;
    };
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           // 同类的另一个协议在创建期间接管了共享缓存。
                           [owner manualRegisterService:@protocol(ZDMScopedAlias) priority:0 implementer:manual weakStore:NO];
                           ZDMScopedTestService *created = [ZDMScopedTestService new];
                           created.marker = @"created";
                           created.onSetup = ^{
                               setups++;
                           };
                           created.onDispose = ^{
                               createdDisposals++;
                           };
                           return created;
                       }
             broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertEqual(createdDisposals, 1);
    XCTAssertEqual(setups, 0);
    XCTAssertEqual(manualDisposals, 0);
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedAlias) priority:0] marker], @"manual");
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedProbe) priority:0] marker], @"manual");
    [container invalidate];
    XCTAssertEqual(manualDisposals, 1);
    XCTAssertEqual(createdDisposals, 1);
}

- (void)testRemoveAndReregisterDuringBroadcastKeepsObjectAlive {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger disposals = 0;
    ZDMScopedTestService *service = [ZDMScopedTestService new];
    service.marker = @"live";
    service.onDispose = ^{
        disposals++;
    };
    service.onEvent = ^{
        [container removeService:@protocol(ZDMScopedProbe) priority:0];
        [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    };
    [container manualRegisterService:@protocol(ZDMScopedProbe) priority:0 implementer:service weakStore:NO];
    [(id<ZDMScopedProbe>)[container broadcastProxyForProtocol:@protocol(ZDMScopedProbe)] receive];
    XCTAssertEqual(disposals, 0);
    XCTAssertEqualObjects([(id<ZDMScopedProbe>)[container service:@protocol(ZDMScopedProbe) priority:0] marker], @"live");
    [container invalidate];
    XCTAssertEqual(disposals, 1);
}

- (void)testFactoryResultIsNotReturnedWhenActivityExitInvalidatesContainer {
    ZDMContainer *container = [[ZDMContainer alloc] initWithContext:nil];
    __block NSInteger createdDisposals = 0;
    ZDMScopedSecondService *other = [ZDMScopedSecondService new];
    other.onDispose = ^{
        [container invalidate];
    };
    [container manualRegisterService:@protocol(ZDMScopedOther) priority:0 implementer:other weakStore:NO];
    [container registerService:@protocol(ZDMScopedProbe)
                      priority:0
                implementClass:ZDMScopedTestService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           // 移除的清理要等工厂退出活动后才执行，并使容器失效。
                           [owner removeService:@protocol(ZDMScopedOther) priority:0];
                           ZDMScopedTestService *created = [ZDMScopedTestService new];
                           created.onDispose = ^{
                               createdDisposals++;
                           };
                           return created;
                       }
             broadcastPriority:0];
    XCTAssertNil([container service:@protocol(ZDMScopedProbe) priority:0]);
    XCTAssertTrue(container.isInvalidated);
    XCTAssertEqual(createdDisposals, 1);
}

@end
