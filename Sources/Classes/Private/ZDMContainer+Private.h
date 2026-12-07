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
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZDMServiceBox *> *registerInfoDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *registerClassDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableOrderedSet<NSNumber *> *> *priorityDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, ZDMServiceItem *> *instanceDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSObject *> *registrationTokenDict;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableOrderedSet<ZDMEventResponder *> *> *serviceResponderDict;
@property (nonatomic, strong) ZDMLock *lock;
@property (nonatomic, strong) ZDMBroadcastProxy *proxy;
- (instancetype)initForLegacyApp;
- (NSArray *)zdm_initializedTargets;
- (id _Nullable)zdm_instanceForClass:(Class)cls;
- (BOOL)zdm_beginActivity;
- (void)zdm_endActivity;
- (BOOL)zdm_canDeliver;
/// 不输出日志、不断言的队列检查，用于父容器回退前的探测。
- (BOOL)zdm_isOnOwnQueue;
@end
NS_ASSUME_NONNULL_END
