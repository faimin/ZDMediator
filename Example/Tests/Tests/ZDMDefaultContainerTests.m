#import <XCTest/XCTest.h>
#import <objc/runtime.h>
#import <ZDMediator/ZDMediator.h>
#import <ZDMediator/ZDMProxy.h>
#import <ZDMediator/NSObject+ZDMOnDealloc.h>

// 这些用例固定 App 默认容器（ZDMOneForAll 外观）的历史语义。
// 默认容器是进程级单例，所以每个用例使用独立协议/优先级，并在 tearDown 中清理。

@protocol ZDMDCProbe <ZDMCommonProtocol>

- (NSString *)marker;

@end

@protocol ZDMDCOther <ZDMCommonProtocol>

- (NSString *)otherMarker;

@end

@protocol ZDMDCEvents <ZDMCommonProtocol>

- (NSString *)handleEvent:(NSString *)event;
- (NSString *)zdmDCSelectorOnly:(NSString *)value;
- (void)zdmDCNoResult;

@end

@protocol ZDMDCClassProtocol <NSObject>

+ (NSString *)classMarker;

@end

@protocol ZDMDCHybridProtocol <NSObject>

+ (NSString *)classMarker;
- (NSString *)instanceMarker;

@end

@protocol ZDMDCLazyProtocol <NSObject>

- (NSString *)lazyMarker;

@end

@protocol ZDMDCBroadcastProtocol <NSObject>

- (NSString *)zdmDCBroadcastPing:(NSString *)value;

@end

static NSInteger ZDMDCCreations;

@interface ZDMDCService : NSObject <ZDMDCProbe, ZDMDCOther>

@property (nonatomic, copy) NSString *tag;

@end

@implementation ZDMDCService

- (instancetype)init {
    if (self = [super init]) {
        @synchronized (ZDMDCService.class) {
            ZDMDCCreations++;
        }
        _tag = @"default";
    }
    return self;
}

- (NSString *)marker {
    return [@"service:" stringByAppendingString:self.tag];
}

- (NSString *)otherMarker {
    return @"other";
}

@end

@interface ZDMDCConcreteService : ZDMDCService

@end

@implementation ZDMDCConcreteService

@end

@interface ZDMDCSecondService : NSObject <ZDMDCProbe>

@end

@implementation ZDMDCSecondService

- (NSString *)marker {
    return @"second";
}

- (NSString *)handleEvent:(NSString *)event {
    return [@"second:" stringByAppendingString:event];
}

@end

// 由 Mach-O 自动注册（autoInit），专门承接事件与按 SEL 广播的用例。
@interface ZDMDCEventService : NSObject <ZDMDCEvents>

@end

@implementation ZDMDCEventService

- (NSString *)handleEvent:(NSString *)event {
    return [@"handled:" stringByAppendingString:event];
}

- (NSString *)zdmDCSelectorOnly:(NSString *)value {
    return [@"selector:" stringByAppendingString:value];
}

- (void)zdmDCNoResult {
}

@end

// 通过 +zdm_createInstance: 创建并接收默认容器的 Context。
@interface ZDMDCCreatedService : NSObject <ZDMDCProbe>

@property (nonatomic, copy) NSString *tag;

@end

@implementation ZDMDCCreatedService

+ (instancetype)zdm_createInstance:(ZDMContext *)context {
    ZDMDCCreatedService *service = [self new];
    service.tag = [NSString stringWithFormat:@"created:%@", context.extraObj];
    return service;
}

- (NSString *)marker {
    return self.tag;
}

@end

@interface ZDMDCClassService : NSObject <ZDMDCClassProtocol>

- (NSString *)zdmDCInstanceOnly;

@end

@implementation ZDMDCClassService

+ (NSString *)classMarker {
    return @"class-marker";
}

- (NSString *)zdmDCInstanceOnly {
    return @"instance-only";
}

@end

@interface ZDMDCHybridService : NSObject <ZDMDCHybridProtocol>

@end

@implementation ZDMDCHybridService

+ (NSString *)classMarker {
    return @"hybrid-class";
}

- (NSString *)instanceMarker {
    return @"hybrid-instance";
}

@end

@interface ZDMDCLazyService : NSObject <ZDMDCLazyProtocol>

@end

@implementation ZDMDCLazyService

- (NSString *)lazyMarker {
    return @"lazy";
}

@end

// 只被一个用例触碰的自动服务，确保它的实例由 -dispatchWithSELAndArgs: 首次创建。
@protocol ZDMDCUntouchedProtocol <NSObject>

- (NSString *)zdmDCUntouched;

@end

@interface ZDMDCUntouchedService : NSObject <ZDMDCUntouchedProtocol>

@end

@implementation ZDMDCUntouchedService

- (NSString *)zdmDCUntouched {
    return @"untouched";
}

@end

// 同时拥有类方法和实例方法、但不通过 Mach-O 注册，用来构造“注册信息已被释放”的场景。
@protocol ZDMDCHolderProtocol <NSObject>

