// 从既有实现提取 App 兼容策略；保留初始化、弱注册和移除历史语义。
//
//  ZDMDefaultContainer.m
//  ZDMediator
//
//  Created by Zero.D.Saber on 2024/7/2.
//

#import "ZDMDefaultContainer.h"
#import "ZDMBroadcastProxy+Private.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <mach-o/loader.h>
#import <objc/runtime.h>
#import "ZDMCommonProtocol.h"
#import "ZDMContext.h"
#import "ZDMInvocation.h"
#import "ZDMProxy.h"
#import "NSObject+ZDMOnDealloc.h"
#import "ZDMEventResponder.h"
#import "ZDMLock.h"

/// 同一注册类的一轮工厂创建。注册表锁只保护创建记录，不跨越工厂、setup 或等待。
@interface ZDMFactoryCreation : NSObject

@property (nonatomic, strong) NSThread *owner;
@property (nonatomic, strong) dispatch_group_t completion;

@end

@implementation ZDMFactoryCreation

- (instancetype)init {
    if (self = [super init]) {
        _owner = NSThread.currentThread;
        _completion = dispatch_group_create();
        dispatch_group_enter(_completion);
    }
    return self;
}

@end

@interface ZDMDefaultContainer ()

/// { key(protocol+priority): ZDMServiceBox }
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZDMServiceBox *> *registerInfoDict;

/// { key(className): [protocol+priority] }
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *registerClassDict;

/// { key(protocol): [priority] }, used to distribute events
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableOrderedSet<NSNumber *> *> *priorityDict;

/// { key(className): ZDMServiceItem }, avoid creating multiple instances of a class that adheres to multiple protocols. (避免一个类注册多个协议然后被创建多次)
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZDMServiceItem *> *instanceDict;

/// { key(protocol+priority): token }, 用于校验弱引用注册的释放回调是否已过期。
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSObject *> *registrationTokenDict;

/// { key(SEL || eventId): [ZDMEventResponderModel] }, 响应事件的Map
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableOrderedSet<ZDMEventResponder *> *> *serviceResponderDict;

/// Lock abstraction (NSRecursiveLock by default, os_unfair_lock if UNFAIR_LOCK=1)
@property (nonatomic, strong) ZDMLock *lock;

@end

static NSString * const zdmJoinKey = @"--->";

NS_INLINE NSString *zdmStoreKey(NSString *serviceName, NSNumber *priority) {
    NSCAssert1(priority != nil, @"the service: %@'s priority is nil", serviceName);
    return [NSString stringWithFormat:@"%@%@%@", serviceName, zdmJoinKey, priority];
}

/// 移除被覆盖 service key 在旧类中的反向索引。
///
/// registerClassDict 按类聚合全部 service key；旧类仍有其它 key 时必须保留共享实例。
/// 仅当最后一个 key 被移除，才从 instanceDict 取出缓存项并交由调用方在锁外 clear，
/// 避免 zdm_willDispose 回调重入 mediator.lock。
/// 调用方必须持有 mediator.lock。
NS_INLINE ZDMServiceItem *zdmRemoveServiceKeyFromClass(
    ZDMDefaultContainer *mediator,
    NSString *key,
    Class cls
) {
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName) {
        return nil;
    }

    NSMutableSet<NSString *> *keys = mediator.registerClassDict[clsName];
    [keys removeObject:key];
    if (keys.count > 0) {
        return nil;
    }

    mediator.registerClassDict[clsName] = nil;
    ZDMServiceItem *item = mediator.instanceDict[clsName];
    mediator.instanceDict[clsName] = nil;
    return item;
}

@implementation ZDMDefaultContainer {
    ZDMBroadcastProxy *_broadcastProxy;
    dispatch_once_t _registrationLoadToken;
    dispatch_once_t _proxyLoadToken;
    BOOL _proxyDidLoad;
    NSUInteger _registrationOrder;
    // 工厂按注册类共享：多个协议命中同一类时，只有首个请求负责创建。
    NSMutableDictionary<NSString *, ZDMFactoryCreation *> *_factoryCreations;
    // 只记录正在同步等待的线程，不记录嵌套调用；同一线程可以负责多个不同类的创建。
    NSMapTable<NSThread *, ZDMFactoryCreation *> *_waitingThreads;
}

// App 兼容策略只保留历史调用语义，索引和锁都属于默认容器自己。
- (instancetype)initForApp {
    self = [super initWithContext:nil parent:nil];
    if (self) {
        _lock = [ZDMLock new];
        _registerInfoDict = [NSMutableDictionary new];
        _registerClassDict = [NSMutableDictionary new];
        _priorityDict = [NSMutableDictionary new];
        _instanceDict = [NSMutableDictionary new];
        _registrationTokenDict = [NSMutableDictionary new];
        _serviceResponderDict = [NSMutableDictionary new];
        _factoryCreations = [NSMutableDictionary new];
        _waitingThreads = [NSMapTable strongToStrongObjectsMapTable];
        _broadcastProxy = [[ZDMBroadcastProxy alloc] initWithContainer:self protocol:nil];
    }
    return self;
}

#pragma mark - MachO

- (void)_loadRegisterIfNeed {
    dispatch_once(&_registrationLoadToken, ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        [self _loadRegisterFromMacho];
        CFAbsoluteTime end = CFAbsoluteTimeGetCurrent();
        printf(">>>> times of read one for all macho：%f milliseconds\n", (end - start) * 1000);
    });
}

