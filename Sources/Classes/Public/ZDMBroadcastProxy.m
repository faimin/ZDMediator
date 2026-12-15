//
//  ZDMBroadcastProxy.m
//  ZDMediator
//
//  Created by Zero.D.Saber on 2024/9/4.
//

#import "ZDMBroadcastProxy.h"
#import <objc/runtime.h>
#import "ZDMOneForAll+Private.h"
#import "ZDMServiceBox.h"
#import "ZDMContainer+Private.h"
#import "ZDMBroadcastProxy+Private.h"

// 递归读取可选/必选的实例方法和类方法，空容器也能保持完整参数与返回类型。
NSMethodSignature *ZDMProtocolSignature(Protocol *protocol, SEL selector) {
    for (NSNumber *instance in @[@YES, @NO]) {
        for (NSNumber *required in @[@YES, @NO]) {
            struct objc_method_description method = protocol_getMethodDescription(protocol, selector, required.boolValue, instance.boolValue);
            if (method.types) {
                return [NSMethodSignature signatureWithObjCTypes:method.types];
            }
        }
    }
    unsigned int count = 0;
    Protocol *__unsafe_unretained *parents = protocol_copyProtocolList(protocol, &count);
    NSMethodSignature *signature = nil;
    for (unsigned int i = 0; i < count && !signature; i++) {
        signature = ZDMProtocolSignature(parents[i], selector);
    }
    free(parents);
    return signature;
}

// SEL 不包含参数和返回类型。跨协议广播时，即使两个类型等长也可能使用不同的寄存器传参。
static BOOL zdm_signaturesMatch(NSMethodSignature *expected, NSMethodSignature *actual) {
    if (!expected || !actual || expected.numberOfArguments != actual.numberOfArguments ||
        strcmp(expected.methodReturnType, actual.methodReturnType) != 0) {
        return NO;
    }
    // 前两个隐式参数为 self 和 _cmd，只比较业务参数。
    for (NSUInteger i = 2; i < expected.numberOfArguments; i++) {
        if (strcmp([expected getArgumentTypeAtIndex:i], [actual getArgumentTypeAtIndex:i]) != 0) {
            return NO;
        }
    }
    return YES;
}

/// 类型化广播只使用快照中的现有目标，不为类对象创建实例。查询能力与实际投递共用同一判断。
static id zdm_typedReceiver(id object, SEL selector, NSMethodSignature *signature) {
    if ([object respondsToSelector:selector] && zdm_signaturesMatch(signature, [object methodSignatureForSelector:selector])) {
        return object;
    }
    if (!object_isClass(object)) {
        Class cls = [object class];
        if ([cls respondsToSelector:selector] && zdm_signaturesMatch(signature, [cls methodSignatureForSelector:selector])) {
            return cls;
        }
    }
    return nil;
}

@interface ZDMBroadcastProxy ()

@property (atomic, strong) id<NSFastEnumeration> targetSet;
@property (nonatomic, weak) ZDMContainer *container;
@property (nonatomic, strong) Protocol *interfaceProtocol;
@property (nonatomic, assign) BOOL containerTargets;

@end

@implementation ZDMBroadcastProxy

- (instancetype)initWithContainer:(ZDMContainer *)container protocol:(Protocol *)protocol {
    // NSProxy 的初始化仅配置本实例；不强持有容器或长期保存模块快照。
    _container = container;
    _interfaceProtocol = protocol;
    _containerTargets = protocol != nil;
    return self;
}

- (id<NSFastEnumeration>)zdm_targets {
    return self.containerTargets ? [self.container zdm_initializedTargets] : self.targetSet;
}

- (void)dealloc {
    _targetSet = nil;
    NSLog(@"%s", __PRETTY_FUNCTION__);
}

- (void)replaceTargetSet:(id<NSFastEnumeration>)targetSet {
    // 自定义集合仅属于旧 App 代理；类型化作用域不能接收或保留外部目标。
    if (self.interfaceProtocol) {
        return;
    }
    self.targetSet = targetSet;
    self.containerTargets = NO; // 保留旧代理手动指定目标集合的行为。
}

