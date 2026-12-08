#import "ZDMContainer+Private.h"
#import "ZDMCommonProtocol.h"
#import "ZDMProxy.h"
#import "ZDMBroadcastProxy.h"
#import "ZDMBroadcastProxy+Private.h"
#import "NSObject+ZDMOnDealloc.h"
#import <objc/runtime.h>

@implementation ZDMContainer {
    BOOL _legacyMode;
    BOOL _invalidated;
    NSUInteger _registrationOrder;
    NSUInteger _generation;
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

- (instancetype)initWithContext:(ZDMContext *)context parent:(ZDMContainer *)parent {
    if (self = [super init]) {
        _parent = parent;
        _context = context;
        _lock = [ZDMLock new];
        _registerInfoDict = [NSMutableDictionary new];
        _registerClassDict = [NSMutableDictionary new];
        _priorityDict = [NSMutableDictionary new];
        _instanceDict = [NSMutableDictionary new];
        _registrationTokenDict = [NSMutableDictionary new];
        _serviceResponderDict = [NSMutableDictionary new];
        _creatingClasses = [NSMutableSet new];
        _completions = [NSMutableArray new];
        _pendingDisposals = [NSMutableArray new];
        _disposedObjects = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    }
    return self;
}

- (instancetype)initForLegacyApp {
    self = [self initWithContext:nil parent:nil];
    if (self) {
        _legacyMode = YES;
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
    for (ZDMServiceItem *item in _instanceDict.allValues) {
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
    // App 默认容器沿用旧 API 的语义（内部加锁，可在任意线程使用）；独立容器只允许主线程。
    BOOL correct = _legacyMode || NSThread.isMainThread;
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
    ZDMServiceBox *previous = self.registerInfoDict[key];
    if (previous && previous.cls != box.cls) {
        [self removeService:NSProtocolFromString(previous.protocolName) priority:previous.priority];
    }
    self.registerInfoDict[key] = box;
    self.registrationTokenDict[key] = nil;
    NSMutableSet *keys = self.registerClassDict[className];
    if (!keys) {
        self.registerClassDict[className] = keys = [NSMutableSet new];
    }
    [keys addObject:key];
    NSMutableOrderedSet *priorities = self.priorityDict[box.protocolName];
    if (!priorities) {
        self.priorityDict[box.protocolName] = priorities = [NSMutableOrderedSet new];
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
    NSOrderedSet *priorities = self.priorityDict[serviceName];
    NSInteger originalPriority = priority;
    if (priority == 0 && ![priorities containsObject:@0] && priorities.count) {
        priority = [priorities.firstObject integerValue];
    }
    ZDMServiceBox *box = self.registerInfoDict[[self zdm_key:serviceName priority:priority]];
    // 本地没有该注册时才回退父容器；本地注册始终优先。
    if (!box) {
        return [self zdm_parentServiceWithName:serviceName priority:originalPriority onlyFromCache:onlyFromCache];
    }
    NSString *className = NSStringFromClass(box.cls);
    id object = self.instanceDict[className].obj;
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
            // 工厂可能改写注册，已失去归属的创建结果不能再运行 setup。
            if (object && !_invalidated && self.registerInfoDict[key] == box && [object respondsToSelector:@selector(zdm_setup)]) {
                [object zdm_setup];
            }
            if (object) {
                // 工厂/setup 也可能经同类的其他协议接管共享缓存，发布前必须一并核对。
                id cached = self.instanceDict[className].obj;
                if (_invalidated || self.registerInfoDict[key] != box || (cached && cached != object)) {
                    // 工厂/setup 可以把同一对象手动接管到新注册；只清理确实无主的结果。
                    if (![self zdm_ownsObject:object]) {
                        [_pendingDisposals addObject:object];
                    }
                    object = nil;
                } else if (!cached) {
                    self.instanceDict[className] = [ZDMServiceItem itemWithStrongObj:object weakObj:nil];
                }
            }
        } @finally {
            [_creatingClasses removeObject:className];
            [self zdm_endActivity];
        }
        // 退出活动时会执行延迟清理，它可能移除刚发布的结果或使容器失效。
        if (object && (_invalidated || self.instanceDict[className].obj != object)) {
            object = nil;
        }
    }
    return object ? [ZDMProxy proxyWithTarget:object] : nil;
}

/// 父容器只读取服务，不会因为子容器的访问而改变自己的生命周期状态。
- (id)zdm_parentServiceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache {
    ZDMContainer *parent = _parent;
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
    ZDMServiceBox *box = ({
        ZDMServiceBox *value = [[ZDMServiceBox alloc] initWithClass:[object class]];
        value.protocolName = NSStringFromProtocol(protocol);
        value.priority = priority;
        value.broadcastPriority = priority;
        value.registrationOrder = _registrationOrder++;
        value;
    });
    // 手动替换的表写入、实例所有权和弱清理 token 作为同一个活动完成。
    [self zdm_beginActivity];
    @try {
        [self zdm_storeBox:box];
        NSString *key = [self zdm_key:box.protocolName priority:priority];
        NSString *className = NSStringFromClass(box.cls);
        ZDMServiceItem *previousItem = self.instanceDict[className];
        // 同一个对象以相同持有方式注册多个别名时复用缓存项，别名的清理回调才能共享同一个身份。
        BOOL reusable = object == previousItem.obj && (weakStore ? previousItem.weakObj == object : previousItem.strongObj == object);
        if (!reusable) {
            id previous = [previousItem detachObject];
            self.instanceDict[className] = [ZDMServiceItem itemWithStrongObj:weakStore ? nil : object weakObj:weakStore ? object : nil];
            if (previous && previous != object) {
                [_pendingDisposals addObject:previous];
                [self zdm_drainDisposals];
            }
        }
        if (weakStore && !object_isClass(object)) {
            // 同类多协议共享缓存；还须核对缓存项身份，防止旧弱对象删除已指向新实例的别名。
            ZDMServiceItem *registeredItem = self.instanceDict[className];
            NSObject *token = [NSObject new];
            self.registrationTokenDict[key] = token;
            NSUInteger generation = _generation;
            __weak typeof(self) weakSelf = self;
            // 析构可能发生在后台，切回主队列后还需核对当前注册归属。
            [object zdm_onDealloc:^(id target) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    ZDMContainer *owner = weakSelf;
                    if (owner && !owner->_invalidated && owner->_generation == generation && owner.registrationTokenDict[key] == token && owner.instanceDict[className] == registeredItem) {
                        [owner removeService:protocol priority:priority];
                    }
                });
            }];
        }
    } @finally {
        [self zdm_endActivity];
    }
}