- (void)_loadRegisterFromMacho {
    ZDMDefaultContainer *mediator = self;
    NSMutableDictionary<NSString *, ZDMServiceBox *> *storeMap = mediator.registerInfoDict;
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *clsMap = mediator.registerClassDict;
    NSMutableDictionary<NSString *, NSMutableOrderedSet<NSNumber *> *> *priorityDict = mediator.priorityDict;
    NSMutableDictionary<NSString *, ZDMServiceItem *> *instanceDict = mediator.instanceDict;

    __auto_type lock = mediator.lock;

    uint32_t imageCount = _dyld_image_count();
    for (uint32_t i = 0; i < imageCount; ++i) {
#ifdef __LP64__
        const struct mach_header_64 *mhp = (void *)_dyld_get_image_header(i);
#else
        const struct mach_header *mhp = (void *)_dyld_get_image_header(i);
#endif

        unsigned long size = 0;
        uint8_t *sectionData = getsectiondata(mhp, SEG_DATA, ZDMediatorOFASectionName, &size);
        if (!sectionData) {
            continue;
        }

        struct ZDMMachoOFARegisterKV *items = (struct ZDMMachoOFARegisterKV *)sectionData;
        uint64_t itemCount = size / sizeof(struct ZDMMachoOFARegisterKV);
        for (uint64_t i = 0; i < itemCount; ++i) {
            @autoreleasepool {
                struct ZDMMachoOFARegisterKV item = items[i];
                if (!item.key || !item.value) {
                    continue;
                }

                Class value = objc_getClass(item.value);
                NSString *serviceName = [NSString stringWithUTF8String:item.key];
                NSString *clsName = [NSString stringWithCString:item.value encoding:NSUTF8StringEncoding];
                __auto_type serviceBox = ({
                    ZDMServiceBox *box = [[ZDMServiceBox alloc] initWithClass:value];
                    box.protocolName = serviceName;
                    // 如果类实现了优先级协议,则优先使用协议中的优先级
                    NSInteger effectivePriority = item.priority;
                    if ([value respondsToSelector:@selector(zdm_priority)]) {
                        NSInteger clsPriority = [value zdm_priority];
                        NSCAssert(clsPriority >= NSIntegerMin && clsPriority <= NSIntegerMax, @"priority out of int bounds");
                        effectivePriority = clsPriority;
                    }
                    box.priority = effectivePriority;
                    box.autoInit = item.autoInit == 1;
                    box.isAllClsMethod = item.allClsMethod == 1;
                    if (box.isAllClsMethod) {
                        ZDMServiceItem *serviceItem = [ZDMServiceItem itemWithStrongObj:value weakObj:nil];
                        if (clsName) {
                            [lock lock];
                            instanceDict[clsName] = serviceItem;
                            [lock unlock];
                        }
                    }
                    box;
                });

                NSNumber *priorityNum = @(serviceBox.priority);
                NSString *protocolPriorityKey = zdmStoreKey(serviceName, priorityNum);

                ZDMServiceItem *replacedItem = nil;
                [lock lock];
                NSMutableOrderedSet<NSNumber *> *orderSet = priorityDict[serviceName];
                if (!orderSet) {
                    orderSet = [[NSMutableOrderedSet alloc] initWithCapacity:1];
                    priorityDict[serviceName] = orderSet;
                }
#if DEBUG
                if ([orderSet containsObject:priorityNum]) {
                    Class aClass = storeMap[zdmStoreKey(serviceName, priorityNum)].cls;
                    NSString *aClassName = NSStringFromClass(aClass);
                    NSString *bClassName = [NSString stringWithUTF8String:item.value];
                    if (![aClassName isEqualToString:bClassName]) {
                        [lock unlock];
                        NSAssert3(NO, @"❌ >>>>> 同一Protocol下有多个类注册了相同的Priority => %d, Class => [%@, %@] ", item.priority, aClassName, bClassName);
                        continue;
                    }
                }
#endif
                [orderSet addObject:priorityNum];

                // 在同一临界区原子完成覆盖：先解除旧类映射，再失效旧弱注册 token，最后发布新 box。
                // token 仅代表产生它的弱手动注册；若保留，旧对象析构时会误以为自己仍是当前服务并注销新类。
                ZDMServiceBox *previousBox = storeMap[protocolPriorityKey];
                if (previousBox.cls && previousBox.cls != serviceBox.cls) {
                    replacedItem = zdmRemoveServiceKeyFromClass(mediator, protocolPriorityKey, previousBox.cls);
                }
                // Mach-O 类注册不拥有弱注册 token，因此接管 key 时需要无条件使历史 token 失效。
                mediator.registrationTokenDict[protocolPriorityKey] = nil;
                // 和手动注册共享顺序，不能把字典枚举顺序当作 Mach-O 的扫描顺序。
                serviceBox.registrationOrder = _registrationOrder++;
                // storeMap中有可能已经存在serviceBox了，不过用自动注册信息覆盖。
                storeMap[protocolPriorityKey] = serviceBox;

                // store key to clsMap
                NSMutableSet<NSString *> *protocolPriorityKeySet = clsMap[clsName];
                if (!protocolPriorityKeySet) {
                    protocolPriorityKeySet = [[NSMutableSet alloc] initWithCapacity:2];
                    clsMap[clsName] = protocolPriorityKeySet;
                }
                [protocolPriorityKeySet addObject:protocolPriorityKey];
                [lock unlock];
                [replacedItem clear];
            }
        }

        // sort (降序)
        [lock lock];
        [priorityDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSMutableOrderedSet<NSNumber *> * _Nonnull obj, BOOL * _Nonnull stop) {
            [obj sortUsingComparator:^NSComparisonResult(NSNumber * _Nonnull obj1, NSNumber * _Nonnull obj2) {
                return [obj2 compare:obj1];
            }];
        }];
        [lock unlock];
    }
}

#pragma mark - ZDMContainer

// 默认容器沿用旧 API 的语义（内部加锁，可在任意线程使用）。
- (BOOL)zdm_checkThread {
    return YES;
}

