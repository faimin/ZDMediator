#import <Foundation/Foundation.h>
#import "ZDMContext.h"

NS_ASSUME_NONNULL_BEGIN
@class ZDMContainer;

/// 工厂使用所属容器的上下文，避免房间服务访问 App 全局 Context。
typedef id _Nullable (^ZDMServiceFactory)(ZDMContainer *container, ZDMContext * _Nullable context);

/// 独立服务作用域；公开操作由调用方在绑定的串行队列执行。
@interface ZDMContainer : NSObject
- (instancetype)initWithContext:(ZDMContext * _Nullable)context;
- (instancetype)initWithContext:(ZDMContext * _Nullable)context queue:(dispatch_queue_t)queue NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, strong, readonly, nullable) ZDMContext *context;
@property (nonatomic, assign, readonly, getter=isInvalidated) BOOL invalidated;

/// 服务优先级用于查找，广播优先级独立控制执行顺序。
- (void)registerService:(Protocol *)protocol priority:(NSInteger)priority implementClass:(Class)cls factory:(ZDMServiceFactory _Nullable)factory broadcastPriority:(NSInteger)broadcastPriority NS_SWIFT_NAME(register(_:priority:implementation:factory:broadcastPriority:));
- (void)manualRegisterService:(Protocol *)protocol priority:(NSInteger)priority implementer:(id)object weakStore:(BOOL)weakStore;
- (id _Nullable)service:(Protocol *)protocol priority:(NSInteger)priority;
- (id _Nullable)serviceWithName:(NSString *)serviceName priority:(NSInteger)priority onlyFromCache:(BOOL)onlyFromCache;
- (BOOL)removeService:(Protocol *)protocol priority:(NSInteger)priority;

/// 类型化代理只广播给已创建实例，空目标仍保留协议方法签名。
- (id)broadcastProxyForProtocol:(Protocol *)protocol;
/// 立即拒绝新访问；完成回调可能在当前活动广播/工厂退出后执行。
- (void)invalidate;
- (void)invalidateWithCompletion:(dispatch_block_t _Nullable)completion NS_SWIFT_NAME(invalidate(completion:));
@end
NS_ASSUME_NONNULL_END
