#import "ZDMContainer+Private.h"
#import "ZDMCommonProtocol.h"
#import "ZDMProxy.h"
#import "ZDMBroadcastProxy.h"
#import "ZDMBroadcastProxy+Private.h"
#import "NSObject+ZDMOnDealloc.h"
#import <objc/runtime.h>

@implementation ZDMContainer {
    /// { key(protocol+priority): ZDMServiceBox }
    NSMutableDictionary<NSString *, ZDMServiceBox *> *_serviceBoxes;
    /// { key(className): [protocol+priority] }
    NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *_classKeys;
    /// { key(protocol): [priority] }
    NSMutableDictionary<NSString *, NSMutableOrderedSet<NSNumber *> *> *_servicePriorities;
    /// { key(className): ZDMServiceItem }，同一个类注册多个协议时共享实例。
    NSMutableDictionary<NSString *, ZDMServiceItem *> *_instanceItems;
    // 只有失效标志会被服务代理跨线程读取；注册表、缓存和清理队列仍只在主线程操作。
    _Atomic(BOOL) _invalidated;
    NSUInteger _registrationOrder;
    NSMutableSet<NSString *> *_creatingClasses;
    NSUInteger _activityDepth;
    BOOL _cleaning;
    BOOL _finished;
    NSMutableArray<dispatch_block_t> *_completions;
    NSMutableArray *_pendingDisposals;
    NSHashTable *_disposedObjects;
}

#pragma mark - Init

- (instancetype)initWithContext:(ZDMContext *)context {
    return [self initWithContext:context parent:nil];
}

- (instancetype)initWithContext:(ZDMContext *)context parent:(id<ZDMServiceResolving>)parent {
    if (self = [super init]) {
        _parent = parent;
        _context = context;
        _serviceBoxes = [NSMutableDictionary new];
        _classKeys = [NSMutableDictionary new];
        _servicePriorities = [NSMutableDictionary new];
        _instanceItems = [NSMutableDictionary new];
        _creatingClasses = [NSMutableSet new];
        _completions = [NSMutableArray new];
        _pendingDisposals = [NSMutableArray new];
        _disposedObjects = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    }
    return self;
}

- (void)dealloc {
    // 显式 invalidate 是主路径；遗漏时把真实实例移出，兜底清理不得捕获正在析构的容器。
    NSMutableArray *targets = [[self zdm_orderedTargets] mutableCopy];
    [targets addObjectsFromArray:_pendingDisposals];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    NSMutableArray *detached = [NSMutableArray new];
    for (id object in targets) {
        if (![seen containsObject:object] && ![_disposedObjects containsObject:object]) {
            [seen addObject:object];
            [detached addObject:object];
        }
    }
    for (ZDMServiceItem *item in _instanceItems.allValues) {
        [item detachObject];
    }
    ZDMContext *context = _context;
    if (!detached.count) {
        return;
    }
    dispatch_block_t cleanup = ^{
        // Context 至少保留到所有兜底钩子执行完成，回调只持有已移出的资源。
        (void)context;
        for (id object in detached) {
            @try {
                if ([object respondsToSelector:@selector(zdm_willDispose)]) {
                    [object zdm_willDispose];
                }
            } @catch (NSException *exception) {
                NSLog(@"ZDMContainer: 析构兜底清理异常 %@", exception);
            }
        }
    };
    // 清理钩子始终在主线程执行；容器在后台线程析构时切回主队列。
    if (NSThread.isMainThread) {
        cleanup();
    } else {
        dispatch_async(dispatch_get_main_queue(), cleanup);
    }
}

#pragma mark - State

- (BOOL)zdm_checkThread {
    BOOL correct = NSThread.isMainThread;
    if (!correct) {
        NSLog(@"ZDMContainer: 请在主线程访问容器");
#if DEBUG
        NSAssert(NO, @"ZDMContainer must be used on the main thread");
#endif
    }
    return correct;
}

- (ZDMContext *)context {
    return [self zdm_checkThread] ? _context : nil;
}