- (void)registerService:(Protocol *)serviceProtocol
               priority:(NSInteger)priority
         implementClass:(Class)cls
                factory:(ZDMServiceFactory)factory
      broadcastPriority:(NSInteger)broadcastPriority {
    NSString *serviceName = serviceProtocol ? NSStringFromProtocol(serviceProtocol) : nil;
    if (!serviceName || !cls) {
        return;
    }

    ZDMServiceBox *box = [[ZDMServiceBox alloc] initWithClass:cls];
    box.protocolName = serviceName;
    box.priority = priority;
    box.broadcastPriority = broadcastPriority;
    box.factory = factory;
    box.autoInit = YES;

    [self _storeServiceWithName:serviceName serviceBox:box];
}

- (BOOL)removeService:(Protocol *)serviceProtocol priority:(NSInteger)priority {
    return [self removeService:serviceProtocol priority:priority autoInitAgain:NO];
}

- (id)broadcastProxyForProtocol:(Protocol *)protocol {
    return protocol ? [[ZDMBroadcastProxy alloc] initWithContainer:self protocol:protocol] : nil;
}

/// App 默认容器与进程同寿命，不支持失效：Debug 下断言，Release 下只记录日志并忽略。
- (void)invalidate {
    [self invalidateWithCompletion:nil];
}

- (void)invalidateWithCompletion:(dispatch_block_t)completion {
    NSLog(@"ZDMDefaultContainer: App 默认容器不支持 invalidate");
#if DEBUG
    NSAssert(NO, @"ZDMDefaultContainer does not support invalidate");
#endif
}

// 类型化代理只读取已经创建的实例；默认容器没有延迟清理，活动计数无需记录。
- (NSArray *)zdm_initializedTargets {
    [self.lock lock];
    NSArray *targets = ZDMOrderedTargets(self.registerInfoDict, self.instanceDict);
    [self.lock unlock];
    return targets;
}

- (BOOL)zdm_beginActivity {
    return YES;
}

- (void)zdm_endActivity {
}

- (BOOL)zdm_canDeliver {
    return YES;
}

#pragma mark - Public Method

#pragma mark Set

- (void)registerService:(Protocol *)serviceProtocol
               priority:(NSInteger)priority
         implementClass:(Class)cls {
    if (!serviceProtocol) {
        return;
    }

    NSString *serviceName = NSStringFromProtocol(serviceProtocol);
    if (!serviceName) {
        return;
    }

    ZDMServiceBox *box = [[ZDMServiceBox alloc] initWithClass:cls];
    box.priority = priority;

    [self _storeServiceWithName:serviceName serviceBox:box];
}

- (void)manualRegisterService:(Protocol *)serviceProtocol
                  implementer:(id)obj {
    [self manualRegisterService:serviceProtocol priority:ZDMDefaultPriority implementer:obj weakStore:NO];
}

- (void)manualRegisterService:(Protocol *)serviceProtocol
                     priority:(NSInteger)priority
                  implementer:(id)obj
                    weakStore:(BOOL)weakStore {
    if (!serviceProtocol || !obj) {
        return;
    }

    NSString *serviceName = NSStringFromProtocol(serviceProtocol);
    if (!serviceName) {
        return;
    }

    Class cls = [obj class];
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName) {
        return;
    }

    ZDMDefaultContainer *mediator = self;
    NSString *key = zdmStoreKey(serviceName, @(priority));
    NSObject *registrationToken = weakStore && !object_isClass(obj) ? [NSObject new] : nil;
    ZDMServiceItem *serviceItem = [ZDMServiceItem itemWithStrongObj:(weakStore ? nil : obj)
                                                            weakObj:(weakStore ? obj : nil)];
    BOOL updateProxy = NO;
    ZDMServiceItem *replacedItem = nil;
    [mediator.lock lock];
    // 在同一临界区内提交 token、协议元数据和实例缓存，确保它们属于同一次注册。
    NSMutableSet<NSString *> *keySet = mediator.registerClassDict[clsName];
    if (![keySet containsObject:key]) {
#if DEBUG
        NSMutableSet *serviceNameSet = [[NSMutableSet alloc] init];
        for (NSString *registeredKey in keySet) {
            NSString *tempServiceName = [registeredKey componentsSeparatedByString:zdmJoinKey].firstObject;
            if (!tempServiceName) {
                continue;
            }
            [serviceNameSet addObject:tempServiceName];
        }
        if ([serviceNameSet containsObject:serviceName]) {
            [mediator.lock unlock];
            ZDMLog(@"❌ >>>>> skip register service: (%@), class: (%@), it was registered with another priority", serviceName, clsName);
            NSAssert2(NO, @"❌ >>>>> you had registered the service: (%@), class: (%@) with another priority", serviceName, clsName);
            return;
        }
#endif
        ZDMServiceBox *box = [[ZDMServiceBox alloc] init];
        box.priority = priority;
        box.autoInit = NO;
        // 如果手动注册的是类对象，则认为协议都是类方法。
        box.isAllClsMethod = object_isClass(obj);
        box.cls = cls;
        box.registrationOrder = _registrationOrder++;

        NSMutableOrderedSet<NSNumber *> *orderSet = mediator.priorityDict[serviceName];
        if (!orderSet) {
            orderSet = [[NSMutableOrderedSet alloc] init];
            mediator.priorityDict[serviceName] = orderSet;
        }
#if DEBUG
        if ([orderSet containsObject:@(priority)]) {
            Class registeredClass = mediator.registerInfoDict[key].cls;
            NSString *registeredClassName = NSStringFromClass(registeredClass);
            [mediator.lock unlock];
            ZDMLog(@"❌ >>>>> skip register service: (%@), priority: (%ld) was taken by class: (%@)", serviceName, priority, registeredClassName);
            NSAssert4(NO, @"❌ >>>>> service被不同class注册了相同priority,请修改 => priority: %ld, serviceName: %@, aClassName: %@, bClassName: %@", priority, serviceName, registeredClassName, clsName);
            return;
        }
#endif
        [orderSet addObject:@(priority)];
        [orderSet sortUsingComparator:^NSComparisonResult(NSNumber * _Nonnull obj1, NSNumber * _Nonnull obj2) {
            return obj1.integerValue >= obj2.integerValue ? NSOrderedAscending : NSOrderedDescending;
        }];
        ZDMServiceBox *previousBox = mediator.registerInfoDict[key];
        if (previousBox.cls && previousBox.cls != cls) {
            replacedItem = zdmRemoveServiceKeyFromClass(mediator, key, previousBox.cls);
        }
        mediator.registerInfoDict[key] = box;

        if (!keySet) {
            keySet = [[NSMutableSet alloc] init];
            mediator.registerClassDict[clsName] = keySet;
        }
        [keySet addObject:key];
        updateProxy = YES;
    }

    // 每次注册都替换 service key 的生命周期归属，强引用注册会废弃旧弱引用 token。
    if (registrationToken) {
        mediator.registrationTokenDict[key] = registrationToken;
    } else {
        mediator.registrationTokenDict[key] = nil;
    }
    mediator.instanceDict[clsName] = serviceItem;
    [mediator.lock unlock];
    // 释放被替换缓存项放在锁外，避免析构路径重入注册锁。
    [replacedItem clear];
    if (updateProxy) {
        [self _updateProxyTargets];
    }

    if (registrationToken) {
        // 旧控制器释放时可能晚于新控制器注册，过期 token 不得清理新注册。
        [((NSObject *)obj) zdm_onDealloc:^(id _Nullable realTarget) {
            [self _removeService:serviceProtocol
                        priority:priority
                   autoInitAgain:NO
                   expectedToken:registrationToken];
        }];
    }
}

