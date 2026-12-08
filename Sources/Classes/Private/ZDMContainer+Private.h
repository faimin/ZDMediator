#import "ZDMContainer.h"
#import "ZDMServiceBox.h"
#import "ZDMServiceItem.h"
#import "ZDMEventResponder.h"
#import "ZDMLock.h"

@class ZDMBroadcastProxy;
NS_ASSUME_NONNULL_BEGIN

// 独立容器和 App 兼容策略共享实例级存储，不使用全局静态服务表。
@interface ZDMContainer ()

@property (nonatomic, strong, readwrite, nullable) ZDMContext *context;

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

@property (nonatomic, strong) ZDMBroadcastProxy *proxy;

- (instancetype)initForLegacyApp;
- (NSArray *)zdm_initializedTargets;
- (id _Nullable)zdm_instanceForClass:(Class)cls;
- (BOOL)zdm_beginActivity;
- (void)zdm_endActivity;
- (BOOL)zdm_canDeliver;

@end

NS_ASSUME_NONNULL_END
