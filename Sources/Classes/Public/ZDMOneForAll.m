//
//  ZDMOneForAll.m
//  ZDMediator
//
//  Created by Zero.D.Saber on 2024/7/2.
//

#import "ZDMOneForAll+Private.h"

@implementation ZDMOneForAll

#pragma mark - Singleton

+ (instancetype)shareInstance {
    static ZDMOneForAll *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[super allocWithZone:NULL] init];
    });
    return instance;
}

+ (id<ZDMServiceContainer>)defaultContainer {
    return ((ZDMOneForAll *)[self shareInstance]).defaultContainer;
}

+ (instancetype)allocWithZone:(struct _NSZone *)zone {
    return [self shareInstance];
}

#pragma mark - Inner Method

- (instancetype)init {
    self = [super init];
    // alloc/new 仍返回旧单例，重复 init 不能重置已注册服务。
    if (self && !_defaultContainer) {
        _defaultContainer = [[ZDMDefaultContainer alloc] initForApp];
    }
    return self;
}

#pragma mark - Property

- (ZDMContext *)context {
    return self.defaultContainer.context;
}

- (void)setContext:(ZDMContext *)context {
    self.defaultContainer.context = context;
}

- (ZDMBroadcastProxy *)proxy {
    return self.defaultContainer.proxy;
}

- (void)setProxy:(ZDMBroadcastProxy *)proxy {
    self.defaultContainer.proxy = proxy;
}

#pragma mark - Public Method

#pragma mark Set

// 所有旧类方法转发到同一个默认容器，现有宏和 Swift 调用无需改写。
+ (void)registerService:(Protocol *)protocol
               priority:(NSInteger)priority
         implementClass:(Class)cls {
    [((ZDMOneForAll *)[self shareInstance]).defaultContainer registerService:protocol priority:priority implementClass:cls];
}

+ (void)manualRegisterService:(Protocol *)protocol
                  implementer:(id)object {
    [((ZDMOneForAll *)[self shareInstance]).defaultContainer manualRegisterService:protocol implementer:object];
}

+ (void)manualRegisterService:(Protocol *)protocol
                     priority:(NSInteger)priority
                  implementer:(id)object
                    weakStore:(BOOL)weakStore {
    [((ZDMOneForAll *)[self shareInstance]).defaultContainer manualRegisterService:protocol priority:priority implementer:object weakStore:weakStore];
}

#pragma mark Get

+ (id)service:(Protocol *)protocol priority:(NSInteger)priority {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer service:protocol priority:priority];
}

+ (id)serviceWithName:(NSString *)name priority:(NSInteger)priority {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer serviceWithName:name priority:priority];
}

+ (id)serviceWithName:(NSString *)name priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer serviceWithName:name priority:priority onlyFromCache:onlyFromCache];
}

+ (BOOL)removeService:(Protocol *)protocol
             priority:(NSInteger)priority
        autoInitAgain:(BOOL)again {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer removeService:protocol priority:priority autoInitAgain:again];
}

+ (NSHashTable *)allInitializedObjects {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer allInitializedObjects];
}

+ (NSOrderedSet<Class> *)allRegisterClasses {
    return [((ZDMOneForAll *)[self shareInstance]).defaultContainer allRegisterClasses];
}

#pragma mark - Register Event

+ (void)registerResponder:(Protocol *)protocol
                 priority:(NSInteger)priority
                  eventId:(NSString *)eventId, ... {
    va_list args;
    va_start(args, eventId);
    @try {
        [((ZDMOneForAll *)[self shareInstance]).defaultContainer registerResponder:protocol priority:priority eventId:eventId arguments:args];
    } @finally {
        va_end(args);
    }
}

+ (void)registerResponder:(Protocol *)protocol
                 priority:(NSInteger)priority
                selectors:(SEL)selector, ... {
    va_list args;
    va_start(args, selector);
    @try {
        [((ZDMOneForAll *)[self shareInstance]).defaultContainer registerResponder:protocol priority:priority selectors:selector arguments:args];
    } @finally {
        va_end(args);
    }
}

#pragma mark - Dispatch

+ (NSArray *)dispatchWithProtocol:(Protocol *)protocol
                       selAndArgs:(SEL)selector, ... {
    va_list args;
    va_start(args, selector);
    @try {
        return [((ZDMOneForAll *)[self shareInstance]).defaultContainer dispatchWithProtocol:protocol selector:selector arguments:args];
    } @finally {
        va_end(args);
    }
}

+ (NSArray *)dispatchWithEventId:(NSString *)eventId
                      selAndArgs:(SEL)selector, ... {
    va_list args;
    va_start(args, selector);
    @try {
        return [((ZDMOneForAll *)[self shareInstance]).defaultContainer dispatchWithEventId:eventId selector:selector arguments:args];
    } @finally {
        va_end(args);
    }
}

+ (NSArray *)dispatchWithEventSelAndArgs:(SEL)selector, ... {
    va_list args;
    va_start(args, selector);
    @try {
        return [((ZDMOneForAll *)[self shareInstance]).defaultContainer dispatchWithEventSelector:selector arguments:args];
    } @finally {
        va_end(args);
    }
}

+ (NSArray *)dispatchWithSELAndArgs:(SEL)selector, ... {
    va_list args;
    va_start(args, selector);
    @try {
        return [((ZDMOneForAll *)[self shareInstance]).defaultContainer dispatchWithSelector:selector arguments:args];
    } @finally {
        va_end(args);
    }
}

@end