#pragma mark Get

- (id)service:(Protocol *)serviceProtocol priority:(NSInteger)priority {
    NSString *key = NSStringFromProtocol(serviceProtocol);
    return [self serviceWithName:key priority:priority];
}

- (id)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority {
    return [self serviceWithName:serviceName priority:priority onlyFromCache:NO];
}

- (id)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    return [self _serviceWithName:serviceName priority:priority needProxyWrap:YES onlyFromCache:onlyFromCache];
}

- (BOOL)removeService:(Protocol *)serviceProtocol
             priority:(NSInteger)priority
        autoInitAgain:(BOOL)autoInitAgain {
    return [self _removeService:serviceProtocol
                       priority:priority
                  autoInitAgain:autoInitAgain
                  expectedToken:nil];
}

/// 仅清理仍对应当前注册 token 的弱引用服务，避免旧实例回调误删新注册。
- (BOOL)_removeService:(Protocol *)serviceProtocol
              priority:(NSInteger)priority
         autoInitAgain:(BOOL)autoInitAgain
         expectedToken:(NSObject *)expectedToken {
    if (!serviceProtocol) {
        ZDMLog(@"❌ >>>>> the protocol is nil");
#if DEBUG && ENABLE_ASSERT
        NSAssert(NO, @"the protocol is nil");
#endif
        return NO;
    }

    NSString *serviceName = NSStringFromProtocol(serviceProtocol);
    if (!serviceName) {
        ZDMLog(@"❌ >>>>> the protocol name is nil");
#if DEBUG && ENABLE_ASSERT
        NSAssert(NO, @"the protocol name is nil");
#endif
        return NO;
    }

    NSString *key = zdmStoreKey(serviceName, @(priority));

    ZDMDefaultContainer *mediator = self;
    [mediator.lock lock];
    ZDMServiceBox *serviceBox = mediator.registerInfoDict[key];
    if (!serviceBox) {
        [mediator.lock unlock];
        return NO;
    }

    NSString *clsName = NSStringFromClass(serviceBox.cls);
    NSObject *currentToken = mediator.registrationTokenDict[key];
    // 释放回调携带旧 token 时，当前注册已被替换，不能执行任何清理。
    if (expectedToken && currentToken != expectedToken) {
        [mediator.lock unlock];
        return NO;
    }

    NSMutableOrderedSet<NSNumber *> *priorityOrderSet = mediator.priorityDict[serviceName];
    [priorityOrderSet removeObject:@(priority)];
    if (priorityOrderSet.count == 0) {
        mediator.priorityDict[serviceName] = nil;
    }

    serviceBox.autoInit = autoInitAgain;

    ZDMServiceItem *item = nil;
    BOOL clearItem = NO;
    BOOL _updateProxy = NO;
    if (clsName) {
        item = mediator.instanceDict[clsName];
        NSMutableSet<NSString *> *protocolPrioprityKeys = mediator.registerClassDict[clsName];
        [protocolPrioprityKeys removeObject:key];
        // cleanup register info if it didn't auto init agin
        if (!autoInitAgain) {
            mediator.registrationTokenDict[key] = nil;
            if (protocolPrioprityKeys.count == 0) {
                mediator.registerClassDict[clsName] = nil;
                mediator.instanceDict[clsName] = nil;
                clearItem = YES;
            }
            mediator.registerInfoDict[key] = nil;

            _updateProxy = YES;
        }
    }
    [mediator.lock unlock];

    // update proxy targets
    if (_updateProxy) {
        [self _updateProxyTargets];
    }

    if (clearItem && item) {
        [item clear];
        item = nil;
    }
    return YES;
}

- (NSHashTable *)allInitializedObjects {
    [self _loadRegisterIfNeed];

    NSHashTable *table = [NSHashTable weakObjectsHashTable];
    [self.instanceDict enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, ZDMServiceItem * _Nonnull obj, BOOL * _Nonnull stop) {
        id value = obj.obj;
        if (value) {
            [table addObject:value];
        }
    }];
    return table;
}