+ (NSString *)holderClassMarker;
- (NSString *)holderInstanceMarker;

@end

@interface ZDMDCHolderService : NSObject <ZDMDCHolderProtocol>

@end

@implementation ZDMDCHolderService

+ (NSString *)holderClassMarker {
    return @"holder-class";
}

- (NSString *)holderInstanceMarker {
    return @"holder-instance";
}

@end

@interface ZDMDCBroadcastService : NSObject <ZDMDCBroadcastProtocol>

@end

@implementation ZDMDCBroadcastService

- (NSString *)zdmDCBroadcastPing:(NSString *)value {
    return [@"pong:" stringByAppendingString:value];
}

@end

// Mach-O 自动注册：类方法服务、不自动创建的服务，以及缺少键的无效记录。
ZDMediatorOFARegisterManual(ZDMDCClassProtocol, ZDMDCClassService, 0, true, true)
ZDMediatorOFARegisterManual(ZDMDCHybridProtocol, ZDMDCHybridService, 0, true, true)
ZDMediatorOFARegisterManual(ZDMDCLazyProtocol, ZDMDCLazyService, 0, false, false)
ZDMediatorOFARegisterManual(ZDMDCEvents, ZDMDCEventService, 0, true, false)
ZDMediatorOFARegisterManual(ZDMDCBroadcastProtocol, ZDMDCBroadcastService, 0, true, false)
ZDMediatorOFARegisterManual(ZDMDCUntouchedProtocol, ZDMDCUntouchedService, 0, true, false)
#if !DEBUG
// Debug 下同协议同优先级由不同类注册会在加载时断言；Release 下后注册的类覆盖先注册的类。
@protocol ZDMDCReplaceProtocol <NSObject>

@end

@interface ZDMDCReplaceFirst : NSObject <ZDMDCReplaceProtocol>

@end

@implementation ZDMDCReplaceFirst

@end

@interface ZDMDCReplaceSecond : NSObject <ZDMDCReplaceProtocol>

@end

@implementation ZDMDCReplaceSecond

@end

ZDMediatorOFARegisterManual(ZDMDCReplaceProtocol, ZDMDCReplaceFirst, 0, true, false)
ZDMediatorOFARegisterManual(ZDMDCReplaceProtocol, ZDMDCReplaceSecond, 0, true, false)
#endif
__attribute__((used, section(SEG_DATA "," ZDMediatorOFASectionName))) static struct ZDMMachoOFARegisterKV ZDMDCInvalidEntry = {
    .key = NULL,
    .value = NULL,
    .autoInit = 0,
    .allClsMethod = 0,
    .priority = 0,
};

@interface ZDMDefaultContainerTests : XCTestCase

@end

@implementation ZDMDefaultContainerTests

- (void)setUp {
    [super setUp];
    ZDMDCCreations = 0;
}

- (void)tearDown {
    // 只清理本用例手动注册的服务；Mach-O 自动注册只会加载一次，不能删除。
    for (NSNumber *priority in @[@0, @7001, @7002, @7003]) {
        [ZDMOneForAll removeService:@protocol(ZDMDCProbe) priority:priority.integerValue autoInitAgain:NO];
        [ZDMOneForAll removeService:@protocol(ZDMDCOther) priority:priority.integerValue autoInitAgain:NO];
    }
    [ZDMOneForAll removeService:@protocol(ZDMDCBroadcastProtocol) priority:7001 autoInitAgain:NO];
    ZDMOneForAll.shareInstance.context = nil;
    [super tearDown];
}

- (id<ZDMDCProbe>)probeAt:(NSInteger)priority {
    return (id<ZDMDCProbe>)[ZDMOneForAll service:@protocol(ZDMDCProbe) priority:priority];
}

#pragma mark - Facade

- (void)testSingletonSurvivesAllocNewAndRepeatedInit {
    ZDMOneForAll *shared = ZDMOneForAll.shareInstance;
    XCTAssertEqual([ZDMOneForAll alloc], shared);
    XCTAssertEqual([ZDMOneForAll new], shared);
    XCTAssertEqual([[ZDMOneForAll alloc] init], shared);
    XCTAssertNotNil(ZDMOneForAll.defaultContainer);
}

- (void)testContextRoundTripsThroughFacade {
    ZDMContext *context = [ZDMContext new];
    ZDMOneForAll.shareInstance.context = context;
    XCTAssertEqual(ZDMOneForAll.shareInstance.context, context);
    XCTAssertEqual(ZDMOneForAll.defaultContainer.context, context);
}

#pragma mark - Class registration and lookup