- (BOOL)isInvalidated {
    return ![self zdm_checkThread] || _invalidated;
}

- (BOOL)zdm_canDeliver {
    return [self zdm_checkThread] && !_invalidated;
}

- (BOOL)zdm_acceptsProxyCalls {
    return !_invalidated;
}

- (NSString *)zdm_key:(NSString *)name priority:(NSInteger)priority {
    return [NSString stringWithFormat:@"%@--->%ld", name, (long)priority];
}

#pragma mark - Set

- (void)registerService:(Protocol *)protocol
               priority:(NSInteger)priority
         implementClass:(Class)cls
                factory:(ZDMServiceFactory)factory
      broadcastPriority:(NSInteger)broadcastPriority {
    if (![self zdm_canDeliver] || !protocol || !cls) {
        return;
    }
    NSParameterAssert([cls conformsToProtocol:protocol]);
#if DEBUG
    // 与 App 默认容器一致：同一个协议和优先级重复注册时，Debug 下断言。
    NSAssert(!_serviceBoxes[[self zdm_key:NSStringFromProtocol(protocol) priority:priority]], @"❌ >>>>> service被重复注册了相同priority => priority: %ld, serviceName: %@", (long)priority, NSStringFromProtocol(protocol));
#endif
    // 注册只描述创建策略，直到显式获取或阶段预热才真正创建。
    ZDMServiceBox *box = ({
        ZDMServiceBox *value = [[ZDMServiceBox alloc] initWithClass:cls];
        value.protocolName = NSStringFromProtocol(protocol);
        value.priority = priority;
        value.broadcastPriority = broadcastPriority;
        value.registrationOrder = _registrationOrder++;
        value.factory = factory;
        value.autoInit = YES;
        value;
    });
    // 注册替换也视为活动调用：旧实例清理只能在新注册写入完成后执行。
    // 清理回调若使容器失效，将由同一次清理接管新记录，不会在完成后重新发布。
    [self zdm_beginActivity];
    @try {
        [self zdm_storeBox:box];
    } @finally {
        [self zdm_endActivity];
    }
}

- (void)zdm_storeBox:(ZDMServiceBox *)box {
    NSString *key = [self zdm_key:box.protocolName priority:box.priority];
    NSString *className = NSStringFromClass(box.cls);
    ZDMServiceBox *previous = _serviceBoxes[key];
    // Release 允许替换创建策略。先移除旧 key，只有最后一个别名消失才淘汰类缓存。
    // 手动注册同类时由调用方接管缓存，以保留同一对象的持有方式与弱清理身份。
    if (previous && (previous.cls != box.cls || box.autoInit)) {
        [self removeService:NSProtocolFromString(previous.protocolName) priority:previous.priority];
    }
    _serviceBoxes[key] = box;
    NSMutableSet *keys = _classKeys[className];
    if (!keys) {
        _classKeys[className] = keys = [NSMutableSet new];
    }
    [keys addObject:key];
    NSMutableOrderedSet *priorities = _servicePriorities[box.protocolName];
    if (!priorities) {
        _servicePriorities[box.protocolName] = priorities = [NSMutableOrderedSet new];
    }
    [priorities addObject:@(box.priority)];
    [priorities sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [b compare:a];
    }];
}

#pragma mark - Get

- (id)service:(Protocol *)protocol priority:(NSInteger)priority {
    return protocol ? [self serviceWithName:NSStringFromProtocol(protocol) priority:priority onlyFromCache:NO] : nil;
}