- (NSOrderedSet<Class> *)allRegisterClasses {
    [self _loadRegisterIfNeed];

    ZDMDefaultContainer *mediator = self;
    [mediator.lock lock];
    NSArray<ZDMServiceBox *> *serviceBoxs = mediator.registerInfoDict.allValues.copy;
    [mediator.lock unlock];
    NSArray<ZDMServiceBox *> *sortedBoxs = [serviceBoxs sortedArrayUsingComparator:^NSComparisonResult(ZDMServiceBox * _Nonnull obj1, ZDMServiceBox * _Nonnull obj2) {
        NSInteger priority1 = obj1.priority;
        NSInteger priority2 = obj2.priority;
        NSComparisonResult result = priority1 >= priority2 ? NSOrderedAscending : NSOrderedDescending;
        return result;
    }];

    NSMutableOrderedSet<Class> *clsOrderSet = [[NSMutableOrderedSet alloc] init];
    for (ZDMServiceBox *box in sortedBoxs) {
        [clsOrderSet addObject:box.cls];
    }
    return clsOrderSet.copy;
}

#pragma mark - Register Event

- (void)registerResponder:(Protocol *)serviceProtocol
                 priority:(NSInteger)priority
                  eventId:(NSString *)eventId
                arguments:(va_list)arguments {
    if (!serviceProtocol) {
        return;
    }

    __auto_type lock = self.lock;
    [lock lock];
    va_list args;
    va_copy(args, arguments);
    NSString *value = eventId;
    while (value) {
        [self _registerRespondService:serviceProtocol priority:priority eventKey:value];
        value = va_arg(args, NSString *);
    }
    va_end(args);
    [lock unlock];
}

- (void)registerResponder:(Protocol *)serviceProtocol
                 priority:(NSInteger)priority
                selectors:(SEL)selector
                arguments:(va_list)arguments {
    if (!serviceProtocol) {
        return;
    }

    __auto_type lock = self.lock;
    [lock lock];
    va_list args;
    va_copy(args, arguments);
    SEL value = selector;
    while (value) {
        NSString *key = NSStringFromSelector(value);
        [self _registerRespondService:serviceProtocol priority:priority eventKey:key];
        value = va_arg(args, SEL);
    }
    va_end(args);
    [lock unlock];
}

#pragma mark - Dispatch

- (NSArray<id> *)dispatchWithProtocol:(Protocol *)protocol
                             selector:(SEL)selector
                            arguments:(va_list)arguments {
    if (!protocol || !selector) {
        return @[];
    }

    [self _loadRegisterIfNeed];

    NSString *serviceName = NSStringFromProtocol(protocol);
    ZDMDefaultContainer *mediator = self;
    [mediator.lock lock];
    NSMutableOrderedSet<NSNumber *> *orderSet = mediator.priorityDict[serviceName];
    [mediator.lock unlock];
    if (!orderSet) {
        return @[];
    }

    NSMutableArray *results = @[].mutableCopy;
    for (NSNumber *priorityNum in orderSet.copy) {
        NSString *key = zdmStoreKey(serviceName, priorityNum);
        [mediator.lock lock];
        ZDMServiceBox *box = mediator.registerInfoDict[key];
        [mediator.lock unlock];
        if (!box) {
            continue;
        }
        NSString *clsName = NSStringFromClass(box.cls);
        id serviceInstance = [self _serviceInstaceWithClassName:clsName];
        if (!serviceInstance) {
            serviceInstance = [self _createInstance:box];
        };

        va_list args;
        va_copy(args, arguments);
        id res = [ZDMInvocation target:serviceInstance invokeSelector:selector args:args];
        if (res) {
            [results addObject:res];
        }
        va_end(args);
    }
    return results.copy;
}

- (NSArray *)dispatchWithEventId:(NSString *)eventId
                        selector:(SEL)selector
                       arguments:(va_list)arguments {
    if (!selector) {
        return @[];
    }

    [self _loadRegisterIfNeed];

    ZDMDefaultContainer *mediator = self;
    [mediator.lock lock];
    NSOrderedSet<ZDMEventResponder *> *responders = mediator.serviceResponderDict[eventId].copy;
    [mediator.lock unlock];

    NSMutableArray *results = @[].mutableCopy;
    for (ZDMEventResponder *obj in responders) {
        [mediator.lock lock];
        NSOrderedSet<NSNumber *> *prioritySet = mediator.priorityDict[obj.serviceName].copy;
        [mediator.lock unlock];
        for (NSNumber *priorityNum in prioritySet) {
            @autoreleasepool {
                // ZDMInvocation中做了安全校验，不需要用proxy包装
                id serviceInstance = [self _serviceWithName:obj.serviceName priority:priorityNum.integerValue needProxyWrap:NO];
                if (!serviceInstance) {
                    continue;
                }

                va_list args;
                va_copy(args, arguments);
                id res = [ZDMInvocation target:serviceInstance invokeSelector:selector args:args];
                va_end(args);

                if (res) {
                    [results addObject:res];
                }
            }
        }
    }
    return results;
}

- (NSArray<id> *)dispatchWithEventSelector:(SEL)selector arguments:(va_list)arguments {
    if (!selector) {
        return @[];
    }

    [self _loadRegisterIfNeed];

    ZDMDefaultContainer *mediator = self;
    NSString *eventId = NSStringFromSelector(selector);
    [mediator.lock lock];
    NSMutableOrderedSet<ZDMEventResponder *> *set = mediator.serviceResponderDict[eventId];
    [mediator.lock unlock];

    NSMutableArray *results = @[].mutableCopy;
    for (ZDMEventResponder *obj in set.copy) {
        [mediator.lock lock];
        NSOrderedSet<NSNumber *> *prioritySet = mediator.priorityDict[obj.serviceName].copy;
        [mediator.lock unlock];
        for (NSNumber *priorityNum in prioritySet) {
            @autoreleasepool {
                // ZDMInvocation中做了安全校验，不需要用proxy包装
                id module = [self _serviceWithName:obj.serviceName priority:priorityNum.integerValue needProxyWrap:NO];
                if (!module) {
                    continue;
                }

                va_list args;
                va_copy(args, arguments);
                id res = [ZDMInvocation target:module invokeSelector:selector args:args];
                va_end(args);

                if (res) {
                    [results addObject:res];
                }
            }
        }
    }
    return results;
}

