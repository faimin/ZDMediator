#import <XCTest/XCTest.h>
#import <ZDMediator/ZDMediator.h>
#import <ZDMediator/ZDMProxy.h>

// 使用独立协议隔离全局注册，固定重构前已有的 App 调用语义。
@protocol ZDMAppProbe <ZDMCommonProtocol>

- (NSString *)marker;

@end

@protocol ZDMAppAlias <ZDMCommonProtocol>

- (NSString *)marker;

@end

@protocol ZDMAppClassProbe <NSObject>

+ (NSString *)classMarker;

@end

@interface ZDMAppObject : NSObject <ZDMAppProbe, ZDMAppAlias>

@property (nonatomic, copy) NSString *value;

@end

@implementation ZDMAppObject

- (NSString *)marker {
    return self.value;
}

@end

@interface ZDMAppClassObject : NSObject <ZDMAppClassProbe>

@end

@implementation ZDMAppClassObject

+ (NSString *)classMarker {
    return @"class";
}

@end

@interface ZDMAppCompatibilityTests : XCTestCase

@end

@implementation ZDMAppCompatibilityTests

- (void)tearDown {
    // 每个用例清理自己的协议，不重置其他测试使用的全局服务。
    [ZDMOneForAll removeService:@protocol(ZDMAppProbe) priority:42 autoInitAgain:NO];
    [ZDMOneForAll removeService:@protocol(ZDMAppAlias) priority:42 autoInitAgain:NO];
    [ZDMOneForAll removeService:@protocol(ZDMAppClassProbe) priority:0 autoInitAgain:NO];
    [super tearDown];
}

- (void)testAppContextAndProxyRoundTrip {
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

- (void)testAppClassServiceAndPriorityFallback {
    ZDMAppObject *object = ({
        ZDMAppObject *value = [ZDMAppObject new];
        value.value = @"shared";
        value;
    });
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppProbe) priority:42 implementer:object weakStore:NO];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppAlias) priority:42 implementer:object weakStore:NO];
    id<ZDMAppProbe> service = [ZDMOneForAll service:@protocol(ZDMAppProbe) priority:0];
    XCTAssertEqualObjects(service.marker, @"shared");
    XCTAssertEqual(((ZDMProxy *)service).target, object);
    XCTAssertEqual(((ZDMProxy *)[ZDMOneForAll service:@protocol(ZDMAppAlias) priority:42]).target, object);
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppClassProbe) implementer:ZDMAppClassObject.class];
    XCTAssertEqualObjects([(id<ZDMAppClassProbe>)ZDMGetService(ZDMAppClassProbe) classMarker], @"class");
}

- (void)testAppCustomTargetsAndReturnValue {
    ZDMAppObject *first = [ZDMAppObject new];
    first.value = @"first";
    ZDMAppObject *last = [ZDMAppObject new];
    last.value = @"last";
    ZDMBroadcastProxy *proxy = [ZDMBroadcastProxy alloc];
    [proxy replaceTargetSet:@[first, last]];
    XCTAssertEqualObjects([(id<ZDMAppProbe>)proxy marker], @"last");
}

- (void)testAppAutoInitAgainCompatibility {
    ZDMAppObject *object = [ZDMAppObject new];
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppProbe) priority:42 implementer:object weakStore:NO];
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMAppProbe) priority:42 autoInitAgain:YES]);
    // 原 YES 分支保留已有类缓存，不能在容器提取时误改为立即销毁重建。
    id cached = [ZDMOneForAll serviceWithName:NSStringFromProtocol(@protocol(ZDMAppProbe)) priority:42 onlyFromCache:YES];
    XCTAssertEqual(((ZDMProxy *)cached).target, object);
    XCTAssertTrue([ZDMOneForAll removeService:@protocol(ZDMAppProbe) priority:42 autoInitAgain:NO]);
    XCTAssertNil([ZDMOneForAll service:@protocol(ZDMAppProbe) priority:42]);
}

- (void)testDefaultContainerDoesNotLeakIntoScopedContainer {
    // 使用相同协议与实现类，验证默认作用域和显式作用域的实例互不覆盖。
    ZDMAppObject *appObject = [ZDMAppObject new];
    appObject.value = @"app";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppProbe) priority:42 implementer:appObject weakStore:NO];
    ZDMContainer *scope = [[ZDMContainer alloc] initWithContext:nil];
    [scope registerService:@protocol(ZDMAppProbe)
                  priority:42
            implementClass:ZDMAppObject.class
                   factory:^id(id<ZDMServiceContainer> owner, ZDMContext *context) {
                       ZDMAppObject *value = [ZDMAppObject new];
                       value.value = @"scope";
                       return value;
                   }
         broadcastPriority:0];
    XCTAssertEqualObjects([(id<ZDMAppProbe>)[scope service:@protocol(ZDMAppProbe) priority:42] marker], @"scope");
    XCTAssertEqualObjects([(id<ZDMAppProbe>)[ZDMOneForAll service:@protocol(ZDMAppProbe) priority:42] marker], @"app");
    [scope invalidate];
}

- (void)testInvalidatingScopedContainerLeavesAppServicesAlive {
    ZDMAppObject *appObject = [ZDMAppObject new];
    appObject.value = @"survives";
    [ZDMOneForAll manualRegisterService:@protocol(ZDMAppProbe) priority:42 implementer:appObject weakStore:NO];
    ZDMContainer *scope = [[ZDMContainer alloc] initWithContext:nil];
    [scope invalidate];
    XCTAssertEqualObjects([(id<ZDMAppProbe>)[ZDMOneForAll service:@protocol(ZDMAppProbe) priority:42] marker], @"survives");
}

@end