- (BOOL)removeService:(Protocol *)protocol priority:(NSInteger)priority {
    if (![self zdm_canDeliver] || !protocol) {
        return NO;
    }
    NSString *name = NSStringFromProtocol(protocol);
    NSString *key = [self zdm_key:name priority:priority];
    ZDMServiceBox *box = self.registerInfoDict[key];
    if (!box) {
        return NO;
    }
    NSString *className = NSStringFromClass(box.cls);
    self.registerInfoDict[key] = nil;
    self.registrationTokenDict[key] = nil;
    [self.priorityDict[name] removeObject:@(priority)];
    NSMutableSet *keys = self.registerClassDict[className];
    [keys removeObject:key];
    if (!keys.count) {
        ZDMServiceItem *item = self.instanceDict[className];
        self.instanceDict[className] = nil;
        self.registerClassDict[className] = nil;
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
    NSArray *boxes = [self.registerInfoDict.allValues sortedArrayUsingComparator:^NSComparisonResult(ZDMServiceBox *a, ZDMServiceBox *b) {
        if (a.broadcastPriority != b.broadcastPriority) {
            return a.broadcastPriority > b.broadcastPriority ? NSOrderedAscending : NSOrderedDescending;
        }
        if (a.registrationOrder == b.registrationOrder) {
            return NSOrderedSame;
        }
        return a.registrationOrder < b.registrationOrder ? NSOrderedAscending : NSOrderedDescending;
    }];
    // 服务可以自定义 isEqual:/hash；只按真实指针去重，保持所有不同实例及优先级顺序。
    NSMutableArray *targets = [NSMutableArray new];
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    for (ZDMServiceBox *box in boxes) {
        id value = self.instanceDict[NSStringFromClass(box.cls)].obj;
        if (value && ![seen containsObject:value]) {
            [seen addObject:value];
            [targets addObject:value];
        }
    }
    return targets;
}

- (id)zdm_instanceForClass:(Class)cls {
    return self.instanceDict[NSStringFromClass(cls)].obj;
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
    for (ZDMServiceItem *item in self.instanceDict.allValues) {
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
        _generation++;
        [self.registrationTokenDict removeAllObjects];
        [self.serviceResponderDict removeAllObjects];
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
                for (ZDMServiceItem *item in self.instanceDict.allValues) {
                    [item detachObject];
                }
                [self.instanceDict removeAllObjects];
                [self.registerInfoDict removeAllObjects];
                [self.registerClassDict removeAllObjects];
                [self.priorityDict removeAllObjects];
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
