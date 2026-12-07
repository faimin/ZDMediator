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

@end