- (void)testRegisterClassDoesNotAutoCreateButDispatchDoes {
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class];
    NSString *name = NSStringFromProtocol(@protocol(ZDMDCProbe));
    // 类注册不带 autoInit：获取服务不会创建实例。
    XCTAssertNil([self probeAt:7001]);
    XCTAssertNil([ZDMOneForAll serviceWithName:name priority:7001 onlyFromCache:YES]);
    XCTAssertEqual(ZDMDCCreations, 0);
    XCTAssertTrue([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCService.class]);
    // 按协议分发会为缺失的实例创建对象，之后获取服务就能读到缓存。
    NSArray *results = [ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)];
    XCTAssertEqualObjects(results, @[@"service:default"]);
    XCTAssertEqual(ZDMDCCreations, 1);
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:default");
    XCTAssertEqualObjects([[ZDMOneForAll serviceWithName:name priority:7001] marker], @"service:default");
    XCTAssertNotNil([ZDMOneForAll serviceWithName:name priority:7001 onlyFromCache:YES]);
    NSArray *services = [[ZDMOneForAll allInitializedObjects] allObjects];
    XCTAssertEqual([services filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id value, id bindings) {
                                 return [value isKindOfClass:ZDMDCService.class];
                             }]]
                       .count,
                   1);
}

- (void)testZeroPriorityFallsBackToHighestRegisteredPriority {
    ZDMDCService *low = [ZDMDCService new];
    low.tag = @"low";
    ZDMDCSecondService *high = [ZDMDCSecondService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:low weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7002 implementer:high weakStore:NO];
    XCTAssertEqualObjects([[self probeAt:0] marker], @"second");
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:low");
    XCTAssertNil([self probeAt:7003]);
}

- (void)testServiceWithNilNameOrUnknownProtocolReturnsNil {
    NSString *nilName = nil;
    XCTAssertNil([ZDMOneForAll serviceWithName:nilName priority:0]);
    XCTAssertNil([ZDMOneForAll serviceWithName:@"ZDMDCNotRegisteredAnywhere" priority:0]);
}

- (void)testClassCreateInstanceReceivesContext {
    ZDMContext *context = [ZDMContext new];
    context.extraObj = @"ctx";
    ZDMOneForAll.shareInstance.context = context;
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCCreatedService.class];
    XCTAssertEqualObjects([ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)], @[@"created:ctx"]);
}

- (void)testPublicRegistrationFactoryTakesPrecedenceOverDefaultInit {
    ZDMContext *context = [ZDMContext new];
    context.extraObj = @"ctx";
    ZDMOneForAll.shareInstance.context = context;
    __block NSInteger factoryCalls = 0;
    // 通过公共协议注册的工厂应收到 App 默认容器及其 Context。
    [ZDMOneForAll.defaultContainer registerService:@protocol(ZDMDCProbe)
                                          priority:7001
                                    implementClass:ZDMDCService.class
                                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *factoryContext) {
                                               factoryCalls++;
                                               XCTAssertEqual(owner, ZDMOneForAll.defaultContainer);
                                               XCTAssertEqual(factoryContext, context);
                                               ZDMDCService *service = [ZDMDCService new];
                                               service.tag = factoryContext.extraObj;
                                               return service;
                                           }
                                 broadcastPriority:0];
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:ctx");
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:ctx");
    XCTAssertEqual(factoryCalls, 1);
}

- (void)testRegisteredFactoryResolvingItsOwnServiceDoesNotRecurse {
    __block NSInteger factoryCalls = 0;
    __block id nestedResult = [NSNull null];
    [ZDMOneForAll.defaultContainer registerService:@protocol(ZDMDCProbe)
                                          priority:7001
                                    implementClass:ZDMDCService.class
                                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                                               factoryCalls++;
                                               // 工厂创建期间再次获取自己：循环依赖得到 nil，而不是无限递归。
                                               nestedResult = [owner service:@protocol(ZDMDCProbe) priority:7001];
                                               return [ZDMDCService new];
                                           }
                                 broadcastPriority:0];
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:default");
    XCTAssertNil(nestedResult);
    XCTAssertEqual(factoryCalls, 1);
}

- (void)testFactoryCachesSubclassUnderRegisteredClass {
    id<ZDMServiceContainer> container = ZDMOneForAll.defaultContainer;
    [container registerService:@protocol(ZDMDCProbe)
                      priority:7001
                implementClass:ZDMDCService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           return [ZDMDCConcreteService new];
                       }
             broadcastPriority:0];
    ZDMProxy *first = (ZDMProxy *)[self probeAt:7001];
    NSString *name = NSStringFromProtocol(@protocol(ZDMDCProbe));
    ZDMProxy *cached = [container serviceWithName:name priority:7001 onlyFromCache:YES];
    XCTAssertNotNil(cached.target);
    XCTAssertEqual(first.target, cached.target);
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:default");
    XCTAssertEqual(ZDMDCCreations, 1);
    id<ZDMDCProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMDCProbe)];
    XCTAssertEqualObjects([proxy marker], @"service:default");
    XCTAssertTrue([container removeService:@protocol(ZDMDCProbe) priority:7001]);
    XCTAssertNil([proxy marker]);
}