- (id)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    if (![self zdm_canDeliver] || !serviceName) {
        return nil;
    }
    NSOrderedSet *priorities = _servicePriorities[serviceName];
    NSInteger originalPriority = priority;
    if (priority == 0 && ![priorities containsObject:@0] && priorities.count) {
        priority = [priorities.firstObject integerValue];
    }
    ZDMServiceBox *box = _serviceBoxes[[self zdm_key:serviceName priority:priority]];
    // 本地没有该注册时才回退父容器；本地注册始终优先。
    if (!box) {
        return [self zdm_parentServiceWithName:serviceName priority:originalPriority onlyFromCache:onlyFromCache];
    }
    NSString *className = NSStringFromClass(box.cls);
    id object = _instanceItems[className].obj;
    if (!object && !onlyFromCache && box.autoInit) {
        // 同栈循环不暴露半初始化对象，允许工厂自行处理 nil 依赖。
        if ([_creatingClasses containsObject:className]) {
            NSLog(@"ZDMContainer: 检测到循环创建 %@", className);
            return nil;
        }
        NSString *key = [self zdm_key:serviceName priority:priority];
        [_creatingClasses addObject:className];
        [self zdm_beginActivity];
        @try {
            if (box.factory) {
                object = box.factory(self, self.context);
            } else if ([box.cls respondsToSelector:@selector(zdm_createInstance:)]) {
                object = [box.cls zdm_createInstance:self.context];
            } else {
                object = [[box.cls alloc] init];
            }
            // 工厂可能经另一个协议接管同类缓存。先检查归属，避免给即将丢弃的对象注册通知等资源。
            if (object && [self zdm_canPublish:object box:box key:key className:className] && [object respondsToSelector:@selector(zdm_setup)]) {
                [object zdm_setup];
            }
            if (object) {
                // 工厂/setup 也可能经同类的其他协议接管共享缓存，发布前必须一并核对。
                if (![self zdm_canPublish:object box:box key:key className:className]) {
                    // 工厂/setup 可以把同一对象手动接管到新注册；只清理确实无主的结果。
                    if (![self zdm_ownsObject:object]) {
                        [_pendingDisposals addObject:object];
                    }
                    object = nil;
                } else if (!_instanceItems[className].obj) {
                    _instanceItems[className] = [ZDMServiceItem itemWithStrongObj:object weakObj:nil];
                }
            }
        } @finally {
            [_creatingClasses removeObject:className];
            [self zdm_endActivity];
        }
        // 退出活动时会执行延迟清理，它可能移除刚发布的结果或使容器失效。
        if (object && (_invalidated || _serviceBoxes[key] != box || _instanceItems[className].obj != object)) {
            object = nil;
        }
    }
    return object ? [[ZDMProxy alloc] initWithTarget:object container:self protocol:NSProtocolFromString(box.protocolName)] : nil;
}

/// 工厂和 setup 都能重入；只有注册和共享缓存仍属于本次创建时，才允许继续。
- (BOOL)zdm_canPublish:(id)object box:(ZDMServiceBox *)box key:(NSString *)key className:(NSString *)className {
    id cached = _instanceItems[className].obj;
    return !_invalidated && _serviceBoxes[key] == box && (!cached || cached == object);
}

/// 父容器只读取服务，不会因为子容器的访问而改变自己的生命周期状态。
- (id)zdm_parentServiceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    id<ZDMServiceResolving> parent = _parent;
    if (!parent) {
        return nil;
    }
    return [parent serviceWithName:serviceName priority:priority onlyFromCache:onlyFromCache];
}