- (NSArray<id> *)dispatchWithSelector:(SEL)selector arguments:(va_list)arguments {
    if (!selector) {
        return @[];
    }

    [self _loadRegisterIfNeed];

    ZDMDefaultContainer *mediator = self;
    NSMutableArray *results = @[].mutableCopy;

    NSArray<NSString *> *registerClsNames = nil;
    [mediator.lock lock];
    registerClsNames = mediator.registerClassDict.allKeys.copy;
    [mediator.lock unlock];

    for (NSString *clsName in registerClsNames) {
        [mediator.lock lock];
        NSString *key = mediator.registerClassDict[clsName].anyObject;
        if (!key) {
            [mediator.lock unlock];
            continue;
        }
        ZDMServiceBox *serviceBox = mediator.registerInfoDict[key];
        id serviceObj = mediator.instanceDict[clsName].obj;
        [mediator.lock unlock];

        // serviceObj不存在,但cls或其实例响应该方法,则创建实例
        if (
            !serviceObj
            && ([serviceBox.cls instancesRespondToSelector:selector] || [serviceBox.cls respondsToSelector:selector])
            && serviceBox.autoInit
        ) {
            NSString *serviceName = serviceBox.protocolName;
            serviceObj = [self _serviceWithName:serviceName priority:serviceBox.priority needProxyWrap:NO];
        }
        // serviceObj存在,但其不响应此该方法,不过其cls响应该方法,则把cls赋值给serviceObj
        else if (serviceObj && ![serviceObj respondsToSelector:selector] && [serviceBox.cls instancesRespondToSelector:selector]) {
            serviceObj = serviceBox.cls;
        }

        if (!serviceObj) {
            continue;
        }

        va_list args;
        va_copy(args, arguments);
        id res = [ZDMInvocation target:serviceObj invokeSelector:selector args:args];
        va_end(args);

        if (res) {
            [results addObject:res];
        }
    }
    return results;
}

#pragma mark - Private Method

- (void)_registerRespondService:(Protocol *)serviceName
                       priority:(NSInteger)priority
                       eventKey:(NSString *)eventKey {
    if (!serviceName || !eventKey) {
        return;
    }

    ZDMDefaultContainer *mediator = self;
    NSMutableOrderedSet<ZDMEventResponder *> *orderSet = mediator.serviceResponderDict[eventKey];
    if (!orderSet) {
        orderSet = [[NSMutableOrderedSet alloc] init];
        mediator.serviceResponderDict[eventKey] = orderSet;
    }

    ZDMEventResponder *respondModel = ({
        ZDMEventResponder *model = [[ZDMEventResponder alloc] init];
        model.serviceName = NSStringFromProtocol(serviceName);
        model.priority = priority;
        model;
    });

    if ([orderSet containsObject:respondModel]) {
        [orderSet removeObject:respondModel];
    }

    __block NSInteger position = NSNotFound;
    [orderSet enumerateObjectsUsingBlock:^(ZDMEventResponder * _Nonnull obj, NSUInteger idx, BOOL * _Nonnull stop) {
        if (obj.priority <= priority) {
            [orderSet insertObject:respondModel atIndex:idx];
            position = idx;
            *stop = YES;
        }
    }];
    if (position == NSNotFound) {
        [orderSet addObject:respondModel];
    }
}

- (id)_serviceWithName:(NSString *)serviceName priority:(NSInteger)priority needProxyWrap:(BOOL)needWrap {
    return [self _serviceWithName:serviceName priority:priority needProxyWrap:needWrap onlyFromCache:NO];
}

/// - Parameters:
///   - onlyFromCache: 是否只是获取已存在的实例不自动创建, 默认为`false`
- (id)_serviceWithName:(NSString *)serviceName
              priority:(NSInteger)priority
         needProxyWrap:(BOOL)needWrap
         onlyFromCache:(BOOL)onlyFromCache {
    if (!serviceName) {
        return nil;
    }

    [self _loadRegisterIfNeed];

    ZDMDefaultContainer *mediator = self;

    [mediator.lock lock];
    NSOrderedSet<NSNumber *> *prioritySet = mediator.priorityDict[serviceName].copy;
    [mediator.lock unlock];

    // Fault tolerance
    // 假如用默认优先级来取,并且集合中不存在的话,说明未注册,此时则取集合中优先级最高的那个优先级来代替
    if (priority == ZDMDefaultPriority && ![prioritySet containsObject:@(priority)] && prioritySet.count > 0) {
        NSInteger newPriority = prioritySet.firstObject.integerValue;
        //ZDMLog(@"❌ >>>>> not found service for protocol: (%@), priority: (%zd), and then will use a new priority: (%zd) to search", serviceName, priority, newPriority);
        priority = newPriority;
    }
    NSString *key = zdmStoreKey(serviceName, @(priority));

    [mediator.lock lock];
    ZDMServiceBox *box = mediator.registerInfoDict[key];
    [mediator.lock unlock];
    if (!box) {
        ZDMLog(@"❌ >>>>> please register a class first for protocol: (%@)", serviceName);
        return nil;
    }

    id serviceInstance = nil;
    NSString *clsName = NSStringFromClass(box.cls);
    if (clsName) {
        serviceInstance = [self _serviceInstaceWithClassName:clsName];
    }

    if ((!serviceInstance || object_isClass(serviceInstance)) && box.autoInit && !onlyFromCache) {
        serviceInstance = [self _createInstance:box];
    }

    if (!serviceInstance) {
        ZDMLog(@"❌ >>>>> Finally, the instance object of service: (%@), priority: (%zd) was not found", serviceName, priority);
    }

    // prevent crashes
    if (serviceInstance && needWrap) {
        ZDMProxy *proxyValue = [ZDMProxy proxyWithTarget:serviceInstance];
        __weak typeof(box) weakBox = box;
        [proxyValue fixmeWithCallback:^id {
            __strong typeof(weakBox) box = weakBox;
            // 执行到这个闭包说明协议中不都是类方法，需要修改这个属性
            box.isAllClsMethod = NO;

            id value = [self _createInstance:box];
            return value;
        }];
        return proxyValue;
    }
    return serviceInstance;
}