- (BOOL)isProxy {
    return YES;
}

#pragma mark - forward

- (BOOL)conformsToProtocol:(Protocol *)aProtocol {
    if (self.interfaceProtocol && protocol_conformsToProtocol(self.interfaceProtocol, aProtocol)) {
        return YES;
    }
    for (id obj in [self zdm_targets]) {
        if ([obj conformsToProtocol:aProtocol]) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)respondsToSelector:(SEL)aSelector {
    if (self.interfaceProtocol) {
        NSMethodSignature *signature = ZDMProtocolSignature(self.interfaceProtocol, aSelector);
        if (!signature) {
            return NO;
        }
        for (id object in [self zdm_targets]) {
            if (zdm_typedReceiver(object, aSelector, signature)) {
                return YES;
            }
        }
        return NO;
    }
    for (id obj in [self zdm_targets]) {
        if ([obj respondsToSelector:aSelector]) {
            return YES;
        } else if (object_isClass(obj) && [(Class)obj instancesRespondToSelector:aSelector]) {
            return YES;
        }
    }
    return NO;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    if (self.interfaceProtocol) {
        return ZDMProtocolSignature(self.interfaceProtocol, sel);
    }
    NSMethodSignature *signature = nil;
    for (id obj in [self zdm_targets]) {
        signature = [obj methodSignatureForSelector:sel];
        if (!signature) {
            // class, but SEL is instance selector
            if (object_isClass(obj)) {
                signature = [(Class)obj instanceMethodSignatureForSelector:sel];
            } else {
                // instance, but SEL is class selector
                Class cls = [obj class];
                if ([cls respondsToSelector:sel]) {
                    signature = [cls methodSignatureForSelector:sel];
                }
            }
        }
        if (signature) {
            break;
        }
    }
    return signature;
}

- (void)forwardInvocation:(NSInvocation *)invocation {
    ZDMContainer *container = self.container;
    // 先把返回区按真实长度清零，确保无人响应时也有确定结果。
    if (invocation.methodSignature.methodReturnLength) {
        void *buffer = calloc(1, invocation.methodSignature.methodReturnLength);
        [invocation setReturnValue:buffer];
        free(buffer);
    }
    if (self.interfaceProtocol && (!container || ![container zdm_beginActivity])) {
        return;
    }
    @try {
        for (id obj in [self zdm_targets]) {
            SEL selector = invocation.selector;
            if (self.interfaceProtocol) {
                if (![container zdm_canDeliver]) {
                    break;
                }
                id receiver = zdm_typedReceiver(obj, selector, invocation.methodSignature);
                // 目标可以自定义 respondsToSelector: 或签名查询，并在其中触发失效。
                if (receiver && [container zdm_canDeliver]) {
                    [invocation invokeWithTarget:receiver];
                }
                continue;
            }
            if ([obj respondsToSelector:selector]) {
                [invocation invokeWithTarget:obj];
            } else if (object_isClass(obj)) {
                // obj is class, but SEL is instance selector
                if ([(Class)obj instancesRespondToSelector:selector]) {
                    [self _executeInstanceMethodWithCls:obj invocation:invocation];
                }
            } else {
                // obj is instance, but SEL is class selector
                Class cls = [obj class];
                if ([cls respondsToSelector:selector]) {
                    [invocation invokeWithTarget:cls];
                }
            }
        }
    } @finally {
        if (self.interfaceProtocol) {
            [container zdm_endActivity];
        }
    }
}

#pragma mark - Private

/// execute instance method for a class, create a instance if it is not exist
- (void)_executeInstanceMethodWithCls:(Class)cls invocation:(NSInvocation *)invocation {
    // 已绑定代理只解析所属容器；旧独立代理的类目标保留默认容器兼容路径。
    ZDMContainer *owner = self.container ?: ZDMOneForAll.shareInstance.defaultContainer;
    id object = [owner zdm_instanceForClass:cls];
    if ([object respondsToSelector:invocation.selector]) {
        [invocation invokeWithTarget:object];
    }
}

@end