- (void)testFactoryCannotOverwriteManualTakeover {
    ZDMDCService *manual = [ZDMDCService new];
    manual.tag = @"manual";
    [ZDMOneForAll.defaultContainer registerService:@protocol(ZDMDCProbe)
                                          priority:7001
                                    implementClass:ZDMDCService.class
                                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                                               [owner manualRegisterService:@protocol(ZDMDCOther) priority:7001 implementer:manual weakStore:NO];
                                               return [ZDMDCService new];
                                           }
                                 broadcastPriority:0];
    XCTAssertNil([self probeAt:7001]);
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:manual");
    XCTAssertEqual(((ZDMProxy *)[ZDMOneForAll service:@protocol(ZDMDCOther) priority:7001]).target, manual);
}

- (void)testFactoryCannotPublishAfterRemoval {
    id<ZDMServiceContainer> container = ZDMOneForAll.defaultContainer;
    [container registerService:@protocol(ZDMDCProbe)
                      priority:7001
                implementClass:ZDMDCService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           [owner removeService:@protocol(ZDMDCProbe) priority:7001];
                           return [ZDMDCService new];
                       }
             broadcastPriority:0];
    XCTAssertNil([self probeAt:7001]);
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class];
    XCTAssertNil([self probeAt:7001]);
}

- (void)testConcurrentRequestsShareOneFactoryExecution {
    XCTestExpectation *entered = [self expectationWithDescription:@"first factory entered"];
    XCTestExpectation *secondStarted = [self expectationWithDescription:@"second request started"];
    XCTestExpectation *finished = [self expectationWithDescription:@"both requests finished"];
    finished.expectedFulfillmentCount = 2;
    dispatch_semaphore_t finish = dispatch_semaphore_create(0);
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
    id<ZDMServiceContainer> container = ZDMOneForAll.defaultContainer;
    [container registerService:@protocol(ZDMDCProbe)
                      priority:7001
                implementClass:ZDMDCService.class
                       factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                           [entered fulfill];
                           dispatch_semaphore_wait(finish, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
                           return [ZDMDCService new];
                       }
             broadcastPriority:0];
    __block id first, second;
    dispatch_async(queue, ^{
        first = ((ZDMProxy *)[self probeAt:7001]).target;
        [finished fulfill];
    });
    [self waitForExpectations:@[entered] timeout:3];
    dispatch_async(queue, ^{
        [secondStarted fulfill];
        second = ((ZDMProxy *)[self probeAt:7001]).target;
        [finished fulfill];
    });
    [self waitForExpectations:@[secondStarted] timeout:3];
    // 保持首个工厂未完成，给第二个请求进入解析的机会。即使回归导致重复创建也释放两个请求。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        dispatch_semaphore_signal(finish);
        dispatch_semaphore_signal(finish);
    });
    [self waitForExpectations:@[finished] timeout:5];
    XCTAssertNotNil(first);
    XCTAssertEqual(first, second);
    XCTAssertEqual(ZDMDCCreations, 1);
}

- (void)testThrowingFactoryAllowsRetry {
    __block NSInteger calls = 0;
    [ZDMOneForAll.defaultContainer registerService:@protocol(ZDMDCProbe)
                                          priority:7001
                                    implementClass:ZDMDCService.class
                                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                                               if (++calls == 1) {
                                                   @throw [NSException exceptionWithName:@"factory" reason:nil userInfo:nil];
                                               }
                                               return [ZDMDCService new];
                                           }
                                 broadcastPriority:0];
    XCTAssertThrows([self probeAt:7001]);
    XCTAssertNotNil([self probeAt:7001]);
    XCTAssertEqual(calls, 2);
}

- (void)testFactoriesOnDifferentThreadsBreakCircularWait {
    dispatch_queue_t queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
    NSCondition *start = [NSCondition new];
    __block NSInteger entered = 0;
    XCTestExpectation *finished = [self expectationWithDescription:@"circular requests finished"];
    finished.expectedFulfillmentCount = 2;
    id<ZDMServiceContainer> container = ZDMOneForAll.defaultContainer;
    for (NSInteger priority = 7001; priority <= 7002; priority++) {
        Class cls = priority == 7001 ? ZDMDCService.class : ZDMDCSecondService.class;
        [container registerService:@protocol(ZDMDCProbe)
                          priority:priority
                    implementClass:cls
                           factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                               // 两个工厂都已登记，才允许相互获取服务，避免退化成同线程递归。
                               [start lock];
                               entered++;
                               [start broadcast];
                               NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
                               while (entered < 2 && [start waitUntilDate:deadline]) {
                                   // 唤醒后仍需检查条件，不能把一次唤醒当成另一个工厂已就绪。
                               }
                               BOOL ready = entered == 2;
                               [start unlock];
                               XCTAssertTrue(ready);
                               if (!ready) {
                                   return nil;
                               }
                               [owner service:@protocol(ZDMDCProbe) priority:priority == 7001 ? 7002 : 7001];
                               return [cls new];
                           }
                 broadcastPriority:0];
        dispatch_async(queue, ^{
            XCTAssertNotNil([self probeAt:priority]);
            [finished fulfill];
        });
    }
    [self waitForExpectations:@[finished] timeout:5];
    XCTAssertEqual(ZDMDCCreations, 1);
}

