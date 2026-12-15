//
//  ZDMProxy.m
//  ZDMediator
//
//  Created by Zero_D_Saber on 2024/1/7.
//

#import "ZDMProxy.h"
#import <objc/runtime.h>
#import "ZDMConst.h"
#import "ZDMContainer+Private.h"
#import "ZDMBroadcastProxy+Private.h"

@interface ZDMProxy ()
@property (nonatomic, copy, nullable) ZDMFixCallback callback;
@end

@implementation ZDMProxy {
    __weak ZDMContainer *_container;
    Protocol *_interfaceProtocol;
    // 弱引用变成 nil 时仍需区分“作用域已析构”和“从未绑定作用域的 App 代理”。
    BOOL _scoped;
}

@synthesize target = _target;

- (void)dealloc {
    _target = nil;
    _callback = nil;
}

- (instancetype)initWithTarget:(id)target {
    _target = target;
    return self;
}

- (instancetype)initWithTarget:(id)target container:(ZDMContainer *)container protocol:(Protocol *)protocol {
    if (self = [self initWithTarget:target]) {
        _container = container;
        _interfaceProtocol = protocol;
        _scoped = YES;
    }
    return self;
}

- (id)target {
    // 目标可能由业务方继续持有。容器开始失效或已析构时，旧代理不能再访问它。
    if (_scoped && ![_container zdm_acceptsProxyCalls]) {
        return nil;
    }
    return _target;
}

+ (instancetype)proxyWithTarget:(id)target {
    return [[ZDMProxy alloc] initWithTarget:target];
}

#pragma mark - Fix

- (void)fixmeWithCallback:(ZDMFixCallback)callback {
    _callback = callback;
}

#pragma mark - Forward Message

- (id)forwardingTargetForSelector:(SEL)selector {
    id target = self.target;
    if (!target || !selector) {
        return nil;
    }
    
    // 如果不是实例方法则尝试调用类方法，都不成功则返回nil
    if ([target respondsToSelector:selector]) {
        return target;
    } else if ([[target class] respondsToSelector:selector]) {
        return [target class];
    } else if (
        object_isClass(target)
        && [(Class)target instancesRespondToSelector:selector]
    ) {
#if DEBUG
        NSLog(@"❌ >>>>> %@ 遵守的协议中不全是类方法，请您修改注册设置。SEL：%@", NSStringFromClass([target class]), NSStringFromSelector(selector));
#if ENABLE_ASSERT
        NSAssert2(NO, @"❌ >>>>> %@ 遵守的协议中不全是类方法，请您修改注册设置。SEL：%@", NSStringFromClass([target class]), NSStringFromSelector(selector));
#endif
#endif
        // 容错处理
        if (self.callback) {
            id newTarget = self.callback();
            if ([newTarget respondsToSelector:selector]) {
                return newTarget;
            }
        }
    }
    
#if ZDM_EXCEPTION_NTF
    [NSNotificationCenter.defaultCenter postNotificationName:ZDMUnrecognizedMethodNotification object:nil userInfo:@{
        @"class": [NSString stringWithUTF8String:object_getClassName(target)],
        @"selector": NSStringFromSelector(selector) ?: @"",
        @"source": @"ZDMProxy",
    }];
#endif
    
#if DEBUG
    NSLog(@"❌ >>>>> target: %@ don't recognized selector：%@", target, NSStringFromSelector(selector));
#if ENABLE_ASSERT
    NSAssert2(NO, @"❌ >>>>> target: %@ don't recognized selector：%@", target, NSStringFromSelector(selector));
#endif
#endif
    
    return nil;
}

/// 转发到这一步一般都是由于`forwardingTargetForSelector:`返回nil
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    NSMethodSignature *signature = nil;
    if (sel) {
        signature = [self.target methodSignatureForSelector:sel];
        if (!signature && _interfaceProtocol) {
            // 失效后不能再向目标询问签名；结构体等返回值必须按协议声明的实际长度清零。
            signature = ZDMProtocolSignature(_interfaceProtocol, sel);
        }
    }
    if (!signature) {
        signature = [NSObject instanceMethodSignatureForSelector:@selector(init)];
    }
    return signature;
}

/// 转发消息,一般只有在出现`doesNotRecognizeSelector:`情况时才会执行到这个方法,此时直接返回nil
- (void)forwardInvocation:(NSInvocation *)invocation {
    NSUInteger returnLength = invocation.methodSignature.methodReturnLength;
    if (returnLength == 0) {
        return;
    }
    
    void *buffer = calloc(1, returnLength);
    [invocation setReturnValue:buffer];
    free(buffer);
}

#pragma mark - NSObject Protocol

- (BOOL)isEqual:(id)object {
    id realObj = object;
    if (object_getClass(object) == ZDMProxy.class) {
        realObj = [(ZDMProxy *)object target];
    }
    return [self.target isEqual:realObj];
}

- (NSUInteger)hash {
    return [self.target hash];
}

- (BOOL)respondsToSelector:(SEL)aSelector {
    return [self.target respondsToSelector:aSelector];
}

- (BOOL)conformsToProtocol:(Protocol *)aProtocol {
    return [self.target conformsToProtocol:aProtocol];
}

- (Class)superclass {
    return [self.target superclass];
}

- (Class)class {
    return [self.target class];
}

- (BOOL)isKindOfClass:(Class)aClass {
    return [self.target isKindOfClass:aClass];
}

- (BOOL)isMemberOfClass:(Class)aClass {
    return [self.target isMemberOfClass:aClass];
}

- (BOOL)isProxy {
    return YES;
}

- (NSString *)description {
    return [self.target description];
}

- (NSString *)debugDescription {
    return [self.target debugDescription];
}

@end
