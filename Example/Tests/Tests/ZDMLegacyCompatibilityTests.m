#import <XCTest/XCTest.h>
#import <ZDMediator/ZDMediator.h>
#import <ZDMediator/ZDMProxy.h>

// 使用独立协议隔离全局注册，固定重构前已有的 App 调用语义。
@protocol ZDMLegacyProbe <ZDMCommonProtocol>

- (NSString *)marker;

@end

@protocol ZDMLegacyAlias <ZDMCommonProtocol>

- (NSString *)marker;

@end

@protocol ZDMLegacyClassProbe <NSObject>

+ (NSString *)classMarker;

@end

@interface ZDMLegacyObject : NSObject <ZDMLegacyProbe, ZDMLegacyAlias>

@property (nonatomic, copy) NSString *value;

@end

@implementation ZDMLegacyObject

- (NSString *)marker {
    return self.value;
}

@end

@interface ZDMLegacyClassObject : NSObject <ZDMLegacyClassProbe>

@end

@implementation ZDMLegacyClassObject

+ (NSString *)classMarker {
    return @"class";
}

@end

@interface ZDMLegacyCompatibilityTests : XCTestCase

@end

@implementation ZDMLegacyCompatibilityTests

- (void)tearDown {
    // 每个用例清理自己的协议，不重置其他测试使用的全局服务。
    [ZDMOneForAll removeService:@protocol(ZDMLegacyProbe) priority:42 autoInitAgain:NO];
    [ZDMOneForAll removeService:@protocol(ZDMLegacyAlias) priority:42 autoInitAgain:NO];
    [ZDMOneForAll removeService:@protocol(ZDMLegacyClassProbe) priority:0 autoInitAgain:NO];
    [super tearDown];
}

- (void)testLegacyContextAndProxyRoundTrip {
    ZDMContext *originalContext = ZDMOneForAll.shareInstance.context;
    ZDMBroadcastProxy *originalProxy = ZDMOneForAll.shareInstance.proxy;
    ZDMContext *context = [ZDMContext new];
    ZDMBroadcastProxy *proxy = [ZDMBroadcastProxy alloc];
    ZDMOneForAll.shareInstance.context = context;
    ZDMOneForAll.shareInstance.proxy = proxy;
    XCTAssertEqual(ZDMOneForAll.shareInstance.context, context);
    XCTAssertEqual(ZDMOneForAll.shareInstance.proxy, proxy);
    ZDMOneForAll.shareInstance.context = originalContext;
    ZDMOneForAll.shareInstance.proxy = originalProxy;
}

- (void)testLegacyClassServiceAndPriorityFallback {
    ZDMLegacyObject *object = ({
        ZDMLegacyObject *value = [ZDMLegacyObject new];
        value.value = @"shared";
        value;
    });
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyProbe) priority:42 implementer:object weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyAlias) priority:42 implementer:object weakStore:NO];
    id<ZDMLegacyProbe> service = [ZDMOneForAll service:@protocol(ZDMLegacyProbe) priority:0];
    XCTAssertEqualObjects(service.marker, @"shared");
    XCTAssertEqual(((ZDMProxy *)service).target, object);
    XCTAssertEqual(((ZDMProxy *)[ZDMOneForAll service:@protocol(ZDMLegacyAlias) priority:42]).target, object);
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyClassProbe) implementer:ZDMLegacyClassObject.class];
    XCTAssertEqualObjects([(id<ZDMLegacyClassProbe>)ZDMGetService(ZDMLegacyClassProbe) classMarker], @"class");
}

- (void)testLegacyCustomTargetsAndReturnValue {
    ZDMLegacyObject *first = [ZDMLegacyObject new];
    first.value = @"first";
    ZDMLegacyObject *last = [ZDMLegacyObject new];
    last.value = @"last";
    ZDMBroadcastProxy *proxy = [ZDMBroadcastProxy alloc];
    [proxy replaceTargetSet:@[first, last]];
    XCTAssertEqualObjects([(id<ZDMLegacyProbe>)proxy marker], @"last");
}

- (void)testLegacyAutoInitAgainCompatibility {
    ZDMLegacyObject *object = [ZDMLegacyObject new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyProbe) priority:42 implementer:object weakStore:NO];
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMLegacyProbe) priority:42 autoInitAgain:YES]);
    // 原 YES 分支保留已有类缓存，不能在容器提取时误改为立即销毁重建。
    id cached = [ZDMOneForAll serviceWithName:NSStringFromProtocol(@protocol(ZDMLegacyProbe)) priority:42 onlyFromCache:YES];
    XCTAssertEqual(((ZDMProxy *)cached).target, object);
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMLegacyProbe) priority:42 autoInitAgain:NO]);
    XCTAssertNil([ZDMOneForAll service:@protocol(ZDMLegacyProbe) priority:42]);
}

- (void)testDefaultContainerDoesNotLeakIntoScopedContainer {
    // 使用相同协议与实现类，验证默认作用域和显式作用域的实例互不覆盖。
    ZDMLegacyObject *appObject = [ZDMLegacyObject new];
    appObject.value = @"app";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyProbe) priority:42 implementer:appObject weakStore:NO];
    ZDMContainer *scope = [[ZDMContainer alloc] initWithContext:nil];
    [scope registerService:@protocol(ZDMLegacyProbe)
                  priority:42
            implementClass:ZDMLegacyObject.class
                   factory:^id(ZDMContainer *owner, ZDMContext *context) {
                       ZDMLegacyObject *value = [ZDMLegacyObject new];
                       value.value = @"scope";
                       return value;
                   }
         broadcastPriority:0];
    XCTAssertEqualObjects([(id<ZDMLegacyProbe>)[scope service:@protocol(ZDMLegacyProbe) priority:42] marker], @"scope");
    XCTAssertEqualObjects([(id<ZDMLegacyProbe>)[ZDMOneForAll service:@protocol(ZDMLegacyProbe) priority:42] marker], @"app");
    [scope invalidate];
}

- (void)testInvalidatingScopedContainerLeavesLegacyServicesAlive {
    ZDMLegacyObject *appObject = [ZDMLegacyObject new];
    appObject.value = @"survives";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMLegacyProbe) priority:42 implementer:appObject weakStore:NO];
    ZDMContainer *scope = [[ZDMContainer alloc] initWithContext:nil];
    [scope invalidate];
    XCTAssertEqualObjects([(id<ZDMLegacyProbe>)[ZDMOneForAll service:@protocol(ZDMLegacyProbe) priority:42] marker], @"survives");
}

@end