- (void)testDefaultContainerDoesNotExposeScopedLifecycle {
    id container = ZDMOneForAll.defaultContainer;
    XCTAssertTrue([container conformsToProtocol:@protocol(ZDMServiceContainer)]);
    XCTAssertFalse([container isKindOfClass:ZDMContainer.class]);
    XCTAssertFalse([container respondsToSelector:@selector(invalidate)]);
    XCTAssertFalse([container respondsToSelector:@selector(invalidateWithCompletion:)]);
    XCTAssertFalse([container respondsToSelector:@selector(isInvalidated)]);
}

- (void)testSharedContainerApisUseDefaultContainerSemantics {
    id<ZDMServiceContainer> container = ZDMOneForAll.defaultContainer;
    [container registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class factory:nil broadcastPriority:1];
    [container registerService:@protocol(ZDMDCProbe) priority:7002 implementClass:ZDMDCSecondService.class factory:nil broadcastPriority:9];
    XCTAssertNotNil([self probeAt:7001]);
    XCTAssertNotNil([self probeAt:7002]);
    // 类型化广播只投递已创建的实例，并且按广播优先级从高到低；最后返回的是优先级最低者。
    id<ZDMDCProbe> proxy = [container broadcastProxyForProtocol:@protocol(ZDMDCProbe)];
    XCTAssertEqualObjects([proxy marker], @"service:default");
    XCTAssertNotNil([self probeAt:7001]);
    // 通过公共协议移除服务后，旧外观应立即看到同一注册表的结果。
    XCTAssertTrue([container removeService:@protocol(ZDMDCProbe) priority:7001]);
    XCTAssertNil([self probeAt:7001]);
    XCTAssertNotNil([self probeAt:7002]);
}

- (void)testRegisteringNilProtocolIsIgnored {
    Protocol *nilProtocol = nil;
    NSUInteger before = [ZDMOneForAll allRegisterClasses].count;
    [ZDMOneForAll registerService:nilProtocol priority:0 implementClass:ZDMDCService.class];
    XCTAssertEqual([ZDMOneForAll allRegisterClasses].count, before);
}

- (void)testRegisteringSamePriorityTwiceAssertsInDebug {
#if DEBUG
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe)
                         priority:7001
                   implementClass:ZDMDCService.class];
    XCTAssertThrows([ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCSecondService.class]);
    XCTestExpectation *read = [self expectationWithDescription:@"registration lock released"];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        XCTAssertTrue([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCService.class]);
        [read fulfill];
    });
    [self waitForExpectations:@[read] timeout:3];
#else
    // Release 下同优先级的不同实现类会替换旧注册，旧类不再是广播目标。
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class];
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCSecondService.class];
    XCTAssertEqualObjects([ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)], @[@"second"]);
    XCTAssertFalse([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCService.class]);
#endif
}

- (void)testReplacingOneKeyOfMultiProtocolClassKeepsItsOtherRegistration {
#if !DEBUG
    // 实现类同时注册了两个协议；其中一个协议的同优先级被别的类顶替后，旧类仍保留另一个注册。
    ZDMDCService *service = [ZDMDCService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:service weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCOther) priority:7001 implementer:service weakStore:NO];
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCSecondService.class];
    XCTAssertTrue([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCService.class]);
    XCTAssertEqualObjects([[ZDMOneForAll service:@protocol(ZDMDCOther) priority:7001] otherMarker], @"other");
#endif
}

#pragma mark - Manual registration

- (void)testManualRegistrationIgnoresNilInputs {
    Protocol *nilProtocol = nil;
    [ZDMOneForAll manualRegisterService:nilProtocol priority:7001 implementer:[ZDMDCService new] weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:nil weakStore:NO];
    XCTAssertNil([self probeAt:7001]);
}

- (void)testManualRegistrationOfSameKeyReplacesInstance {
    ZDMDCService *first = [ZDMDCService new];
    first.tag = @"first";
    ZDMDCService *second = [ZDMDCService new];
    second.tag = @"second";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:first weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:second weakStore:NO];
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:second");
}

- (void)testManualRegistrationWithDefaultPriorityAndStrongStore {
    ZDMDCService *service = [ZDMDCService new];
    service.tag = @"default-priority";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) implementer:service];
    XCTAssertEqualObjects([[self probeAt:0] marker], @"service:default-priority");
}