/// 在锁内沿“线程正在等待的创建任务”查找依赖环，同时覆盖同线程重入和跨线程互等。
/// 例如线程 A 正等 B 的工厂，B 又请求 A 的服务。若允许 B 加入等待，两个工厂都无法返回。
- (BOOL)_wouldWaitForSelf:(ZDMFactoryCreation *)creation {
    NSThread *thread = creation.owner;
    while (thread) {
        if (thread == NSThread.currentThread) {
            return YES;
        }
        thread = [_waitingThreads objectForKey:thread].owner;
    }
    return NO;
}

- (id)_instanceFromFactoryOfBox:(ZDMServiceBox *)innerBox {
    NSString *key = zdmStoreKey(innerBox.protocolName, @(innerBox.priority));
    NSString *clsName = NSStringFromClass(innerBox.cls);
    [_lock lock];
    if (_registerInfoDict[key] != innerBox) {
        [_lock unlock];
        return nil;
    }
    // 首次查缓存和进入此方法之间，另一个请求可能已经完成创建。
    ZDMServiceItem *previous = _instanceDict[clsName];
    id cached = previous.obj;
    if (cached && !object_isClass(cached)) {
        [_lock unlock];
        return cached;
    }
    ZDMFactoryCreation *creation = _factoryCreations[clsName];
    if (creation) {
        if ([self _wouldWaitForSelf:creation]) {
            [_lock unlock];
            ZDMLog(@"detected a circular creation of class: (%@)", clsName);
            return nil;
        }
        // 检查环和登记等待必须在同一临界区内，否则双方都可能看到对方尚未等待。
        [_waitingThreads setObject:creation forKey:NSThread.currentThread];
        [_lock unlock];

        // 创建者需要重新获取注册表锁才能发布。醒来后从当前注册读取，不能直接返回旧工厂结果。
        dispatch_group_wait(creation.completion, DISPATCH_TIME_FOREVER);
        [_lock lock];
        [_waitingThreads removeObjectForKey:NSThread.currentThread];
        id result = _registerInfoDict[key] == innerBox ? _instanceDict[clsName].obj : nil;
        [_lock unlock];
        return result;
    }
    creation = [ZDMFactoryCreation new];
    _factoryCreations[clsName] = creation;
    [_lock unlock];

    @try {
        id object = innerBox.factory(self, self.context);
        if (!object) {
            return nil;
        }
        // box 防止同一协议被移除或重注册；previous 防止其他协议接管同类缓存。
        // setup 可能注册通知等外部资源，所以执行前就要排除已被接管的结果。
        [_lock lock];
        BOOL current = _registerInfoDict[key] == innerBox && _instanceDict[clsName] == previous;
        [_lock unlock];
        if (current && [object respondsToSelector:@selector(zdm_setup)]) {
            [object zdm_setup];
        }

        ZDMServiceItem *item = [ZDMServiceItem itemWithStrongObj:object weakObj:nil];
        [_lock lock];
        // setup 本身也可重入。二次校验与写缓存不能分开，否则会覆盖并发提交的手动注册。
        current = current && _registerInfoDict[key] == innerBox && _instanceDict[clsName] == previous;
        if (current) {
            // 与查询、广播和移除使用同一个注册类键，工厂可以返回其子类。
            _instanceDict[clsName] = item;
        }
        [_lock unlock];
        return current ? object : nil;
    } @finally {
        // 失败和异常也结束本轮，等待者不接收半成品，后续调用可以重试。
        [_lock lock];
        // 等待者尚未醒来时仍指向本轮记录。先断开 owner，避免被误判为下一轮的依赖。
        creation.owner = nil;
        _factoryCreations[clsName] = nil;
        [_lock unlock];
        dispatch_group_leave(creation.completion);
    }
}

- (id)_createInstance:(ZDMServiceBox *)innerBox {
    Class aCls = innerBox.cls;
    if (!aCls) {
        ZDMLog(@"❌ >>>>> %d, %s => please register first", __LINE__, __FUNCTION__);
        return nil;
    }

    id instanceOrCls = nil;
    BOOL needInitialize = NO;
    if (innerBox.factory) {
        // 经公开接口注册的工厂优先于类创建方法和默认初始化。
        return [self _instanceFromFactoryOfBox:innerBox];
    } else if (innerBox.isAllClsMethod) {
        instanceOrCls = aCls;
    } else if ([aCls respondsToSelector:@selector(zdm_createInstance:)]) {
        ZDMContext *context = self.context;
        instanceOrCls = [aCls zdm_createInstance:context];
    } else {
        // initialize after store to avoid loop call
        instanceOrCls = [aCls alloc];
        needInitialize = YES;
    }

    [self _storeServiceWithStrongObj:instanceOrCls weakObj:nil];

    if (needInitialize) {
#if DEBUG
        id temp = instanceOrCls;
#endif
        instanceOrCls = [instanceOrCls init];
#if DEBUG
        NSAssert(instanceOrCls == temp, @"The instance should be equal before and after");
#endif
    }

    if ([(NSObject *)instanceOrCls respondsToSelector:@selector(zdm_setup)]) {
        [instanceOrCls zdm_setup];
    }

    return instanceOrCls;
}