- (void)manualRegisterService:(Protocol *)protocol
                     priority:(NSInteger)priority
                  implementer:(id)object
                    weakStore:(BOOL)weakStore {
    if (![self zdm_canDeliver] || !protocol || !object) {
        return;
    }
#if DEBUG
    [self zdm_assertManualRegistrationOfClass:[object class] protocol:protocol priority:priority];
#endif
    ZDMServiceBox *box = ({
        ZDMServiceBox *value = [[ZDMServiceBox alloc] initWithClass:[object class]];
        value.protocolName = NSStringFromProtocol(protocol);
        value.priority = priority;
        value.broadcastPriority = priority;
        value.registrationOrder = _registrationOrder++;
        value;
    });
    // 手动替换的表写入、实例所有权和弱清理作为同一个活动完成。
    [self zdm_beginActivity];
    @try {
        [self zdm_storeBox:box];
        NSString *className = NSStringFromClass(box.cls);
        ZDMServiceItem *previousItem = _instanceItems[className];
        // 同一对象的同种持有方式复用缓存项；更换对象或强弱方式都让先前的析构回调失效。
        BOOL reusable = object == previousItem.obj && (weakStore ? previousItem.weakObj == object : previousItem.strongObj == object);
        if (!reusable) {
            id previous = [previousItem detachObject];
            _instanceItems[className] = [ZDMServiceItem itemWithStrongObj:weakStore ? nil : object weakObj:weakStore ? object : nil];
            if (previous && previous != object) {
                [_pendingDisposals addObject:previous];
                [self zdm_drainDisposals];
            }
        }
        if (!reusable && weakStore && !object_isClass(object)) {
            // 同类的手动别名一起转移到新缓存项，每个缓存项只安装一次析构回调。
            ZDMServiceItem *registeredItem = _instanceItems[className];
            __weak typeof(self) weakSelf = self;
            // 析构可能发生在后台，切回主队列后还需核对当前注册归属。
            [object zdm_onDealloc:^(id target) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf zdm_removeWeakAliasesForClassName:className item:registeredItem];
                });
            }];
        }
    } @finally {
        [self zdm_endActivity];
    }
}

- (void)zdm_removeWeakAliasesForClassName:(NSString *)className item:(ZDMServiceItem *)item {
    // A、B 先后弱注册同类的不同实例时，A 的旧回调已过期，B 的回调负责清理整个别名组。
    if (_invalidated || _instanceItems[className] != item) {
        return;
    }
    // removeService: 会修改反向索引，因此遍历快照。保留能自行创建下一实例的类和工厂注册。
    for (NSString *key in _classKeys[className].allObjects) {
        ZDMServiceBox *box = _serviceBoxes[key];
        if (!box.autoInit) {
            [self removeService:NSProtocolFromString(box.protocolName) priority:box.priority];
        }
    }
}

#if DEBUG
/// 与 App 默认容器一致：同一个实现类不能用另一个优先级注册同一协议，也不能占用其他实现类的优先级。
- (void)zdm_assertManualRegistrationOfClass:(Class)cls protocol:(Protocol *)protocol priority:(NSInteger)priority {
    NSString *serviceName = NSStringFromProtocol(protocol);
    ZDMServiceBox *occupied = _serviceBoxes[[self zdm_key:serviceName priority:priority]];
    NSAssert(!occupied || occupied.cls == cls, @"❌ >>>>> service被不同class注册了相同priority => priority: %ld, serviceName: %@, aClassName: %@, bClassName: %@", (long)priority, serviceName, NSStringFromClass(occupied.cls), NSStringFromClass(cls));
    for (NSString *key in _classKeys[NSStringFromClass(cls)]) {
        ZDMServiceBox *registered = _serviceBoxes[key];
        NSAssert(![registered.protocolName isEqualToString:serviceName] || registered.priority == priority, @"❌ >>>>> you had registered the service: (%@), class: (%@) with another priority", serviceName, NSStringFromClass(cls));
    }
}
#endif

- (BOOL)removeService:(Protocol *)protocol priority:(NSInteger)priority {
    if (![self zdm_canDeliver] || !protocol) {
        return NO;
    }
    NSString *name = NSStringFromProtocol(protocol);
    NSString *key = [self zdm_key:name priority:priority];
    ZDMServiceBox *box = _serviceBoxes[key];
    if (!box) {
        return NO;
    }
    NSString *className = NSStringFromClass(box.cls);
    _serviceBoxes[key] = nil;
    [_servicePriorities[name] removeObject:@(priority)];
    NSMutableSet *keys = _classKeys[className];
    [keys removeObject:key];
    if (!keys.count) {
        ZDMServiceItem *item = _instanceItems[className];
        _instanceItems[className] = nil;
        _classKeys[className] = nil;
        id object = [item detachObject];
        if (object) {
            [_pendingDisposals addObject:object];
        }
        [self zdm_drainDisposals];
    }
    return YES;
}

#pragma mark - Broadcast