- (void)testManualRegistrationOfClassObjectServesClassMethods {
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCBroadcastProtocol) priority:7001 implementer:ZDMDCService.class weakStore:YES];
    id service = [ZDMOneForAll service:@protocol(ZDMDCBroadcastProtocol) priority:7001];
    XCTAssertNotNil(service);
}

- (void)testManualRegistrationAssertsOnConflictingPriorityInDebug {
#if DEBUG
    ZDMDCService *service = [ZDMDCService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:service weakStore:NO];
    // 同一个实现类用另一个优先级注册同一协议。
    XCTAssertThrows([ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7002 implementer:service weakStore:NO]);
    // 另一个实现类占用了相同的优先级。
    XCTAssertThrows([ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:[ZDMDCSecondService new] weakStore:NO]);
    XCTAssertEqualObjects([[self probeAt:7001] marker], @"service:default");
#else
    // Release 下没有断言：同一实现类可以用多个优先级注册；不同实现类占用同一优先级时替换旧注册。
    ZDMDCService *service = [ZDMDCService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:service weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7002 implementer:service weakStore:NO];
    XCTAssertNotNil([self probeAt:7002]);
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7003 implementer:[ZDMDCSecondService new] weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7003 implementer:[ZDMDCCreatedService new] weakStore:NO];
    XCTAssertFalse([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCSecondService.class]);
    XCTAssertTrue([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCCreatedService.class]);
#endif
}

#pragma mark - Removal

- (void)testRemoveServiceVariants {
    Protocol *nilProtocol = nil;
    XCTAssertFalse([ZDMOneForAll removeService:nilProtocol priority:0 autoInitAgain:NO]);
    XCTAssertFalse([ZDMOneForAll removeService:@protocol(ZDMDCProbe) priority:7001 autoInitAgain:NO]);
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class];
    [ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)];
    XCTAssertNotNil([self probeAt:7001]);
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMDCProbe) priority:7001 autoInitAgain:NO]);
    XCTAssertNil([self probeAt:7001]);
    XCTAssertFalse([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCService.class]);
}

- (void)testRemoveServiceWithAutoInitAgainKeepsRegistration {
    ZDMDCService *service = [ZDMDCService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:service weakStore:NO];
    XCTAssertNotNil([self probeAt:7001]);
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMDCProbe) priority:7001 autoInitAgain:YES]);
    // 注册信息仍在，实例仍可获取；类聚合里残留的空 key 集不会让广播崩溃。
    XCTAssertNotNil([self probeAt:7001]);
    XCTAssertNoThrow(([ZDMOneForAll dispatchWithSELAndArgs:@selector(zdmDCSelectorOnly:), @"x"]));
}

#pragma mark - Events

- (void)testEventIdDispatchReachesRegisteredResponders {
    [ZDMOneForAll registerResponder:@protocol(ZDMDCEvents) priority:1 eventId:@"zdmdc.event.a", @"zdmdc.event.b", nil];
    NSArray *results = [ZDMOneForAll dispatchWithEventId:@"zdmdc.event.b" selAndArgs:@selector(handleEvent:), @"b"];
    XCTAssertEqualObjects(results, @[@"handled:b"]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventId:@"zdmdc.event.none" selAndArgs:@selector(handleEvent:), @"x"]), @[]);
    SEL none = NULL;
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventId:@"zdmdc.event.a" selAndArgs:none]), @[]);
}

- (void)testSelectorEventsDispatchByRegisteredSelector {
    [ZDMOneForAll registerResponder:@protocol(ZDMDCEvents) priority:1 selectors:@selector(zdmDCSelectorOnly:), @selector(zdmDCNoResult), nil];
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventSelAndArgs:@selector(zdmDCSelectorOnly:), @"v"]), @[@"selector:v"]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventSelAndArgs:@selector(zdmDCNoResult)]), @[]);
    SEL none = NULL;
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventSelAndArgs:none]), @[]);
}

- (void)testRespondersAreOrderedByPriorityAndDeduplicated {
    ZDMDCSecondService *second = [ZDMDCSecondService new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMDCProbe) priority:7001 implementer:second weakStore:NO];
    // 低优先级先注册、高优先级后注册；相同协议且相同优先级的重复注册只保留一份。
    [ZDMOneForAll registerResponder:@protocol(ZDMDCEvents) priority:1 eventId:@"zdmdc.event.order", nil];
    [ZDMOneForAll registerResponder:@protocol(ZDMDCProbe) priority:9 eventId:@"zdmdc.event.order", nil];
    [ZDMOneForAll registerResponder:@protocol(ZDMDCEvents) priority:1 eventId:@"zdmdc.event.order", nil];
    NSArray *results = [ZDMOneForAll dispatchWithEventId:@"zdmdc.event.order" selAndArgs:@selector(handleEvent:), @"o"];
    // ZDMDCProbe(9) 先于 ZDMDCEvents(1)，且事件服务没有被重复调用。
    XCTAssertEqualObjects(results, (@[@"second:o", @"handled:o"]));
}