- (void)_storeServiceWithName:(NSString *)serviceName serviceBox:(ZDMServiceBox *)box {
    NSNumber *priorityNum = @(box.priority);

    NSString *key = zdmStoreKey(serviceName, priorityNum);

    __auto_type mediator = self;
    BOOL updateProxy = NO;
    [mediator.lock lock];
    NSMutableOrderedSet<NSNumber *> *orderSet = mediator.priorityDict[serviceName];
    if (!orderSet) {
        orderSet = [[NSMutableOrderedSet alloc] init];
        mediator.priorityDict[serviceName] = orderSet;
    }
#if DEBUG
    if ([orderSet containsObject:priorityNum]) {
        Class aClass = mediator.registerInfoDict[zdmStoreKey(serviceName, priorityNum)].cls;
        NSString *aClassName = NSStringFromClass(aClass);
        NSString *bClassName = NSStringFromClass(box.cls);
        // 断言可能被调用方捕获，不能让后续线程永远等着这把锁。
        [mediator.lock unlock];
        NSAssert4(NO, @"❌ >>>>> service被不同class注册了相同priority,请修改 => priority: %ld, serviceName: %@, aClassName: %@, bClassName: %@", box.priority, serviceName, aClassName, bClassName);
        return;
    }
#endif
    box.registrationOrder = _registrationOrder++;
    [orderSet addObject:priorityNum];
    [orderSet sortUsingComparator:^NSComparisonResult(NSNumber * _Nonnull obj1, NSNumber * _Nonnull obj2) {
        NSComparisonResult result = obj1.integerValue >= obj2.integerValue ? NSOrderedAscending : NSOrderedDescending;
        return result;
    }];

    ZDMServiceItem *replacedItem = nil;
    ZDMServiceBox *previousBox = mediator.registerInfoDict[key];
    if (previousBox.cls && previousBox.cls != box.cls) {
        replacedItem = zdmRemoveServiceKeyFromClass(mediator, key, previousBox.cls);
    }
    // 普通类注册同样不拥有弱注册 token，清空后旧析构回调会因 token 不匹配提前返回。
    mediator.registrationTokenDict[key] = nil;
    mediator.registerInfoDict[key] = box;
    NSString *clsName = NSStringFromClass(box.cls);
    if (clsName) {
        NSMutableSet<NSString *> *servicePrioritySet = mediator.registerClassDict[clsName];
        if (!servicePrioritySet) {
            servicePrioritySet = [[NSMutableSet alloc] init];
            mediator.registerClassDict[clsName] = servicePrioritySet;
        }
        [servicePrioritySet addObject:key];
        updateProxy = YES;
    }
    [mediator.lock unlock];

    [replacedItem clear];

    if (updateProxy) {
        [self _updateProxyTargets];
    }
}

- (void)_storeServiceWithStrongObj:(id)strongObj weakObj:(id)weakObj {
    if (!strongObj && !weakObj) {
        return;
    }

    id obj = strongObj ?: weakObj;
    NSString *clsName = NSStringFromClass([obj class]);
    if (!clsName) {
        return;
    }

    __auto_type mediator = self;
    NSMutableDictionary<NSString *, ZDMServiceItem *> *instanceDict = mediator.instanceDict;

    ZDMServiceItem *item = [ZDMServiceItem itemWithStrongObj:strongObj weakObj:weakObj];
    [mediator.lock lock];
    instanceDict[clsName] = item;
    [mediator.lock unlock];
}

- (id)_serviceInstaceWithClassName:(NSString *)clsName {
    if (!clsName) {
        return nil;
    }

    __auto_type mediator = self;
    NSMutableDictionary<NSString *, ZDMServiceItem *> *instanceDict = mediator.instanceDict;

    [mediator.lock lock];
    ZDMServiceItem *item = instanceDict[clsName];
    [mediator.lock unlock];

    return item.obj;
}

- (void)_updateProxyTargets {
    NSOrderedSet<Class> *clsSet = [self allRegisterClasses];
    [self.proxy replaceTargetSet:clsSet];
}

#pragma mark - Property

- (ZDMBroadcastProxy *)proxy {
    // 首次读取时读取全部注册的类.
    // 由于在`+allRegisterClasses`方法内部,当`class`添加到`Set`时会触发类的`+initialize`方法执行,
    // 此时假如`+initialize`中有注册行为,会导致`proxy`再次被调用,出现`proxy`被多次初始化的问题,
    // 所以为了规避此类情况,`proxy`放在`ZDMediator`初始化时一起初始化.
    // 每个默认容器独立加载一次，提前置位防止 initialize 回调重入。
    if (_proxyDidLoad) {
        return _broadcastProxy;
    }
    dispatch_once(&_proxyLoadToken, ^{
        _proxyDidLoad = YES;
        [_broadcastProxy replaceTargetSet:[self allRegisterClasses]];
    });
    return _broadcastProxy;
}

- (void)setProxy:(ZDMBroadcastProxy *)proxy {
    _broadcastProxy = proxy;
}

- (id)zdm_instanceForClass:(Class)cls {
    // 类目标的按需解析同样留在所属默认容器，不使用其他单例状态。
    id value = [self _serviceInstaceWithClassName:NSStringFromClass(cls)];
    if (value) {
        return value;
    }
    [self.lock lock];
    NSString *key = self.registerClassDict[NSStringFromClass(cls)].anyObject;
    ZDMServiceBox *box = key ? self.registerInfoDict[key] : nil;
    [self.lock unlock];
    // intilize service mediatory
    return box.autoInit ? [self _serviceWithName:box.protocolName priority:box.priority needProxyWrap:NO] : nil;
}

@end