- (NSArray *)zdm_initializedTargets {
    if (![self zdm_canDeliver]) {
        return @[];
    }
    return [self zdm_orderedTargets];
}

- (NSArray *)zdm_orderedTargets {
    // 此内部快照也供 Invalidating 阶段清理使用，不再走公开获取入口。
    return ZDMOrderedTargets(_serviceBoxes, _instanceItems);
}

- (id)zdm_instanceForClass:(Class)cls {
    return _instanceItems[NSStringFromClass(cls)].obj;
}

- (id)broadcastProxyForProtocol:(Protocol *)protocol {
    if (![self zdm_checkThread] || !protocol) {
        return nil;
    }
    return [[ZDMBroadcastProxy alloc] initWithContainer:self protocol:protocol];
}

#pragma mark - Private Method

- (BOOL)zdm_beginActivity {
    if (![self zdm_canDeliver]) {
        return NO;
    }
    _activityDepth++;
    return YES;
}

- (void)zdm_endActivity {
    NSAssert(_activityDepth > 0, @"ZDMContainer activity imbalance");
    _activityDepth--;
    [self zdm_drainDisposals];
}

- (BOOL)zdm_ownsObject:(id)object {
    for (ZDMServiceItem *item in _instanceItems.allValues) {
        if (item.obj == object) {
            return YES;
        }
    }
    return NO;
}

#pragma mark - Invalidate

- (void)invalidate {
    [self invalidateWithCompletion:nil];
}

- (void)invalidateWithCompletion:(dispatch_block_t)completion {
    if (![self zdm_checkThread]) {
        return;
    }
    if (_finished) {
        if (completion) {
            completion();
        }
        return;
    }
    if (completion) {
        [_completions addObject:[completion copy]];
    }
    if (!_invalidated) {
        _invalidated = YES;
    }
    [self zdm_drainDisposals];
}

- (void)zdm_drainDisposals {
    if (_activityDepth || _cleaning) {
        return;
    }
    _cleaning = YES;
    NSException *firstException = nil;
    @try {
        BOOL detachedStorage = NO;
        while (_pendingDisposals.count || (_invalidated && !_finished && !detachedStorage)) {
            if (_invalidated && !_finished && !detachedStorage) {
                // 清理回调中才触发整容器失效时，也必须在完成通知前接管剩余实例。
                detachedStorage = YES;
                NSArray *targets = [self zdm_orderedTargets];
                [_pendingDisposals addObjectsFromArray:targets];
                for (ZDMServiceItem *item in _instanceItems.allValues) {
                    [item detachObject];
                }
                [_instanceItems removeAllObjects];
                [_serviceBoxes removeAllObjects];
                [_classKeys removeAllObjects];
                [_servicePriorities removeAllObjects];
            }
            NSArray *objects = [_pendingDisposals copy];
            [_pendingDisposals removeAllObjects];
            for (id object in objects) {
                // 排队之后又被重新注册的对象仍属于当前缓存，不能清理。
                if ([_disposedObjects containsObject:object] || [self zdm_ownsObject:object]) {
                    continue;
                }
                [_disposedObjects addObject:object];
                @try {
                    if ([object respondsToSelector:@selector(zdm_willDispose)]) {
                        [object zdm_willDispose];
                    }
                } @catch (NSException *exception) {
                    // 单个业务清理异常不能阻止其他模块释放；清理完成后继续抛出原异常。
                    if (!firstException) {
                        firstException = exception;
                    }
                }
            }
        }
        if (_invalidated && !_finished) {
            _context = nil;
            _finished = YES;
        }
    } @finally {
        _cleaning = NO;
    }
    if (_finished) {
        NSArray<dispatch_block_t> *callbacks = [_completions copy];
        [_completions removeAllObjects];
        for (dispatch_block_t callback in callbacks) {
            @try {
                callback();
            } @catch (NSException *exception) {
                if (!firstException) {
                    firstException = exception;
                }
            }
        }
    }
    if (firstException) {
        @throw firstException;
    }
}

@end