- (void)testRespondersWithoutServiceAreSkipped {
    // Lazy 服务不自动创建，没有实例时响应者被跳过。
    [ZDMOneForAll registerResponder:@protocol(ZDMDCLazyProtocol) priority:1 eventId:@"zdmdc.event.orphan", nil];
    [ZDMOneForAll registerResponder:@protocol(ZDMDCLazyProtocol) priority:1 selectors:@selector(lazyMarker), nil];
    Protocol *nilProtocol = nil;
    [ZDMOneForAll registerResponder:nilProtocol priority:1 eventId:@"zdmdc.event.nil", nil];
    [ZDMOneForAll registerResponder:nilProtocol priority:1 selectors:@selector(zdmDCNoResult), nil];
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventId:@"zdmdc.event.orphan" selAndArgs:@selector(lazyMarker)]), @[]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventSelAndArgs:@selector(lazyMarker)]), @[]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithEventId:@"zdmdc.event.nil" selAndArgs:@selector(handleEvent:), @"x"]), @[]);
}

#pragma mark - Dispatch

- (void)testDispatchWithProtocolCreatesMissingInstancesInPriorityOrder {
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7001 implementClass:ZDMDCService.class];
    [ZDMOneForAll registerService:@protocol(ZDMDCProbe) priority:7002 implementClass:ZDMDCSecondService.class];
    XCTAssertEqual(ZDMDCCreations, 0);
    NSArray *results = [ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)];
    XCTAssertEqualObjects(results, (@[@"second", @"service:default"]));
    XCTAssertEqual(ZDMDCCreations, 1);
    // 已存在的实例直接复用。
    [ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCProbe) selAndArgs:@selector(marker)];
    XCTAssertEqual(ZDMDCCreations, 1);
}

- (void)testDispatchWithProtocolDropsNilResultsAndInvalidInput {
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCEvents) selAndArgs:@selector(zdmDCNoResult)]), @[]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCOther) selAndArgs:@selector(otherMarker)]), @[]);
    Protocol *nilProtocol = nil;
    SEL none = NULL;
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithProtocol:nilProtocol selAndArgs:@selector(marker)]), @[]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithProtocol:@protocol(ZDMDCEvents) selAndArgs:none]), @[]);
}

- (void)testDispatchWithSelectorReachesEveryImplementer {
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithSELAndArgs:@selector(zdmDCSelectorOnly:), @"all"]), @[@"selector:all"]);
    SEL none = NULL;
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithSELAndArgs:none]), @[]);
}

- (void)testDispatchWithSelectorSkipsLazyServicesAndHandlesClassObjects {
    // Mach-O 登记的 Lazy 服务 autoInit 为 NO，不会因为广播被创建。
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithSELAndArgs:@selector(lazyMarker)]), @[]);
    XCTAssertNil([ZDMOneForAll serviceWithName:NSStringFromProtocol(@protocol(ZDMDCLazyProtocol)) priority:0 onlyFromCache:YES]);
    // 类方法服务按类方法调用（Hybrid 无论是否已有实例都会响应）。
    NSArray *classResults = [[ZDMOneForAll dispatchWithSELAndArgs:@selector(classMarker)] sortedArrayUsingSelector:@selector(compare:)];
    XCTAssertEqualObjects(classResults, (@[@"class-marker", @"hybrid-class"]));
    // 缓存里只有类对象、而选择子是实例方法时，转而以类为目标，没有实例可调用，结果为空。
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithSELAndArgs:@selector(zdmDCInstanceOnly)]), @[]);
}

- (void)testDispatchWithSelectorCreatesAutoInitServiceOnFirstUse {
    NSString *name = NSStringFromProtocol(@protocol(ZDMDCUntouchedProtocol));
    XCTAssertNil([ZDMOneForAll serviceWithName:name priority:0 onlyFromCache:YES]);
    XCTAssertEqualObjects(([ZDMOneForAll dispatchWithSELAndArgs:@selector(zdmDCUntouched)]), @[@"untouched"]);
    XCTAssertNotNil([ZDMOneForAll serviceWithName:name priority:0 onlyFromCache:YES]);
}

- (void)testFixCallbackAfterRegistrationIsGoneFailsSafely {
    id service = nil;
    @autoreleasepool {
        // 临时对象限定在池内，注册记录移除后才会真正释放。
        [ZDMOneForAll manualRegisterService:@protocol(ZDMDCHolderProtocol) priority:7001 implementer:ZDMDCHolderService.class weakStore:NO];
        service = [ZDMOneForAll service:@protocol(ZDMDCHolderProtocol) priority:7001];
        XCTAssertEqualObjects([service holderClassMarker], @"holder-class");
        XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMDCHolderProtocol) priority:7001 autoInitAgain:NO]);
    }
    // 修复回调只弱引用注册记录，记录释放后无法再创建实例，调用安全返回空。
    XCTAssertNil([service holderInstanceMarker]);
}

