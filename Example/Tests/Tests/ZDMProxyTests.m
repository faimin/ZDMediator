#import <XCTest/XCTest.h>
#import <ZDMediator/ZDMediator.h>
#import <ZDMediator/ZDMProxy.h>

// 代理在转发失败时必须返回零值而不是崩溃，这里逐条固定它的转发策略。
@interface ZDMProxyTarget : NSObject

- (NSString *)name;
- (BOOL)flag;
- (NSInteger)number;
- (CGRect)rect;
+ (NSString *)kindName;

@end

@implementation ZDMProxyTarget

- (NSString *)name {
    return @"instance-name";
}

- (BOOL)flag {
    return YES;
}

- (NSInteger)number {
    return 42;
}

- (CGRect)rect {
    return CGRectMake(1, 2, 3, 4);
}

+ (NSString *)kindName {
    return @"class-kind";
}

@end

// 自己声明方法签名但并不真正响应该方法，用来覆盖“无返回值也要安全结束”的路径。
@interface ZDMProxyGhostTarget : NSObject

@end

@implementation ZDMProxyGhostTarget

- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    if (selector == NSSelectorFromString(@"ghostVoid")) {
        return [NSMethodSignature signatureWithObjCTypes:"v@:"];
    }
    return [super methodSignatureForSelector:selector];
}

@end

@interface ZDMProxyTests : XCTestCase

@end

@implementation ZDMProxyTests

- (id)proxyFor:(id)target {
    return [ZDMProxy proxyWithTarget:target];
}

- (void)testInstanceSelectorsAreForwardedToTarget {
    // 代理只弱引用目标，测试必须自己持有目标对象。
    ZDMProxyTarget *target = [ZDMProxyTarget new];
    id proxy = [self proxyFor:target];
    XCTAssertEqualObjects([proxy name], @"instance-name");
    XCTAssertTrue([proxy flag]);
    XCTAssertEqual([proxy number], 42);
    XCTAssertTrue(CGRectEqualToRect([proxy rect], CGRectMake(1, 2, 3, 4)));
}

- (void)testClassSelectorFallsBackToTargetClass {
    ZDMProxyTarget *target = [ZDMProxyTarget new];
    id proxy = [self proxyFor:target];
    XCTAssertEqualObjects([proxy kindName], @"class-kind");
}

- (void)testNilTargetAndUnknownSelectorsReturnZeroValues {
    id empty = [self proxyFor:nil];
    XCTAssertNil([empty name]);
    XCTAssertFalse([empty flag]);
    XCTAssertEqual([empty number], 0);
    XCTAssertTrue(CGRectEqualToRect([empty rect], CGRectZero));

    ZDMProxyTarget *target = [ZDMProxyTarget new];
    id proxy = [self proxyFor:target];
    SEL unknown = NSSelectorFromString(@"zdm_neverImplemented");
    XCTAssertNil([proxy performSelector:unknown]);
}

- (void)testVoidSignatureWithoutImplementationEndsSafely {
    ZDMProxyGhostTarget *target = [ZDMProxyGhostTarget new];
    id proxy = [self proxyFor:target];
    SEL ghost = NSSelectorFromString(@"ghostVoid");
    XCTAssertNoThrow([proxy performSelector:ghost]);
}

- (void)testInstanceSelectorOnClassTargetUsesFixCallback {
    ZDMProxy *proxy = [ZDMProxy proxyWithTarget:ZDMProxyTarget.class];
    // 类目标没有注册修复回调时，实例方法无法响应。
    XCTAssertNil([(id)proxy name]);
    __block NSInteger callbacks = 0;
    ZDMProxyTarget *repaired = [ZDMProxyTarget new];
    [proxy fixmeWithCallback:^id {
        callbacks++;
        return repaired;
    }];
    XCTAssertEqualObjects([(id)proxy name], @"instance-name");
    XCTAssertEqual(callbacks, 1);
    // 修复结果仍不响应该方法时，回退为零值。
    [proxy fixmeWithCallback:^id {
        return [NSObject new];
    }];
    XCTAssertNil([(id)proxy name]);
    [proxy fixmeWithCallback:^id {
        return nil;
    }];
    XCTAssertNil([(id)proxy name]);
    // 类方法仍直接响应，不会触发修复。
    callbacks = 0;
    [proxy fixmeWithCallback:^id {
        callbacks++;
        return nil;
    }];
    XCTAssertEqualObjects([(id)proxy kindName], @"class-kind");
    XCTAssertEqual(callbacks, 0);
}

- (void)testNSObjectProtocolIsDelegatedToTarget {
    ZDMProxyTarget *target = [ZDMProxyTarget new];
    ZDMProxy *proxy = [ZDMProxy proxyWithTarget:target];
    XCTAssertEqual(proxy.target, target);
    XCTAssertTrue([proxy isEqual:target]);
    XCTAssertTrue([proxy isEqual:[ZDMProxy proxyWithTarget:target]]);
    XCTAssertFalse([proxy isEqual:[ZDMProxyTarget new]]);
    XCTAssertEqual(proxy.hash, target.hash);
    XCTAssertTrue([proxy respondsToSelector:@selector(name)]);
    XCTAssertFalse([proxy respondsToSelector:NSSelectorFromString(@"zdm_neverImplemented")]);
    XCTAssertTrue([proxy conformsToProtocol:@protocol(NSObject)]);
    XCTAssertFalse([proxy conformsToProtocol:@protocol(NSCoding)]);
    XCTAssertEqual([proxy class], ZDMProxyTarget.class);
    XCTAssertEqual([proxy superclass], NSObject.class);
    XCTAssertTrue([proxy isKindOfClass:NSObject.class]);
    XCTAssertTrue([proxy isMemberOfClass:ZDMProxyTarget.class]);
    XCTAssertFalse([proxy isMemberOfClass:NSObject.class]);
    XCTAssertTrue([proxy isProxy]);
    XCTAssertEqualObjects(proxy.description, target.description);
    XCTAssertEqualObjects(proxy.debugDescription, target.debugDescription);
}

@end