#pragma mark - Mach-O registration

- (void)testTypedBroadcastUsesMachORegistrationOrder {
    // 同一编译单元先注册 ClassService，后注册 HybridService；返回最后一个响应者的值。
    [ZDMOneForAll allRegisterClasses];
    id proxy = [ZDMOneForAll.defaultContainer broadcastProxyForProtocol:@protocol(ZDMDCClassProtocol)];
    XCTAssertEqualObjects([proxy classMarker], @"hybrid-class");
}

- (void)testMachOClassMethodServiceReturnsTheClass {
    id service = [ZDMOneForAll service:@protocol(ZDMDCClassProtocol) priority:0];
    XCTAssertNotNil(service);
    XCTAssertEqualObjects([service classMarker], @"class-marker");
    XCTAssertTrue([[ZDMOneForAll allRegisterClasses] containsObject:ZDMDCClassService.class]);
}

- (void)testHybridClassServiceCreatesInstanceWhenInstanceMethodIsCalled {
    id service = [ZDMOneForAll service:@protocol(ZDMDCHybridProtocol) priority:0];
    XCTAssertEqualObjects([service classMarker], @"hybrid-class");
    // 协议里同时有实例方法：代理触发修复回调，改为创建并缓存实例。
    XCTAssertEqualObjects([service instanceMarker], @"hybrid-instance");
    id next = [ZDMOneForAll service:@protocol(ZDMDCHybridProtocol) priority:0];
    XCTAssertEqualObjects([next instanceMarker], @"hybrid-instance");
}

- (void)testMachOLazyServiceIsNotCreatedUntilRegisteredManually {
    NSString *name = NSStringFromProtocol(@protocol(ZDMDCLazyProtocol));
    XCTAssertNil([ZDMOneForAll serviceWithName:name priority:0]);
    XCTAssertNil([ZDMOneForAll serviceWithName:name priority:0 onlyFromCache:YES]);
}

#pragma mark - App broadcast proxy

- (void)testAppProxyCreatesLazyInstanceForRegisteredClass {
    id<ZDMDCBroadcastProtocol> proxy = (id<ZDMDCBroadcastProtocol>)ZDMOneForAll.shareInstance.proxy;
    XCTAssertTrue([(id)proxy respondsToSelector:@selector(zdmDCBroadcastPing:)]);
    NSString *name = NSStringFromProtocol(@protocol(ZDMDCBroadcastProtocol));
    // 代理以类为目标：先在默认容器内按需创建实例，再转发调用。
    [proxy zdmDCBroadcastPing:@"x"];
    XCTAssertNotNil([ZDMOneForAll serviceWithName:name priority:0 onlyFromCache:YES]);
    XCTAssertEqualObjects([[ZDMOneForAll serviceWithName:name priority:0] zdmDCBroadcastPing:@"y"], @"pong:y");
}

- (void)testProxyPropertyCanBeReplacedAndRestored {
    ZDMBroadcastProxy *original = ZDMOneForAll.shareInstance.proxy;
    XCTAssertNotNil(original);
    XCTAssertEqual(ZDMOneForAll.shareInstance.proxy, original);
    ZDMBroadcastProxy *replacement = [ZDMBroadcastProxy alloc];
    ZDMOneForAll.shareInstance.proxy = replacement;
    XCTAssertEqual(ZDMOneForAll.shareInstance.proxy, replacement);
    ZDMOneForAll.shareInstance.proxy = original;
    XCTAssertEqual(ZDMOneForAll.shareInstance.proxy, original);
}

#pragma mark - Support types

- (void)testEventResponderEqualityIsBasedOnServiceName {
    Class responderClass = NSClassFromString(@"ZDMEventResponder");
    XCTAssertNotNil(responderClass);
    id a = [responderClass new];
    id b = [responderClass new];
    [a setValue:@"ServiceA" forKey:@"serviceName"];
    [b setValue:@"ServiceA" forKey:@"serviceName"];
    XCTAssertTrue([a isEqual:b]);
    XCTAssertEqual([a hash], [b hash]);
    [b setValue:@"ServiceB" forKey:@"serviceName"];
    XCTAssertFalse([a isEqual:b]);
    XCTAssertFalse([a isEqual:@"not a responder"]);
    XCTAssertFalse([a isEqual:nil]);
}

- (void)testMachOLaterRegistrationReplacesEarlierOneInRelease {
#if !DEBUG
    NSOrderedSet<Class> *classes = [ZDMOneForAll allRegisterClasses];
    XCTAssertTrue([classes containsObject:NSClassFromString(@"ZDMDCReplaceSecond")]);
    XCTAssertFalse([classes containsObject:NSClassFromString(@"ZDMDCReplaceFirst")]);
#endif
}

- (void)testOnDeallocIgnoresNilBlock {
    NSObject *object = [NSObject new];
    XCTAssertNoThrow([object zdm_onDealloc:nil]);
}

@end
